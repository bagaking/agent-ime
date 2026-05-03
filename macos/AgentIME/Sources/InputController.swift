import Cocoa
import InputMethodKit

final class InputController: IMKInputController {
    private lazy var bridge = RustBridge.defaultBridge()
    private var composition = ""
    private var currentCandidates: [TemplateCandidate] = []

    override func inputText(_ string: String!, key keyCode: Int, modifiers flags: Int, client sender: Any!) -> Bool {
        guard let string, !string.isEmpty else {
            return false
        }

        if string == "\r" || string == "\n" {
            return commitTopCandidate(to: sender)
        }

        composition.append(string)
        currentCandidates = bridge.candidates(for: composition)
        return true
    }

    override func candidates(_ sender: Any!) -> [Any]! {
        currentCandidates.map(\.title)
    }

    override func candidateSelectionChanged(_ candidateString: NSAttributedString!) {
        guard let candidate = candidateString?.string else {
            return
        }

        bridge.selectCandidate(title: candidate)
    }

    override func candidateSelected(_ candidateString: NSAttributedString!) {
        guard let candidate = candidateString?.string else {
            return
        }

        bridge.selectCandidate(title: candidate)
    }

    private func commitTopCandidate(to sender: Any!) -> Bool {
        guard let client = sender as? IMKTextInput else {
            return false
        }

        let candidates = currentCandidates.isEmpty ? bridge.candidates(for: composition) : currentCandidates
        guard let first = candidates.first else {
            client.insertText(composition, replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
            composition = ""
            currentCandidates = []
            return true
        }

        let expanded = bridge.expand(templateId: first.templateId) ?? first.preview
        client.insertText(expanded, replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
        composition = ""
        currentCandidates = []
        return true
    }
}
