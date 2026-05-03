import Cocoa
import InputMethodKit

@objc(InputController)
final class InputController: IMKInputController {
    private static let enterCharacters: Set<String> = ["\r", "\n"]
    private static let candidateCommitCharacters: Set<String> = [" "]
    private static let escapeCharacter = "\u{1B}"
    private static let deleteCharacter = "\u{7F}"
    // US keyboard virtual key codes for number-row keys 1 through 9.
    private static let numberSelectionKeyCodes = [18, 19, 20, 21, 23, 22, 26, 28, 25]

    private lazy var bridge = RustBridge.defaultBridge()
    private lazy var candidatePanel: IMKCandidates? = {
        guard let server = server() else {
            return nil
        }

        let panel = IMKCandidates(
            server: server,
            panelType: kIMKSingleColumnScrollingCandidatePanel
        )
        panel?.setDismissesAutomatically(true)
        panel?.setSelectionKeys(Self.numberSelectionKeyCodes)
        panel?.setAttributes([IMKCandidatesSendServerKeyEventFirst: NSNumber(value: false)])
        return panel
    }()

    private var composition = ""
    private var currentCandidates: [TemplateCandidate] = []
    private var currentCandidateDisplayTexts: [String] = []
    private var selectedCandidateKey: String?
    private var candidateByDisplayText: [String: TemplateCandidate] = [:]

    private var hasComposition: Bool {
        !composition.isEmpty
    }

    override func inputText(_ string: String!, key keyCode: Int, modifiers flags: Int, client sender: Any!) -> Bool {
        guard let string, !string.isEmpty else {
            return false
        }

        if Self.enterCharacters.contains(string) {
            return commitTopCandidate(to: sender)
        }

        if Self.candidateCommitCharacters.contains(string) {
            guard hasComposition else {
                return false
            }

            if currentCandidates.isEmpty {
                commitOriginalText(to: sender)
                return false
            }

            return commitTopCandidate(to: sender)
        }

        if string == Self.escapeCharacter {
            return discardComposition(to: sender)
        }

        if string == Self.deleteCharacter {
            return deleteBackward(to: sender)
        }

        guard shouldCompose(string, modifiers: flags) else {
            if hasComposition {
                commitOriginalText(to: sender)
            }
            return false
        }

        let wasComposing = hasComposition
        composition.append(string)
        refreshCandidates()

        if currentCandidates.isEmpty {
            if wasComposing {
                commitOriginalText(to: sender)
                return true
            }

            resetSession()
            return false
        }

        updateMarkedText(to: sender)
        updateCandidatePanel()
        return true
    }

    override func inputText(_ string: String!, client sender: Any!) -> Bool {
        inputText(string, key: 0, modifiers: 0, client: sender)
    }

    override func didCommand(by aSelector: Selector!, client sender: Any!) -> Bool {
        switch aSelector {
        case #selector(NSResponder.insertNewline(_:)),
            #selector(NSResponder.insertLineBreak(_:)):
            return commitTopCandidate(to: sender)
        case #selector(NSResponder.deleteBackward(_:)):
            return deleteBackward(to: sender)
        case #selector(NSResponder.cancelOperation(_:)):
            return discardComposition(to: sender)
        default:
            return false
        }
    }

    override func composedString(_ sender: Any!) -> Any! {
        composition
    }

    override func originalString(_ sender: Any!) -> NSAttributedString! {
        NSAttributedString(string: composition)
    }

    override func commitComposition(_ sender: Any!) {
        commitOriginalText(to: sender)
    }

    override func cancelComposition() {
        _ = discardComposition(to: client())
    }

    override func selectionRange() -> NSRange {
        NSRange(location: composition.utf16.count, length: 0)
    }

    override func replacementRange() -> NSRange {
        NSRange(location: NSNotFound, length: NSNotFound)
    }

    override func activateServer(_ sender: Any!) {
        resetSession()
    }

    override func deactivateServer(_ sender: Any!) {
        if hasComposition {
            commitOriginalText(to: sender)
        } else {
            resetSession()
        }
    }

    override func candidates(_ sender: Any!) -> [Any]! {
        currentCandidateDisplayTexts
    }

    override func candidateSelectionChanged(_ candidateString: NSAttributedString!) {
        guard let candidate = candidateString?.string else {
            return
        }

        selectedCandidateKey = candidate
    }

    override func candidateSelected(_ candidateString: NSAttributedString!) {
        guard let candidate = candidateString?.string else {
            return
        }

        commitCandidate(displayText: candidate, to: client())
    }

    override func hidePalettes() {
        hideCandidatePanel()
    }

    override func inputControllerWillClose() {
        if hasComposition {
            commitOriginalText(to: client())
        } else {
            resetSession()
        }
    }

    private func shouldCompose(_ string: String, modifiers flags: Int) -> Bool {
        let modifiers = NSEvent.ModifierFlags(rawValue: UInt(flags))
        if modifiers.intersection([.command, .control, .option]).isEmpty == false {
            return false
        }

        return string.rangeOfCharacter(from: .controlCharacters) == nil
    }

    private func deleteBackward(to sender: Any!) -> Bool {
        guard hasComposition else {
            return false
        }

        composition.removeLast()

        if hasComposition {
            refreshCandidates()
            updateMarkedText(to: sender)
            updateCandidatePanel()
        } else {
            clearMarkedText(to: sender)
            resetSession()
        }

        return true
    }

    private func commitTopCandidate(to sender: Any!) -> Bool {
        guard hasComposition else {
            return false
        }

        let candidates = currentCandidates.isEmpty ? queryCandidates() : currentCandidates
        let selected = selectedCandidateKey
            .flatMap { selectedKey in candidateByDisplayText[selectedKey] }
        guard let candidate = selected ?? candidates.first else {
            commitOriginalText(to: sender)
            return true
        }

        return commit(candidate: candidate, to: sender)
    }

    private func commitCandidate(displayText: String, to sender: Any!) {
        guard let candidate = candidateByDisplayText[displayText] else {
            return
        }

        _ = commit(candidate: candidate, to: sender)
    }

    private func commit(candidate: TemplateCandidate, to sender: Any!) -> Bool {
        guard let client = sender as? IMKTextInput else {
            return false
        }

        let expanded: String
        do {
            expanded = try bridge.expand(templateId: candidate.templateId)
        } catch {
            NSLog("AgentIME template expansion failed: \(error)")
            NSSound.beep()
            commitOriginalText(to: sender)
            return true
        }
        client.insertText(expanded, replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
        recordUsage(for: candidate)
        resetSession()
        return true
    }

    private func recordUsage(for candidate: TemplateCandidate) {
        do {
            try bridge.recordUsage(templateId: candidate.templateId)
        } catch {
            NSLog("AgentIME usage cache update failed: \(error)")
        }
    }

    private func commitOriginalText(to sender: Any!) {
        guard hasComposition else {
            resetSession()
            return
        }

        guard let client = sender as? IMKTextInput else {
            resetSession()
            return
        }

        client.insertText(composition, replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
        resetSession()
    }

    private func discardComposition(to sender: Any!) -> Bool {
        guard hasComposition else {
            return false
        }

        clearMarkedText(to: sender)
        resetSession()
        return true
    }

    private func updateMarkedText(to sender: Any!) {
        guard let client = sender as? IMKTextInput else {
            return
        }

        client.setMarkedText(
            composition,
            selectionRange: selectionRange(),
            replacementRange: replacementRange()
        )
    }

    private func clearMarkedText(to sender: Any!) {
        guard let client = sender as? IMKTextInput else {
            return
        }

        client.setMarkedText(
            "",
            selectionRange: NSRange(location: 0, length: 0),
            replacementRange: replacementRange()
        )

        if let textInputClient = sender as? NSTextInputClient {
            textInputClient.unmarkText()
        }
    }

    private func refreshCandidates() {
        currentCandidates = hasComposition ? queryCandidates() : []
        rebuildCandidateDisplayMap()
        if let selectedCandidateKey,
           candidateByDisplayText[selectedCandidateKey] == nil {
            self.selectedCandidateKey = nil
        }
    }

    private func queryCandidates() -> [TemplateCandidate] {
        do {
            return try bridge.candidates(for: composition)
        } catch {
            NSLog("AgentIME candidate query failed: \(error)")
            return []
        }
    }

    private func rebuildCandidateDisplayMap() {
        currentCandidateDisplayTexts = currentCandidates
            .enumerated()
            .map { index, candidate in
                displayText(for: candidate, at: index)
            }
        candidateByDisplayText = Dictionary(
            uniqueKeysWithValues: zip(currentCandidateDisplayTexts, currentCandidates)
        )
    }

    private func displayText(for candidate: TemplateCandidate, at index: Int) -> String {
        "\(index + 1). \(candidate.title)  [\(candidate.trigger)]  <\(candidate.templateId)>"
    }

    private func updateCandidatePanel() {
        guard let candidatePanel else {
            return
        }

        guard hasComposition, currentCandidates.isEmpty == false else {
            hideCandidatePanel()
            return
        }

        candidatePanel.setCandidateData(currentCandidateDisplayTexts)
        candidatePanel.update()
        if candidatePanel.isVisible() == false {
            candidatePanel.show(kIMKLocateCandidatesBelowHint)
        }
    }

    private func hideCandidatePanel() {
        guard let candidatePanel, candidatePanel.isVisible() else {
            return
        }

        candidatePanel.hide()
    }

    private func resetSession() {
        composition = ""
        currentCandidates = []
        currentCandidateDisplayTexts = []
        selectedCandidateKey = nil
        candidateByDisplayText = [:]
        hideCandidatePanel()
    }
}
