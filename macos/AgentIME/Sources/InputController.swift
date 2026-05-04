import Cocoa
import InputMethodKit

@objc(InputController)
final class InputController: IMKInputController {
    private static let enterCharacters: Set<String> = ["\r", "\n"]
    private static let escapeCharacter = "\u{1B}"
    private static let deleteCharacter = "\u{7F}"
    private static let downArrowKeyCode = 125
    private static let upArrowKeyCode = 126
    // US keyboard virtual key codes for number-row keys 1 through 9.
    private static let numberSelectionKeyCodes = [18, 19, 20, 21, 23, 22, 26, 28, 25]
    private static let navigationKeyCodes: Set<Int> = [123, 124, downArrowKeyCode, upArrowKeyCode]

    private lazy var bridge = RustBridge.defaultBridge()
    private let candidatePanel = CandidatePanel()

    private var composition = ""
    private var currentCandidates: [InputCandidate] = []
    private var currentCandidateDisplayItems: [CandidateDisplayItem] = []
    private var selectedCandidateIndex: Int?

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

        if moveSelectionIfNeeded(keyCode: keyCode) {
            return true
        }

        if isNonComposingKey(string, keyCode: keyCode) {
            return false
        }

        guard shouldCompose(string, modifiers: flags) else {
            if hasComposition {
                _ = commitOriginalText(to: sender)
            }
            return false
        }

        let wasComposing = hasComposition
        composition.append(string)
        selectedCandidateIndex = nil
        refreshCandidates()

        if currentCandidates.isEmpty {
            if wasComposing {
                restoreOriginalCandidate()
            } else {
                resetSession()
                return false
            }
        }

        updateMarkedText(to: sender)
        updateCandidatePanel(to: sender)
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
        case #selector(NSResponder.moveDown(_:)):
            return moveSelectionByCommand(delta: 1)
        case #selector(NSResponder.moveUp(_:)):
            return moveSelectionByCommand(delta: -1)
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
        currentCandidateDisplayItems.map(\.displayText)
    }

    override func candidateSelectionChanged(_ candidateString: NSAttributedString!) {
        guard let candidate = candidateString?.string else {
            return
        }

        selectedCandidateIndex = currentCandidateDisplayItems.firstIndex {
            $0.displayText == candidate
        }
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

    private func moveSelectionIfNeeded(keyCode: Int) -> Bool {
        guard hasComposition, currentCandidates.isEmpty == false else {
            return false
        }

        switch keyCode {
        case Self.downArrowKeyCode:
            moveSelection(delta: 1)
            return true
        case Self.upArrowKeyCode:
            moveSelection(delta: -1)
            return true
        default:
            return false
        }
    }

    private func moveSelectionByCommand(delta: Int) -> Bool {
        guard hasComposition, currentCandidates.isEmpty == false else {
            return false
        }

        moveSelection(delta: delta)
        return true
    }

    private func moveSelection(delta: Int) {
        guard currentCandidates.isEmpty == false else {
            selectedCandidateIndex = nil
            return
        }

        if selectedCandidateIndex == nil {
            selectedCandidateIndex = delta > 0 ? 0 : currentCandidates.count - 1
            candidatePanel.setSelectedIndex(selectedCandidateIndex)
            return
        }

        let currentIndex = selectedCandidateIndex ?? 0
        selectedCandidateIndex = (currentIndex + delta + currentCandidates.count) % currentCandidates.count
        candidatePanel.setSelectedIndex(selectedCandidateIndex)
    }

    private func isNonComposingKey(_ string: String, keyCode: Int) -> Bool {
        if Self.navigationKeyCodes.contains(keyCode) {
            return true
        }

        return string.unicodeScalars.contains { scalar in
            scalar.value >= 0xF700 && scalar.value <= 0xF8FF
        }
    }

    private func deleteBackward(to sender: Any!) -> Bool {
        guard hasComposition else {
            return false
        }

        composition.removeLast()
        selectedCandidateIndex = nil

        if hasComposition {
            refreshCandidates()
            updateMarkedText(to: sender)
            updateCandidatePanel(to: sender)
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

        if let selectedCandidateIndex {
            return commitCandidate(atDisplayIndex: selectedCandidateIndex, to: sender)
        }

        return commitOriginalText(to: sender)
    }

    private func commitCandidate(displayText: String, to sender: Any!) {
        _ = commitDisplayCandidate(displayText: displayText, to: sender)
    }

    private func commitCandidate(atDisplayIndex index: Int, to sender: Any!) -> Bool {
        guard currentCandidates.indices.contains(index) else {
            return false
        }

        return commit(candidate: currentCandidates[index], to: sender)
    }

    private func commitDisplayCandidate(displayText: String, to sender: Any!) -> Bool {
        guard let index = currentCandidateDisplayItems.firstIndex(where: { $0.displayText == displayText }) else {
            return commitOriginalText(to: sender)
        }

        return commitCandidate(atDisplayIndex: index, to: sender)
    }

    private func commitSpace(to sender: Any!) -> Bool {
        guard hasComposition else {
            return false
        }

        if let selectedCandidateIndex {
            return commitCandidate(atDisplayIndex: selectedCandidateIndex, to: sender)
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
        guard hasComposition, currentCandidateDisplayItems.isEmpty == false else {
            return nil
        }

        guard let index = Self.numberSelectionKeyCodes.firstIndex(of: keyCode),
              currentCandidates.indices.contains(index) else {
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
        if let selectedCandidateIndex,
           currentCandidates.indices.contains(selectedCandidateIndex) == false {
            self.selectedCandidateIndex = nil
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
        guard currentCandidates.isEmpty == false else {
            currentCandidateDisplayItems = []
            return
        }

        currentCandidateDisplayItems = currentCandidates
            .enumerated()
            .map { index, candidate in
                displayItem(for: candidate, at: index)
            }
    }

    private func displayItem(for candidate: InputCandidate, at index: Int) -> CandidateDisplayItem {
        switch candidate {
        case .original:
            return CandidateDisplayItem(number: index + 1, primary: composition, secondary: "原文")
        case let .rime(text, comment, _):
            return CandidateDisplayItem(
                number: index + 1,
                primary: text,
                secondary: comment.isEmpty ? nil : comment
            )
        case let .template(candidate):
            return CandidateDisplayItem(
                number: index + 1,
                primary: candidate.title,
                secondary: "prompt: \(candidate.trigger)"
            )
        }
    }

    private func updateCandidatePanel(to sender: Any!) {
        guard hasComposition, currentCandidates.isEmpty == false else {
            hideCandidatePanel()
            return
        }

        updateCandidatePanelLevel(for: sender)
        candidatePanel.show(
            items: currentCandidateDisplayItems,
            selectedIndex: selectedCandidateIndex,
            near: candidateAnchorRect(for: sender),
            onSelectionChanged: { [weak self] index in
                self?.selectedCandidateIndex = index
            },
            onCommit: { [weak self] index in
                guard let self else {
                    return
                }

                _ = self.commitCandidate(atDisplayIndex: index, to: self.client())
            }
        )
    }

    private func hideCandidatePanel() {
        candidatePanel.hide()
    }

    private func updateCandidatePanelLevel(for sender: Any!) {
        let textInput: IMKTextInput? = (sender as? IMKTextInput) ?? client()
        guard let textInput else {
            return
        }

        candidatePanel.setWindowLevel(textInput.windowLevel())
    }

    private func candidateAnchorRect(for sender: Any!) -> NSRect {
        let textInput: IMKTextInput? = (sender as? IMKTextInput) ?? client()
        guard let textInput else {
            return fallbackAnchorRect()
        }

        if let rect = anchorRectFromLineAttributes(textInput) {
            return rect
        }

        if let rect = anchorRectFromCharacterRange(textInput) {
            return rect
        }

        return fallbackAnchorRect()
    }

    private func anchorRectFromLineAttributes(_ textInput: IMKTextInput) -> NSRect? {
        var lineRect = NSRect.zero
        _ = textInput.attributes(
            forCharacterIndex: max(composition.utf16.count - 1, 0),
            lineHeightRectangle: &lineRect
        )

        guard isUsableAnchorRect(lineRect) else {
            return nil
        }

        return lineRect
    }

    private func anchorRectFromCharacterRange(_ textInput: IMKTextInput) -> NSRect? {
        var actualRange = NSRange(location: NSNotFound, length: 0)
        let markedRange = textInput.markedRange()
        let selectedRange = textInput.selectedRange()
        let queryRange: NSRange
        if markedRange.location != NSNotFound {
            queryRange = NSRange(location: markedRange.location, length: max(markedRange.length, 1))
        } else if selectedRange.location != NSNotFound {
            queryRange = NSRange(location: selectedRange.location, length: max(selectedRange.length, 1))
        } else {
            queryRange = NSRange(location: 0, length: max(composition.utf16.count, 1))
        }
        let rect = textInput.firstRect(forCharacterRange: queryRange, actualRange: &actualRange)

        guard isUsableAnchorRect(rect) else {
            return nil
        }

        return rect
    }

    private func isUsableAnchorRect(_ rect: NSRect) -> Bool {
        rect.isEmpty == false
            && rect.origin.x.isNaN == false
            && rect.origin.y.isNaN == false
            && abs(rect.origin.x) < 100_000
            && abs(rect.origin.y) < 100_000
    }

    private func restoreOriginalCandidate() {
        currentCandidates = [.original(text: composition)]
        rebuildCandidateDisplayMap()
    }

    private func fallbackAnchorRect() -> NSRect {
        guard let screen = NSScreen.main else {
            return NSRect(x: 80, y: 700, width: 1, height: 24)
        }

        return NSRect(
            x: screen.visibleFrame.midX - 120,
            y: screen.visibleFrame.midY,
            width: 1,
            height: 24
        )
    }

    private func resetSession() {
        composition = ""
        currentCandidates = []
        currentCandidateDisplayItems = []
        selectedCandidateIndex = nil
        hideCandidatePanel()
    }
}
