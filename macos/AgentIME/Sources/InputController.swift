import Cocoa
import InputMethodKit

@objc(InputController)
final class InputController: IMKInputController {
    private static let enterCharacters: Set<String> = ["\r", "\n"]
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
        panel?.setAttributes([IMKCandidatesSendServerKeyEventFirst: NSNumber(value: true)])
        return panel
    }()

    private var composition = ""
    private var currentCandidates: [InputCandidate] = []
    private var currentCandidateDisplayTexts: [String] = []
    private var originalCandidateDisplayText: String?
    private var selectedCandidateKey: String?
    private var candidateByDisplayText: [String: InputCandidate] = [:]

    private var hasComposition: Bool {
        !composition.isEmpty
    }

    override func inputText(_ string: String!, key keyCode: Int, modifiers flags: Int, client sender: Any!) -> Bool {
        guard let string, !string.isEmpty else {
            return false
        }

        if let selectionIndex = candidateSelectionIndex(for: keyCode) {
            return commitCandidate(atDisplayIndex: selectionIndex, to: sender)
        }

        if Self.enterCharacters.contains(string) {
            return commitTopCandidate(to: sender)
        }

        if string == " " {
            return commitSpace(to: sender)
        }

        if string == Self.escapeCharacter {
            return discardComposition(to: sender)
        }

        if string == Self.deleteCharacter {
            return deleteBackward(to: sender)
        }

        guard shouldCompose(string, modifiers: flags) else {
            if hasComposition {
                _ = commitOriginalText(to: sender)
            }
            return false
        }

        let wasComposing = hasComposition
        composition.append(string)
        refreshCandidates()

        if currentCandidates.isEmpty {
            if wasComposing {
                _ = commitOriginalText(to: sender)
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
        _ = commitOriginalText(to: sender)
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
            _ = commitOriginalText(to: sender)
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
            _ = commitOriginalText(to: client())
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

        if currentCandidates.isEmpty {
            refreshCandidates()
        }

        if let selectedCandidateKey {
            return commitDisplayCandidate(displayText: selectedCandidateKey, to: sender)
        }

        return commitOriginalText(to: sender)
    }

    private func commitCandidate(displayText: String, to sender: Any!) {
        _ = commitDisplayCandidate(displayText: displayText, to: sender)
    }

    private func commitCandidate(atDisplayIndex index: Int, to sender: Any!) -> Bool {
        guard currentCandidateDisplayTexts.indices.contains(index) else {
            return false
        }

        return commitDisplayCandidate(displayText: currentCandidateDisplayTexts[index], to: sender)
    }

    private func commitDisplayCandidate(displayText: String, to sender: Any!) -> Bool {
        if displayText == originalCandidateDisplayText {
            return commitOriginalText(to: sender)
        }

        guard let candidate = candidateByDisplayText[displayText] else {
            return commitOriginalText(to: sender)
        }

        return commit(candidate: candidate, to: sender)
    }

    private func commitSpace(to sender: Any!) -> Bool {
        guard hasComposition else {
            return false
        }

        if let selectedCandidateKey,
           selectedCandidateKey != originalCandidateDisplayText {
            return commitDisplayCandidate(displayText: selectedCandidateKey, to: sender)
        }

        if let candidate = currentCandidates.first(where: { candidate in
            if case .rime = candidate {
                return true
            }
            return false
        }) {
            return commit(candidate: candidate, to: sender)
        }

        return commitOriginalText(to: sender, suffix: " ")
    }

    private func candidateSelectionIndex(for keyCode: Int) -> Int? {
        guard hasComposition, currentCandidateDisplayTexts.isEmpty == false else {
            return nil
        }

        guard let index = Self.numberSelectionKeyCodes.firstIndex(of: keyCode),
              currentCandidateDisplayTexts.indices.contains(index) else {
            return nil
        }

        return index
    }

    private func commit(candidate: InputCandidate, to sender: Any!) -> Bool {
        switch candidate {
        case .original:
            return commitOriginalText(to: sender)
        case let .rime(_, _, index):
            return commitRimeCandidate(index: index, to: sender)
        case let .template(template):
            return commitTemplateCandidate(template, to: sender)
        }
    }

    private func commitRimeCandidate(index: Int, to sender: Any!) -> Bool {
        guard let client = sender as? IMKTextInput else {
            return false
        }

        let committedText: String
        do {
            committedText = try bridge.selectRimeCandidate(input: composition, index: index)
        } catch {
            NSLog("AgentIME Rime candidate selection failed: \(error)")
            NSSound.beep()
            return commitOriginalText(to: sender)
        }

        client.insertText(committedText, replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
        resetSession()
        return true
    }

    private func commitTemplateCandidate(_ candidate: TemplateCandidate, to sender: Any!) -> Bool {
        guard let client = sender as? IMKTextInput else {
            return false
        }

        let expanded: String
        do {
            expanded = try bridge.expand(templateId: candidate.templateId)
        } catch {
            NSLog("AgentIME template expansion failed: \(error)")
            NSSound.beep()
            _ = commitOriginalText(to: sender)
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

    private func commitOriginalText(to sender: Any!, suffix: String = "") -> Bool {
        guard hasComposition else {
            resetSession()
            return false
        }

        guard let client = sender as? IMKTextInput else {
            resetSession()
            return false
        }

        client.insertText(composition + suffix, replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
        resetSession()
        return true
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

    private func queryCandidates() -> [InputCandidate] {
        do {
            return try bridge.inputCandidates(for: composition)
        } catch {
            NSLog("AgentIME candidate query failed: \(error)")
            return []
        }
    }

    private func rebuildCandidateDisplayMap() {
        candidateByDisplayText = [:]
        originalCandidateDisplayText = nil

        guard currentCandidates.isEmpty == false else {
            currentCandidateDisplayTexts = []
            return
        }

        currentCandidateDisplayTexts = currentCandidates
            .enumerated()
            .map { index, candidate in
                displayText(for: candidate, at: index)
            }
        originalCandidateDisplayText = currentCandidates
            .enumerated()
            .first { _, candidate in
                if case .original = candidate {
                    return true
                }
                return false
            }
            .map { index, _ in
                currentCandidateDisplayTexts[index]
            }

        candidateByDisplayText = Dictionary(
            uniqueKeysWithValues: zip(currentCandidateDisplayTexts, currentCandidates)
        )
    }

    private func displayText(for candidate: InputCandidate, at index: Int) -> String {
        switch candidate {
        case .original:
            return "\(index + 1). \(composition)  [原文]"
        case let .rime(text, comment, _):
            let suffix = comment.isEmpty ? "[拼音]" : "[\(comment)]"
            return "\(index + 1). \(text)  \(suffix)"
        case let .template(candidate):
            return "\(index + 1). \(candidate.title)  [prompt: \(candidate.trigger)]  <\(candidate.templateId)>"
        }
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
        originalCandidateDisplayText = nil
        selectedCandidateKey = nil
        candidateByDisplayText = [:]
        hideCandidatePanel()
    }
}
