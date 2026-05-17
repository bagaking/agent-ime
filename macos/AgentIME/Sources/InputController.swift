import Cocoa
import Carbon.HIToolbox
import InputMethodKit

@objc(InputController)
final class InputController: IMKInputController {
    private struct HandledKeyEvent {
        let eventNumber: Int
        let timestamp: TimeInterval
        let keyCode: UInt16
        let route: InputDiagnostics.Route
        let command: HandledKeyCommand
    }

    private enum HandledKeyCommand: Equatable {
        case commitOriginal
        case cancel
        case deleteBackward
        case deleteForward
        case moveLeft
        case moveRight
        case moveDown
        case moveUp
        case pageUp
        case pageDown
    }

    private static let enterCharacters: Set<String> = ["\r", "\n"]
    private static let escapeCharacter = "\u{1B}"
    private static let deleteCharacter = "\u{7F}"
    private static let forwardDeleteCharacter = "\u{F728}"
    private static let cancelSelector = NSSelectorFromString("cancel:")
    private static let returnKeyCode = 36
    private static let keypadEnterKeyCode = 76
    private static let escapeKeyCode = 53
    private static let deleteKeyCode = 51
    private static let forwardDeleteKeyCode = 117
    private static let leftArrowKeyCode = 123
    private static let rightArrowKeyCode = 124
    private static let downArrowKeyCode = 125
    private static let upArrowKeyCode = 126
    private static let pageUpKeyCode = 116
    private static let pageDownKeyCode = 121
    // US keyboard virtual key codes for number-row keys 1 through 9.
    private static let numberSelectionKeyCodes = [18, 19, 20, 21, 23, 22, 26, 28, 25]
    private static let navigationKeyCodes: Set<Int> = [
        leftArrowKeyCode,
        rightArrowKeyCode,
        downArrowKeyCode,
        upArrowKeyCode,
    ]
    private static let usesInlineMarkedText = false

    private var settings = InputSettings.loadDefault()
    private lazy var bridge = RustBridge.defaultBridge(settings: settings)
    private lazy var candidatePanel = CandidatePanel(layoutDensity: settings.candidateLayoutDensity)
    private lazy var diagnostics = InputDiagnostics(isEnabled: settings.diagnosticsEnabled)

    private var compositionState = CompositionState()
    private var currentCandidates: [InputCandidate] = []
    private var visibleCandidates: [InputCandidate] = []
    private var currentCandidateDisplayItems: [CandidateDisplayItem] = []
    private var selectedCandidateIndex: Int?
    private var defaultCommitIndex: Int?
    private var candidatePageStart = 0
    private var lastHandledKeyEvent: HandledKeyEvent?

    private var hasComposition: Bool {
        compositionState.hasText
    }

    private var composition: String {
        compositionState.text
    }

    private var diagnosticState: InputDiagnostics.State {
        if isSecureInputActive {
            return secureInputDiagnosticState
        }

        return InputDiagnostics.State(
            hasComposition: hasComposition,
            compositionLength: composition.count,
            cursorOffset: compositionState.cursorOffset,
            secureInputActive: isSecureInputActive,
            hostBundleIdentifier: NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
            candidateCount: currentCandidates.count,
            visibleCandidateCount: visibleCandidates.count,
            selectedCandidateIndex: selectedCandidateIndex,
            defaultCommitIndex: defaultCommitIndex,
            candidatePageStart: candidatePageStart
        )
    }

    private var secureInputDiagnosticState: InputDiagnostics.State {
        InputDiagnostics.State(
            hasComposition: false,
            compositionLength: 0,
            cursorOffset: 0,
            secureInputActive: true,
            hostBundleIdentifier: nil,
            candidateCount: 0,
            visibleCandidateCount: 0,
            selectedCandidateIndex: nil,
            defaultCommitIndex: nil,
            candidatePageStart: 0
        )
    }

    override func inputText(_ string: String!, key keyCode: Int, modifiers flags: Int, client sender: Any!) -> Bool {
        handleInputText(
            string,
            key: keyCode,
            modifiers: flags,
            client: sender,
            route: .inputText,
            entryDetail: "overload=keyed string_state=\(diagnosticStringState(string))"
        )
    }

    private func handleInputText(
        _ string: String!,
        key keyCode: Int,
        modifiers flags: Int,
        client sender: Any!,
        route: InputDiagnostics.Route,
        entryDetail: String = "overload=delegated"
    ) -> Bool {
        if isSecureInputActive {
            diagnostics.record(
                .secureInputReset,
                result: .observed,
                route: route,
                state: secureInputDiagnosticState
            )
            resetForSecureInput(to: sender)
            return false
        }

        traceRouteEntered(
            route,
            key: diagnosticKeyDescriptor(keyCode: keyCode, modifiers: flags),
            detail: "\(entryDetail) key_code=\(keyCode)"
        )

        if handleCompositionSpecialKeyByKeyCode(
            keyCode,
            modifiers: flags,
            sender: sender,
            route: route
        ) {
            traceRouteReturned(
                route,
                result: .handled,
                key: diagnosticKeyDescriptor(keyCode: keyCode, modifiers: flags),
                reason: "composition_special_key"
            )
            return true
        }

        guard let string, !string.isEmpty else {
            traceRouteReturned(
                route,
                result: .ignored,
                key: diagnosticKeyDescriptor(keyCode: keyCode, modifiers: flags),
                reason: "empty_string_no_composition_special_key"
            )
            return false
        }

        if let selectionIndex = candidateSelectionIndex(for: keyCode) {
            diagnostics.record(
                .numberSelectionRequested,
                result: .observed,
                route: route,
                key: diagnosticKeyDescriptor(keyCode: keyCode, modifiers: flags),
                state: diagnosticState,
                detail: .selectionIndex(selectionIndex)
            )
            let didCommit = commitVisibleCandidate(atDisplayIndex: selectionIndex, to: sender)
            traceRouteReturned(
                route,
                result: didCommit ? .handled : .ignored,
                key: diagnosticKeyDescriptor(keyCode: keyCode, modifiers: flags),
                reason: "number_selection"
            )
            return didCommit
        }

        if Self.enterCharacters.contains(string) {
            guard hasComposition else {
                traceRouteReturned(
                    route,
                    result: .ignored,
                    key: diagnosticKeyDescriptor(keyCode: keyCode, modifiers: flags),
                    reason: "enter_without_composition"
                )
                return false
            }
            diagnostics.record(
                .originalCommitted,
                result: .observed,
                route: route,
                key: diagnosticKeyDescriptor(keyCode: keyCode, modifiers: flags),
                state: diagnosticState
            )
            markCurrentKeyEvent(.commitOriginal, route: route, fallbackKeyCode: keyCode)
            let didCommit = commitOriginalText(to: sender)
            traceRouteReturned(
                route,
                result: didCommit ? .handled : .ignored,
                key: diagnosticKeyDescriptor(keyCode: keyCode, modifiers: flags),
                reason: "enter_commit_original"
            )
            return didCommit
        }

        if string == " " {
            guard hasComposition else {
                traceRouteReturned(
                    route,
                    result: .ignored,
                    key: diagnosticKeyDescriptor(keyCode: keyCode, modifiers: flags),
                    reason: "space_without_composition"
                )
                return false
            }
            diagnostics.record(
                .candidateCommitted,
                result: .observed,
                route: route,
                key: diagnosticKeyDescriptor(keyCode: keyCode, modifiers: flags),
                state: diagnosticState
            )
            let didCommit = commitSpace(to: sender)
            traceRouteReturned(
                route,
                result: didCommit ? .handled : .ignored,
                key: diagnosticKeyDescriptor(keyCode: keyCode, modifiers: flags),
                reason: "space_commit"
            )
            return didCommit
        }

        if string == Self.escapeCharacter {
            guard hasComposition else {
                traceRouteReturned(
                    route,
                    result: .ignored,
                    key: diagnosticKeyDescriptor(keyCode: keyCode, modifiers: flags),
                    reason: "escape_without_composition"
                )
                return false
            }
            diagnostics.record(
                .compositionCanceled,
                result: .observed,
                route: route,
                key: diagnosticKeyDescriptor(keyCode: keyCode, modifiers: flags),
                state: diagnosticState
            )
            markCurrentKeyEvent(.cancel, route: route, fallbackKeyCode: keyCode)
            let didDiscard = discardComposition(to: sender)
            traceRouteReturned(
                route,
                result: didDiscard ? .handled : .ignored,
                key: diagnosticKeyDescriptor(keyCode: keyCode, modifiers: flags),
                reason: "escape_cancel"
            )
            return didDiscard
        }

        if string == Self.deleteCharacter {
            guard hasComposition else {
                traceRouteReturned(
                    route,
                    result: .ignored,
                    key: diagnosticKeyDescriptor(keyCode: keyCode, modifiers: flags),
                    reason: "delete_char_without_composition"
                )
                return false
            }
            diagnostics.record(
                .compositionDeleteBackward,
                result: .observed,
                route: route,
                key: diagnosticKeyDescriptor(keyCode: keyCode, modifiers: flags),
                state: diagnosticState
            )
            markCurrentKeyEvent(.deleteBackward, route: route, fallbackKeyCode: keyCode)
            let didDelete = deleteBackward(to: sender)
            traceRouteReturned(
                route,
                result: didDelete ? .handled : .ignored,
                key: diagnosticKeyDescriptor(keyCode: keyCode, modifiers: flags),
                reason: "delete_char"
            )
            return didDelete
        }

        if string == Self.forwardDeleteCharacter {
            guard hasComposition else {
                traceRouteReturned(
                    route,
                    result: .ignored,
                    key: diagnosticKeyDescriptor(keyCode: keyCode, modifiers: flags),
                    reason: "forward_delete_char_without_composition"
                )
                return false
            }
            diagnostics.record(
                .compositionDeleteForward,
                result: .observed,
                route: route,
                key: diagnosticKeyDescriptor(keyCode: keyCode, modifiers: flags),
                state: diagnosticState
            )
            markCurrentKeyEvent(.deleteForward, route: route, fallbackKeyCode: keyCode)
            let didDelete = deleteForward(to: sender)
            traceRouteReturned(
                route,
                result: didDelete ? .handled : .ignored,
                key: diagnosticKeyDescriptor(keyCode: keyCode, modifiers: flags),
                reason: "forward_delete_char"
            )
            return didDelete
        }

        if handleNavigationIfNeeded(keyCode: keyCode, modifiers: flags, sender: sender, route: route) {
            traceRouteReturned(
                route,
                result: .handled,
                key: diagnosticKeyDescriptor(keyCode: keyCode, modifiers: flags),
                reason: "navigation"
            )
            return true
        }

        if pageCandidatesByTextShortcut(string, modifiers: flags, sender: sender, route: route) {
            traceRouteReturned(
                route,
                result: .handled,
                key: diagnosticKeyDescriptor(keyCode: keyCode, modifiers: flags),
                reason: "paging_text_shortcut"
            )
            return true
        }

        if isNonComposingKey(string, keyCode: keyCode) {
            traceRouteReturned(
                route,
                result: .ignored,
                key: diagnosticKeyDescriptor(keyCode: keyCode, modifiers: flags),
                reason: "non_composing_key"
            )
            return false
        }

        guard shouldCompose(string, modifiers: flags) else {
            if hasComposition {
                updateCandidatePanel(to: sender)
                traceRouteReturned(
                    route,
                    result: .handled,
                    key: diagnosticKeyDescriptor(keyCode: keyCode, modifiers: flags),
                    reason: "unsupported_modifier_with_composition"
                )
                return true
            }
            traceRouteReturned(
                route,
                result: .ignored,
                key: diagnosticKeyDescriptor(keyCode: keyCode, modifiers: flags),
                reason: "should_not_compose"
            )
            return false
        }

        compositionState.insert(string)
        resetCandidateNavigationAfterCompositionEdit()
        updateCompositionState(to: sender)
        diagnostics.record(
            .compositionInserted,
            result: .handled,
            route: route,
            key: diagnosticKeyDescriptor(keyCode: keyCode, modifiers: flags),
            state: diagnosticState
        )
        traceRouteReturned(
            route,
            result: .handled,
            key: diagnosticKeyDescriptor(keyCode: keyCode, modifiers: flags),
            reason: "composition_inserted"
        )
        return true
    }

    override func handle(_ event: NSEvent!, client sender: Any!) -> Bool {
        guard let event, event.type == .keyDown else {
            return false
        }

        if isSecureInputActive {
            diagnostics.record(
                .secureInputReset,
                result: .observed,
                route: .handle,
                state: secureInputDiagnosticState
            )
            resetForSecureInput(to: sender)
            return false
        }

        traceRouteEntered(
            .handle,
            key: diagnosticKeyDescriptor(keyCode: Int(event.keyCode), modifiers: event.modifierFlags),
            detail: "event_number=\(event.eventNumber) string_state=\(diagnosticStringState(event.characters))"
        )

        if let command = handledKeyCommand(for: event),
           consumeDuplicateHandledKeyEvent(command, event: event, route: .handle) {
            traceRouteReturned(
                .handle,
                result: .handled,
                key: diagnosticKeyDescriptor(keyCode: Int(event.keyCode), modifiers: event.modifierFlags),
                reason: "duplicate_consumed"
            )
            return true
        }

        if hasComposition {
            switch Int(event.keyCode) {
            case Self.deleteKeyCode:
                diagnostics.record(
                    .compositionDeleteBackward,
                    result: .observed,
                    route: .handle,
                    key: diagnosticKeyDescriptor(keyCode: Int(event.keyCode), modifiers: event.modifierFlags),
                    state: diagnosticState
                )
                markHandledKeyEvent(.deleteBackward, event: event, route: .handle)
                let didDelete = deleteBackward(to: sender)
                traceRouteReturned(
                    .handle,
                    result: didDelete ? .handled : .ignored,
                    key: diagnosticKeyDescriptor(keyCode: Int(event.keyCode), modifiers: event.modifierFlags),
                    reason: "delete_key"
                )
                return didDelete
            case Self.forwardDeleteKeyCode:
                diagnostics.record(
                    .compositionDeleteForward,
                    result: .observed,
                    route: .handle,
                    key: diagnosticKeyDescriptor(keyCode: Int(event.keyCode), modifiers: event.modifierFlags),
                    state: diagnosticState
                )
                markHandledKeyEvent(.deleteForward, event: event, route: .handle)
                let didDelete = deleteForward(to: sender)
                traceRouteReturned(
                    .handle,
                    result: didDelete ? .handled : .ignored,
                    key: diagnosticKeyDescriptor(keyCode: Int(event.keyCode), modifiers: event.modifierFlags),
                    reason: "forward_delete_key"
                )
                return didDelete
            case Self.rightArrowKeyCode:
                diagnostics.record(
                    .compositionCursorMoved,
                    result: .observed,
                    route: .handle,
                    key: diagnosticKeyDescriptor(keyCode: Int(event.keyCode), modifiers: event.modifierFlags),
                    state: diagnosticState,
                    detail: .movement(.forward)
                )
                markHandledKeyEvent(.moveRight, event: event, route: .handle)
                let didMove = moveHorizontally(delta: 1, modifiers: event.modifierFlags, sender: sender)
                traceRouteReturned(
                    .handle,
                    result: didMove ? .handled : .ignored,
                    key: diagnosticKeyDescriptor(keyCode: Int(event.keyCode), modifiers: event.modifierFlags),
                    reason: "move_right_key"
                )
                return didMove
            case Self.leftArrowKeyCode:
                diagnostics.record(
                    .compositionCursorMoved,
                    result: .observed,
                    route: .handle,
                    key: diagnosticKeyDescriptor(keyCode: Int(event.keyCode), modifiers: event.modifierFlags),
                    state: diagnosticState,
                    detail: .movement(.backward)
                )
                markHandledKeyEvent(.moveLeft, event: event, route: .handle)
                let didMove = moveHorizontally(delta: -1, modifiers: event.modifierFlags, sender: sender)
                traceRouteReturned(
                    .handle,
                    result: didMove ? .handled : .ignored,
                    key: diagnosticKeyDescriptor(keyCode: Int(event.keyCode), modifiers: event.modifierFlags),
                    reason: "move_left_key"
                )
                return didMove
            case Self.downArrowKeyCode:
                guard visibleCandidates.isEmpty == false else {
                    traceRouteReturned(
                        .handle,
                        result: .handled,
                        key: diagnosticKeyDescriptor(keyCode: Int(event.keyCode), modifiers: event.modifierFlags),
                        reason: "move_down_no_visible_candidates"
                    )
                    return true
                }
                diagnostics.record(
                    .candidateSelectionChanged,
                    result: .observed,
                    route: .handle,
                    key: diagnosticKeyDescriptor(keyCode: Int(event.keyCode), modifiers: event.modifierFlags),
                    state: diagnosticState,
                    detail: .movement(.forward)
                )
                markHandledKeyEvent(.moveDown, event: event, route: .handle)
                moveSelection(delta: 1)
                traceRouteReturned(
                    .handle,
                    result: .handled,
                    key: diagnosticKeyDescriptor(keyCode: Int(event.keyCode), modifiers: event.modifierFlags),
                    reason: "move_down_key"
                )
                return true
            case Self.upArrowKeyCode:
                guard visibleCandidates.isEmpty == false else {
                    traceRouteReturned(
                        .handle,
                        result: .handled,
                        key: diagnosticKeyDescriptor(keyCode: Int(event.keyCode), modifiers: event.modifierFlags),
                        reason: "move_up_no_visible_candidates"
                    )
                    return true
                }
                diagnostics.record(
                    .candidateSelectionChanged,
                    result: .observed,
                    route: .handle,
                    key: diagnosticKeyDescriptor(keyCode: Int(event.keyCode), modifiers: event.modifierFlags),
                    state: diagnosticState,
                    detail: .movement(.backward)
                )
                markHandledKeyEvent(.moveUp, event: event, route: .handle)
                moveSelection(delta: -1)
                traceRouteReturned(
                    .handle,
                    result: .handled,
                    key: diagnosticKeyDescriptor(keyCode: Int(event.keyCode), modifiers: event.modifierFlags),
                    reason: "move_up_key"
                )
                return true
            case Self.pageDownKeyCode:
                diagnostics.record(
                    .candidatePageChanged,
                    result: .observed,
                    route: .handle,
                    key: diagnosticKeyDescriptor(keyCode: Int(event.keyCode), modifiers: event.modifierFlags),
                    state: diagnosticState,
                    detail: .movement(.forward)
                )
                markHandledKeyEvent(.pageDown, event: event, route: .handle)
                pageCandidates(delta: 1)
                updateCandidatePanel(to: sender)
                traceRouteReturned(
                    .handle,
                    result: .handled,
                    key: diagnosticKeyDescriptor(keyCode: Int(event.keyCode), modifiers: event.modifierFlags),
                    reason: "page_down_key"
                )
                return true
            case Self.pageUpKeyCode:
                diagnostics.record(
                    .candidatePageChanged,
                    result: .observed,
                    route: .handle,
                    key: diagnosticKeyDescriptor(keyCode: Int(event.keyCode), modifiers: event.modifierFlags),
                    state: diagnosticState,
                    detail: .movement(.backward)
                )
                markHandledKeyEvent(.pageUp, event: event, route: .handle)
                pageCandidates(delta: -1)
                updateCandidatePanel(to: sender)
                traceRouteReturned(
                    .handle,
                    result: .handled,
                    key: diagnosticKeyDescriptor(keyCode: Int(event.keyCode), modifiers: event.modifierFlags),
                    reason: "page_up_key"
                )
                return true
            default:
                break
            }
        }

        guard let string = event.characters, string.isEmpty == false else {
            traceRouteReturned(
                .handle,
                result: .ignored,
                key: diagnosticKeyDescriptor(keyCode: Int(event.keyCode), modifiers: event.modifierFlags),
                reason: "empty_event_characters"
            )
            return false
        }

        if hasComposition, Self.enterCharacters.contains(string) {
            diagnostics.record(
                .originalCommitted,
                result: .observed,
                route: .handle,
                key: diagnosticKeyDescriptor(keyCode: Int(event.keyCode), modifiers: event.modifierFlags),
                state: diagnosticState
            )
            markHandledKeyEvent(.commitOriginal, event: event, route: .handle)
            let didCommit = commitOriginalText(to: sender)
            traceRouteReturned(
                .handle,
                result: didCommit ? .handled : .ignored,
                key: diagnosticKeyDescriptor(keyCode: Int(event.keyCode), modifiers: event.modifierFlags),
                reason: "enter_commit_original"
            )
            return didCommit
        }

        if hasComposition, string == Self.escapeCharacter {
            diagnostics.record(
                .compositionCanceled,
                result: .observed,
                route: .handle,
                key: diagnosticKeyDescriptor(keyCode: Int(event.keyCode), modifiers: event.modifierFlags),
                state: diagnosticState
            )
            markHandledKeyEvent(.cancel, event: event, route: .handle)
            let didDiscard = discardComposition(to: sender)
            traceRouteReturned(
                .handle,
                result: didDiscard ? .handled : .ignored,
                key: diagnosticKeyDescriptor(keyCode: Int(event.keyCode), modifiers: event.modifierFlags),
                reason: "escape_cancel"
            )
            return didDiscard
        }

        return handleInputText(
            string,
            key: Int(event.keyCode),
            modifiers: Int(event.modifierFlags.rawValue),
            client: sender,
            route: .handle,
            entryDetail: "delegated_from_handle string_state=\(diagnosticStringState(string))"
        )
    }

    override func inputText(_ string: String!, client sender: Any!) -> Bool {
        let event = NSApp.currentEvent
        return handleInputText(
            string,
            key: event.map { Int($0.keyCode) } ?? 0,
            modifiers: event.map { Int($0.modifierFlags.rawValue) } ?? 0,
            client: sender,
            route: .inputText,
            entryDetail: "overload=unkeyed string_state=\(diagnosticStringState(string)) event_present=\(event != nil)"
        )
    }

    override func recognizedEvents(_ sender: Any!) -> Int {
        Int(NSEvent.EventTypeMask.keyDown.rawValue)
    }

    override func didCommand(by aSelector: Selector!, client sender: Any!) -> Bool {
        if isSecureInputActive {
            diagnostics.record(
                .secureInputReset,
                result: .observed,
                route: .didCommand,
                state: secureInputDiagnosticState
            )
            resetForSecureInput(to: sender)
            return false
        }

        traceRouteEntered(
            .didCommand,
            key: diagnosticKeyDescriptorForCurrentEvent(),
            detail: "selector=\(aSelector.map { NSStringFromSelector($0) } ?? "nil")"
        )

        switch aSelector {
        case #selector(NSResponder.insertNewline(_:)),
            #selector(NSResponder.insertLineBreak(_:)):
            if consumeDuplicateCommand(.commitOriginal) {
                traceRouteReturned(
                    .didCommand,
                    result: .handled,
                    key: diagnosticKeyDescriptorForCurrentEvent(),
                    reason: "duplicate_commit_original"
                )
                return true
            }
            guard hasComposition else {
                traceRouteReturned(
                    .didCommand,
                    result: .ignored,
                    key: diagnosticKeyDescriptorForCurrentEvent(),
                    reason: "insert_newline_without_composition"
                )
                return false
            }
            diagnostics.record(
                .originalCommitted,
                result: .observed,
                route: .didCommand,
                key: diagnosticKeyDescriptorForCurrentEvent(),
                state: diagnosticState
            )
            markCurrentKeyEvent(.commitOriginal, route: .didCommand, fallbackKeyCode: Self.returnKeyCode)
            let didCommit = commitOriginalText(to: sender)
            traceRouteReturned(
                .didCommand,
                result: didCommit ? .handled : .ignored,
                key: diagnosticKeyDescriptorForCurrentEvent(),
                reason: "insert_newline_commit_original"
            )
            return didCommit
        case #selector(NSResponder.deleteBackward(_:)):
            if consumeDuplicateCommand(.deleteBackward) {
                traceRouteReturned(
                    .didCommand,
                    result: .handled,
                    key: diagnosticKeyDescriptorForCurrentEvent(),
                    reason: "duplicate_delete_backward"
                )
                return true
            }
            guard hasComposition else {
                traceRouteReturned(
                    .didCommand,
                    result: .ignored,
                    key: diagnosticKeyDescriptorForCurrentEvent(),
                    reason: "delete_backward_without_composition"
                )
                return false
            }
            diagnostics.record(
                .compositionDeleteBackward,
                result: .observed,
                route: .didCommand,
                key: diagnosticKeyDescriptorForCurrentEvent(),
                state: diagnosticState
            )
            markCurrentKeyEvent(.deleteBackward, route: .didCommand, fallbackKeyCode: Self.deleteKeyCode)
            let didDelete = deleteBackward(to: sender)
            traceRouteReturned(
                .didCommand,
                result: didDelete ? .handled : .ignored,
                key: diagnosticKeyDescriptorForCurrentEvent(),
                reason: "delete_backward"
            )
            return didDelete
        case #selector(NSResponder.deleteForward(_:)):
            if consumeDuplicateCommand(.deleteForward) {
                traceRouteReturned(
                    .didCommand,
                    result: .handled,
                    key: diagnosticKeyDescriptorForCurrentEvent(),
                    reason: "duplicate_delete_forward"
                )
                return true
            }
            guard hasComposition else {
                traceRouteReturned(
                    .didCommand,
                    result: .ignored,
                    key: diagnosticKeyDescriptorForCurrentEvent(),
                    reason: "delete_forward_without_composition"
                )
                return false
            }
            diagnostics.record(
                .compositionDeleteForward,
                result: .observed,
                route: .didCommand,
                key: diagnosticKeyDescriptorForCurrentEvent(),
                state: diagnosticState
            )
            markCurrentKeyEvent(.deleteForward, route: .didCommand, fallbackKeyCode: Self.forwardDeleteKeyCode)
            let didDelete = deleteForward(to: sender)
            traceRouteReturned(
                .didCommand,
                result: didDelete ? .handled : .ignored,
                key: diagnosticKeyDescriptorForCurrentEvent(),
                reason: "delete_forward"
            )
            return didDelete
        case #selector(NSResponder.cancelOperation(_:)),
            Self.cancelSelector:
            if consumeDuplicateCommand(.cancel) {
                traceRouteReturned(
                    .didCommand,
                    result: .handled,
                    key: diagnosticKeyDescriptorForCurrentEvent(),
                    reason: "duplicate_cancel"
                )
                return true
            }
            guard hasComposition else {
                traceRouteReturned(
                    .didCommand,
                    result: .ignored,
                    key: diagnosticKeyDescriptorForCurrentEvent(),
                    reason: "cancel_without_composition"
                )
                return false
            }
            diagnostics.record(
                .compositionCanceled,
                result: .observed,
                route: .didCommand,
                key: diagnosticKeyDescriptorForCurrentEvent(),
                state: diagnosticState
            )
            markCurrentKeyEvent(.cancel, route: .didCommand, fallbackKeyCode: Self.escapeKeyCode)
            let didDiscard = discardComposition(to: sender)
            traceRouteReturned(
                .didCommand,
                result: didDiscard ? .handled : .ignored,
                key: diagnosticKeyDescriptorForCurrentEvent(),
                reason: "cancel"
            )
            return didDiscard
        case #selector(NSResponder.moveDown(_:)):
            if consumeDuplicateCommand(.moveDown) {
                traceRouteReturned(.didCommand, result: .handled, key: diagnosticKeyDescriptorForCurrentEvent(), reason: "duplicate_move_down")
                return true
            }
            guard hasComposition else {
                traceRouteReturned(.didCommand, result: .ignored, key: diagnosticKeyDescriptorForCurrentEvent(), reason: "move_down_without_composition")
                return false
            }
            markCurrentKeyEvent(.moveDown, route: .didCommand, fallbackKeyCode: Self.downArrowKeyCode)
            let didMove = moveSelectionByCommand(delta: 1)
            traceRouteReturned(.didCommand, result: didMove ? .handled : .ignored, key: diagnosticKeyDescriptorForCurrentEvent(), reason: "move_down")
            return didMove
        case #selector(NSResponder.moveUp(_:)):
            if consumeDuplicateCommand(.moveUp) {
                traceRouteReturned(.didCommand, result: .handled, key: diagnosticKeyDescriptorForCurrentEvent(), reason: "duplicate_move_up")
                return true
            }
            guard hasComposition else {
                traceRouteReturned(.didCommand, result: .ignored, key: diagnosticKeyDescriptorForCurrentEvent(), reason: "move_up_without_composition")
                return false
            }
            markCurrentKeyEvent(.moveUp, route: .didCommand, fallbackKeyCode: Self.upArrowKeyCode)
            let didMove = moveSelectionByCommand(delta: -1)
            traceRouteReturned(.didCommand, result: didMove ? .handled : .ignored, key: diagnosticKeyDescriptorForCurrentEvent(), reason: "move_up")
            return didMove
        case #selector(NSResponder.moveRight(_:)):
            if consumeDuplicateCommand(.moveRight) {
                traceRouteReturned(.didCommand, result: .handled, key: diagnosticKeyDescriptorForCurrentEvent(), reason: "duplicate_move_right")
                return true
            }
            guard hasComposition else {
                traceRouteReturned(.didCommand, result: .ignored, key: diagnosticKeyDescriptorForCurrentEvent(), reason: "move_right_without_composition")
                return false
            }
            diagnostics.record(
                .compositionCursorMoved,
                result: .observed,
                route: .didCommand,
                key: diagnosticKeyDescriptorForCurrentEvent(),
                state: diagnosticState,
                detail: .movement(.forward)
            )
            markCurrentKeyEvent(.moveRight, route: .didCommand, fallbackKeyCode: Self.rightArrowKeyCode)
            let didMove = moveHorizontally(delta: 1, modifiers: modifierFlagsForCurrentEvent(), sender: sender)
            traceRouteReturned(.didCommand, result: didMove ? .handled : .ignored, key: diagnosticKeyDescriptorForCurrentEvent(), reason: "move_right")
            return didMove
        case #selector(NSResponder.moveLeft(_:)):
            if consumeDuplicateCommand(.moveLeft) {
                traceRouteReturned(.didCommand, result: .handled, key: diagnosticKeyDescriptorForCurrentEvent(), reason: "duplicate_move_left")
                return true
            }
            guard hasComposition else {
                traceRouteReturned(.didCommand, result: .ignored, key: diagnosticKeyDescriptorForCurrentEvent(), reason: "move_left_without_composition")
                return false
            }
            diagnostics.record(
                .compositionCursorMoved,
                result: .observed,
                route: .didCommand,
                key: diagnosticKeyDescriptorForCurrentEvent(),
                state: diagnosticState,
                detail: .movement(.backward)
            )
            markCurrentKeyEvent(.moveLeft, route: .didCommand, fallbackKeyCode: Self.leftArrowKeyCode)
            let didMove = moveHorizontally(delta: -1, modifiers: modifierFlagsForCurrentEvent(), sender: sender)
            traceRouteReturned(.didCommand, result: didMove ? .handled : .ignored, key: diagnosticKeyDescriptorForCurrentEvent(), reason: "move_left")
            return didMove
        case #selector(NSResponder.pageDown(_:)):
            if consumeDuplicateCommand(.pageDown) {
                traceRouteReturned(.didCommand, result: .handled, key: diagnosticKeyDescriptorForCurrentEvent(), reason: "duplicate_page_down")
                return true
            }
            guard hasComposition else {
                traceRouteReturned(.didCommand, result: .ignored, key: diagnosticKeyDescriptorForCurrentEvent(), reason: "page_down_without_composition")
                return false
            }
            markCurrentKeyEvent(.pageDown, route: .didCommand, fallbackKeyCode: Self.pageDownKeyCode)
            let didPage = pageCandidatesByCommand(delta: 1, sender: sender)
            traceRouteReturned(.didCommand, result: didPage ? .handled : .ignored, key: diagnosticKeyDescriptorForCurrentEvent(), reason: "page_down")
            return didPage
        case #selector(NSResponder.pageUp(_:)):
            if consumeDuplicateCommand(.pageUp) {
                traceRouteReturned(.didCommand, result: .handled, key: diagnosticKeyDescriptorForCurrentEvent(), reason: "duplicate_page_up")
                return true
            }
            guard hasComposition else {
                traceRouteReturned(.didCommand, result: .ignored, key: diagnosticKeyDescriptorForCurrentEvent(), reason: "page_up_without_composition")
                return false
            }
            markCurrentKeyEvent(.pageUp, route: .didCommand, fallbackKeyCode: Self.pageUpKeyCode)
            let didPage = pageCandidatesByCommand(delta: -1, sender: sender)
            traceRouteReturned(.didCommand, result: didPage ? .handled : .ignored, key: diagnosticKeyDescriptorForCurrentEvent(), reason: "page_up")
            return didPage
        case #selector(NSResponder.deleteToBeginningOfLine(_:)),
            #selector(NSResponder.deleteToBeginningOfParagraph(_:)),
            #selector(NSResponder.deleteToEndOfLine(_:)),
            #selector(NSResponder.deleteToEndOfParagraph(_:)),
            #selector(NSResponder.deleteWordBackward(_:)),
            #selector(NSResponder.deleteWordForward(_:)):
            traceRouteReturned(
                .didCommand,
                result: hasComposition ? .handled : .ignored,
                key: diagnosticKeyDescriptorForCurrentEvent(),
                reason: "bulk_delete_command"
            )
            return hasComposition
        default:
            traceRouteReturned(
                .didCommand,
                result: .ignored,
                key: diagnosticKeyDescriptorForCurrentEvent(),
                reason: "unhandled_selector"
            )
            return false
        }
    }

    override func composedString(_ sender: Any!) -> Any! {
        Self.usesInlineMarkedText ? composition : ""
    }

    override func originalString(_ sender: Any!) -> NSAttributedString! {
        NSAttributedString(string: Self.usesInlineMarkedText ? composition : "")
    }

    override func commitComposition(_ sender: Any!) {
        guard hasComposition else {
            resetSession()
            return
        }

        updateCandidatePanel(to: sender)
    }

    override func cancelComposition() {
        _ = discardComposition(to: client())
    }

    override func selectionRange() -> NSRange {
        NSRange(location: compositionState.cursorUTF16Offset, length: 0)
    }

    override func replacementRange() -> NSRange {
        NSRange(location: NSNotFound, length: NSNotFound)
    }

    override func activateServer(_ sender: Any!) {
        traceRouteEntered(.lifecycle, detail: "callback=activate_server")
        resetSession()
        diagnostics.record(.serverActivated, route: .lifecycle, state: diagnosticState)
        traceRouteReturned(.lifecycle, result: .handled, reason: "activate_server_reset")
    }

    override func deactivateServer(_ sender: Any!) {
        traceRouteEntered(.lifecycle, detail: "callback=deactivate_server")
        discardCompositionForLifecycle(to: sender)
        diagnostics.record(.serverDeactivated, route: .lifecycle, state: diagnosticState)
        traceRouteReturned(.lifecycle, result: .handled, reason: "deactivate_server_discard")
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

    override func menu() -> NSMenu! {
        let menu = NSMenu(title: "AgentIME")
        let settingsItem = NSMenuItem(
            title: "AgentIME 设置...",
            action: #selector(showPreferences(_:)),
            keyEquivalent: ""
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        let copyDiagnosticsItem = NSMenuItem(
            title: "复制诊断信息",
            action: #selector(copyDiagnostics(_:)),
            keyEquivalent: ""
        )
        copyDiagnosticsItem.target = self
        copyDiagnosticsItem.isEnabled = settings.diagnosticsEnabled
        menu.addItem(copyDiagnosticsItem)

        let clearDiagnosticsItem = NSMenuItem(
            title: "清空诊断信息",
            action: #selector(clearDiagnostics(_:)),
            keyEquivalent: ""
        )
        clearDiagnosticsItem.target = self
        clearDiagnosticsItem.isEnabled = settings.diagnosticsEnabled
        menu.addItem(clearDiagnosticsItem)
        return menu
    }

    override func showPreferences(_ sender: Any!) {
        InputSettingsWindowController.shared.show(settings: settings) { [weak self] newSettings in
            self?.applySettings(newSettings)
        }
    }

    @objc private func copyDiagnostics(_ sender: Any!) {
        let didCopy = diagnostics.copyReportToPasteboard()
        diagnostics.record(
            .diagnosticsCopied,
            result: didCopy ? .handled : .failed,
            route: .menu,
            state: diagnosticState
        )
        if didCopy == false {
            NSSound.beep()
        }
    }

    @objc private func clearDiagnostics(_ sender: Any!) {
        diagnostics.clear()
        diagnostics.record(.diagnosticsCleared, result: .handled, route: .menu, state: diagnosticState)
    }

    override func inputControllerWillClose() {
        traceRouteEntered(.lifecycle, detail: "callback=input_controller_will_close")
        discardCompositionForLifecycle(to: client())
        diagnostics.record(.controllerClosed, route: .lifecycle, state: diagnosticState)
        traceRouteReturned(.lifecycle, result: .handled, reason: "controller_close_discard")
    }

    private func shouldCompose(_ string: String, modifiers flags: Int) -> Bool {
        let modifiers = NSEvent.ModifierFlags(rawValue: UInt(flags))
        if modifiers.intersection([.command, .control, .option]).isEmpty == false {
            return false
        }

        return string.rangeOfCharacter(from: .controlCharacters) == nil
    }

    private func applySettings(_ newSettings: InputSettings) {
        settings = newSettings
        diagnostics.isEnabled = settings.diagnosticsEnabled
        if settings.diagnosticsEnabled == false {
            diagnostics.clear()
        }
        bridge = RustBridge.defaultBridge(settings: settings)
        candidatePanel.hide()
        candidatePanel = CandidatePanel(layoutDensity: settings.candidateLayoutDensity)
        if hasComposition {
            updateCompositionState(to: client())
        }
        diagnostics.record(
            .settingsApplied,
            state: diagnosticState,
            detail: .settings(InputDiagnostics.SettingsSnapshot(settings: newSettings))
        )
    }

    private func handleNavigationIfNeeded(
        keyCode: Int,
        modifiers flags: Int,
        sender: Any!,
        route: InputDiagnostics.Route
    ) -> Bool {
        guard hasComposition else {
            return false
        }

        let key = diagnosticKeyDescriptor(keyCode: keyCode, modifiers: flags)
        switch keyCode {
        case Self.downArrowKeyCode:
            guard visibleCandidates.isEmpty == false else {
                return true
            }
            diagnostics.record(
                .candidateSelectionChanged,
                result: .observed,
                route: route,
                key: key,
                state: diagnosticState
            )
            markCurrentKeyEvent(.moveDown, route: route, fallbackKeyCode: keyCode)
            moveSelection(delta: 1)
            return true
        case Self.upArrowKeyCode:
            guard visibleCandidates.isEmpty == false else {
                return true
            }
            diagnostics.record(
                .candidateSelectionChanged,
                result: .observed,
                route: route,
                key: key,
                state: diagnosticState
            )
            markCurrentKeyEvent(.moveUp, route: route, fallbackKeyCode: keyCode)
            moveSelection(delta: -1)
            return true
        case Self.rightArrowKeyCode:
            diagnostics.record(
                .compositionCursorMoved,
                result: .observed,
                route: route,
                key: key,
                state: diagnosticState
            )
            markCurrentKeyEvent(.moveRight, route: route, fallbackKeyCode: keyCode)
            return moveHorizontally(delta: 1, modifiers: NSEvent.ModifierFlags(rawValue: UInt(flags)), sender: sender)
        case Self.leftArrowKeyCode:
            diagnostics.record(
                .compositionCursorMoved,
                result: .observed,
                route: route,
                key: key,
                state: diagnosticState
            )
            markCurrentKeyEvent(.moveLeft, route: route, fallbackKeyCode: keyCode)
            return moveHorizontally(delta: -1, modifiers: NSEvent.ModifierFlags(rawValue: UInt(flags)), sender: sender)
        case Self.pageDownKeyCode:
            diagnostics.record(
                .candidatePageChanged,
                result: .observed,
                route: route,
                key: key,
                state: diagnosticState
            )
            markCurrentKeyEvent(.pageDown, route: route, fallbackKeyCode: keyCode)
            pageCandidates(delta: 1)
            updateCandidatePanel(to: sender)
            return true
        case Self.pageUpKeyCode:
            diagnostics.record(
                .candidatePageChanged,
                result: .observed,
                route: route,
                key: key,
                state: diagnosticState
            )
            markCurrentKeyEvent(.pageUp, route: route, fallbackKeyCode: keyCode)
            pageCandidates(delta: -1)
            updateCandidatePanel(to: sender)
            return true
        default:
            return false
        }
    }

    private func handleCompositionSpecialKeyByKeyCode(
        _ keyCode: Int,
        modifiers flags: Int,
        sender: Any!,
        route: InputDiagnostics.Route
    ) -> Bool {
        guard hasComposition else {
            return false
        }

        switch keyCode {
        case Self.deleteKeyCode:
            diagnostics.record(
                .compositionDeleteBackward,
                result: .observed,
                route: route,
                key: diagnosticKeyDescriptor(keyCode: keyCode, modifiers: flags),
                state: diagnosticState
            )
            markCurrentKeyEvent(.deleteBackward, route: route, fallbackKeyCode: keyCode)
            return deleteBackward(to: sender)
        case Self.forwardDeleteKeyCode:
            diagnostics.record(
                .compositionDeleteForward,
                result: .observed,
                route: route,
                key: diagnosticKeyDescriptor(keyCode: keyCode, modifiers: flags),
                state: diagnosticState
            )
            markCurrentKeyEvent(.deleteForward, route: route, fallbackKeyCode: keyCode)
            return deleteForward(to: sender)
        case Self.returnKeyCode, Self.keypadEnterKeyCode:
            diagnostics.record(
                .originalCommitted,
                result: .observed,
                route: route,
                key: diagnosticKeyDescriptor(keyCode: keyCode, modifiers: flags),
                state: diagnosticState
            )
            markCurrentKeyEvent(.commitOriginal, route: route, fallbackKeyCode: keyCode)
            return commitOriginalText(to: sender)
        case Self.escapeKeyCode:
            diagnostics.record(
                .compositionCanceled,
                result: .observed,
                route: route,
                key: diagnosticKeyDescriptor(keyCode: keyCode, modifiers: flags),
                state: diagnosticState
            )
            markCurrentKeyEvent(.cancel, route: route, fallbackKeyCode: keyCode)
            return discardComposition(to: sender)
        default:
            if let command = handledKeyCommand(forKeyCode: keyCode),
               consumeDuplicateHandledKeyEvent(command, event: NSApp.currentEvent, route: route) {
                return true
            }
            return false
        }
    }

    private func hasNoCommandModifiers(_ flags: Int) -> Bool {
        hasNoCommandModifiers(NSEvent.ModifierFlags(rawValue: UInt(flags)))
    }

    private func hasNoCommandModifiers(_ modifiers: NSEvent.ModifierFlags) -> Bool {
        return modifiers.intersection([.command, .control, .option, .shift]).isEmpty
    }

    private func diagnosticKeyDescriptor(keyCode: Int, modifiers flags: Int) -> InputDiagnostics.KeyDescriptor {
        diagnosticKeyDescriptor(
            keyCode: keyCode,
            modifiers: NSEvent.ModifierFlags(rawValue: UInt(flags))
        )
    }

    private func diagnosticKeyDescriptor(
        keyCode: Int,
        modifiers: NSEvent.ModifierFlags
    ) -> InputDiagnostics.KeyDescriptor {
        InputDiagnostics.keyDescriptor(keyCode: keyCode, modifiers: modifiers)
    }

    private func diagnosticKeyDescriptorForCurrentEvent() -> InputDiagnostics.KeyDescriptor? {
        guard let event = NSApp.currentEvent else {
            return nil
        }
        return diagnosticKeyDescriptor(keyCode: Int(event.keyCode), modifiers: event.modifierFlags)
    }

    private func diagnosticStateIfEnabled() -> InputDiagnostics.State? {
        guard diagnostics.isEnabled else {
            return nil
        }
        return diagnosticState
    }

    private func traceRouteEntered(
        _ route: InputDiagnostics.Route,
        key: InputDiagnostics.KeyDescriptor? = nil,
        detail: String
    ) {
        diagnostics.record(
            .routeEntered,
            result: .observed,
            route: route,
            key: key,
            state: diagnosticState,
            detail: .trace(detail)
        )
    }

    private func traceRouteReturned(
        _ route: InputDiagnostics.Route,
        result: InputDiagnostics.Result,
        key: InputDiagnostics.KeyDescriptor? = nil,
        reason: String
    ) {
        diagnostics.record(
            .routeReturned,
            result: result,
            route: route,
            key: key,
            state: diagnosticState,
            detail: .trace("reason=\(reason)")
        )
    }

    private func diagnosticStringState(_ string: String?) -> String {
        guard let string else {
            return "nil"
        }

        return string.isEmpty ? "empty" : "non_empty length=\(string.count)"
    }

    private func modifierFlagsForCurrentEvent() -> NSEvent.ModifierFlags {
        NSApp.currentEvent?.modifierFlags ?? []
    }

    private func moveSelectionByCommand(delta: Int) -> Bool {
        guard hasComposition else {
            return false
        }

        guard visibleCandidates.isEmpty == false else {
            diagnostics.record(
                .candidateSelectionChanged,
                result: .ignored,
                route: .didCommand,
                state: diagnosticState,
                detail: .movement(InputDiagnostics.Direction(delta: delta))
            )
            return true
        }

        diagnostics.record(
            .candidateSelectionChanged,
            result: .observed,
            route: .didCommand,
            state: diagnosticState,
            detail: .movement(InputDiagnostics.Direction(delta: delta))
        )
        moveSelection(delta: delta)
        return true
    }

    private func pageCandidatesByCommand(delta: Int, sender: Any!) -> Bool {
        guard hasComposition else {
            return false
        }

        diagnostics.record(
            .candidatePageChanged,
            result: .observed,
            route: .didCommand,
            state: diagnosticState,
            detail: .movement(InputDiagnostics.Direction(delta: delta))
        )
        pageCandidates(delta: delta)
        updateCandidatePanel(to: sender)
        return true
    }

    private func moveHorizontally(delta: Int, modifiers: NSEvent.ModifierFlags, sender: Any!) -> Bool {
        guard hasComposition else {
            return false
        }

        if modifiers.intersection([.command, .control, .option]).isEmpty == false {
            diagnostics.record(
                .horizontalMoveBlockedByModifier,
                result: .ignored,
                key: diagnosticKeyDescriptor(
                    keyCode: delta < 0 ? Self.leftArrowKeyCode : Self.rightArrowKeyCode,
                    modifiers: modifiers
                ),
                state: diagnosticState,
                detail: .movement(InputDiagnostics.Direction(delta: delta))
            )
            return true
        }

        if settings.leftRightPagingEnabled {
            pageCandidates(delta: delta)
        } else {
            _ = compositionState.moveCursor(delta: delta)
            diagnostics.record(
                .compositionCursorMoved,
                result: .handled,
                key: diagnosticKeyDescriptor(
                    keyCode: delta < 0 ? Self.leftArrowKeyCode : Self.rightArrowKeyCode,
                    modifiers: modifiers
                ),
                state: diagnosticState,
                detail: .movement(InputDiagnostics.Direction(delta: delta))
            )
        }
        updateCandidatePanel(to: sender)
        return true
    }

    private func pageCandidatesByTextShortcut(
        _ string: String,
        modifiers flags: Int,
        sender: Any!,
        route: InputDiagnostics.Route
    ) -> Bool {
        guard hasComposition, settings.leftRightPagingEnabled, hasNoCommandModifiers(flags) else {
            return false
        }

        let delta: Int
        switch string {
        case "]", "=":
            delta = 1
        case "[", "-":
            delta = -1
        default:
            return false
        }

        diagnostics.record(
            .candidatePageChanged,
            result: .observed,
            route: route,
            key: diagnosticKeyDescriptorForCurrentEvent(),
            state: diagnosticState,
            detail: .movement(InputDiagnostics.Direction(delta: delta))
        )
        pageCandidates(delta: delta)
        updateCandidatePanel(to: sender)
        return true
    }

    private func moveSelection(delta: Int) {
        guard visibleCandidates.isEmpty == false else {
            selectedCandidateIndex = nil
            diagnostics.record(.candidateSelectionChanged, result: .ignored, state: diagnosticState)
            return
        }

        if selectedCandidateIndex == nil {
            selectedCandidateIndex = delta > 0 ? 0 : visibleCandidates.count - 1
            defaultCommitIndex = nil
            candidatePanel.setSelectedIndex(selectedCandidateIndex)
            diagnostics.record(
                .candidateSelectionChanged,
                result: .handled,
                state: diagnosticState,
                detail: .selectionIndex(selectedCandidateIndex ?? -1)
            )
            return
        }

        let currentIndex = selectedCandidateIndex ?? 0
        selectedCandidateIndex = (currentIndex + delta + visibleCandidates.count) % visibleCandidates.count
        defaultCommitIndex = nil
        candidatePanel.setSelectedIndex(selectedCandidateIndex)
        diagnostics.record(
            .candidateSelectionChanged,
            result: .handled,
            state: diagnosticState,
            detail: .selectionIndex(selectedCandidateIndex ?? -1)
        )
    }

    private func pageCandidates(delta: Int) {
        guard currentCandidates.isEmpty == false else {
            restoreCompositionBarOnly()
            selectedCandidateIndex = nil
            return
        }

        let selectableCandidateCount = selectableCandidates(from: currentCandidates).count
        guard selectableCandidateCount > 0 else {
            candidatePageStart = 0
            selectedCandidateIndex = nil
            rebuildCandidateDisplayMap()
            return
        }

        let pageCount = max(1, Int(ceil(Double(selectableCandidateCount) / Double(settings.visibleCandidateLimit))))
        let currentPage = candidatePageStart / settings.visibleCandidateLimit
        let nextPage = (currentPage + delta + pageCount) % pageCount
        candidatePageStart = nextPage * settings.visibleCandidateLimit
        selectedCandidateIndex = nil
        rebuildCandidateDisplayMap()
        diagnostics.record(
            .candidatePageChanged,
            result: .handled,
            state: diagnosticState,
            detail: .movement(InputDiagnostics.Direction(delta: delta))
        )
    }

    private func isNonComposingKey(_ string: String, keyCode: Int) -> Bool {
        if Self.navigationKeyCodes.contains(keyCode) {
            return true
        }

        return string.unicodeScalars.contains { scalar in
            scalar.value >= 0xF700 && scalar.value <= 0xF8FF
        }
    }

    private func handledKeyCommand(for event: NSEvent) -> HandledKeyCommand? {
        if let string = event.characters,
           let command = handledKeyCommand(for: string, keyCode: Int(event.keyCode)) {
            return command
        }

        switch Int(event.keyCode) {
        case Self.returnKeyCode, Self.keypadEnterKeyCode:
            return .commitOriginal
        case Self.escapeKeyCode:
            return .cancel
        case Self.deleteKeyCode:
            return .deleteBackward
        case Self.forwardDeleteKeyCode:
            return .deleteForward
        case Self.leftArrowKeyCode:
            return .moveLeft
        case Self.rightArrowKeyCode:
            return .moveRight
        case Self.downArrowKeyCode:
            return .moveDown
        case Self.upArrowKeyCode:
            return .moveUp
        case Self.pageUpKeyCode:
            return .pageUp
        case Self.pageDownKeyCode:
            return .pageDown
        default:
            return nil
        }
    }

    private func handledKeyCommand(for string: String, keyCode: Int) -> HandledKeyCommand? {
        if Self.enterCharacters.contains(string) {
            return .commitOriginal
        }
        if string == Self.escapeCharacter {
            return .cancel
        }
        if string == Self.deleteCharacter {
            return .deleteBackward
        }
        if string == Self.forwardDeleteCharacter {
            return .deleteForward
        }

        return handledKeyCommand(forKeyCode: keyCode)
    }

    private func handledKeyCommand(forKeyCode keyCode: Int) -> HandledKeyCommand? {
        switch keyCode {
        case Self.returnKeyCode, Self.keypadEnterKeyCode:
            return .commitOriginal
        case Self.escapeKeyCode:
            return .cancel
        case Self.deleteKeyCode:
            return .deleteBackward
        case Self.forwardDeleteKeyCode:
            return .deleteForward
        case Self.leftArrowKeyCode:
            return .moveLeft
        case Self.rightArrowKeyCode:
            return .moveRight
        case Self.downArrowKeyCode:
            return .moveDown
        case Self.upArrowKeyCode:
            return .moveUp
        case Self.pageUpKeyCode:
            return .pageUp
        case Self.pageDownKeyCode:
            return .pageDown
        default:
            return nil
        }
    }

    private var isSecureInputActive: Bool {
        IsSecureEventInputEnabled()
    }

    private func resetForSecureInput(to sender: Any!) {
        guard hasComposition || currentCandidates.isEmpty == false else {
            return
        }

        clearMarkedText(to: sender)
        resetSession()
        diagnostics.record(.secureInputReset, result: .handled, state: secureInputDiagnosticState)
    }

    private func markCurrentKeyEvent(
        _ command: HandledKeyCommand,
        route: InputDiagnostics.Route,
        fallbackKeyCode: Int
    ) {
        guard let event = NSApp.currentEvent else {
            markHandledKeyEvent(command, keyCode: fallbackKeyCode, route: route)
            return
        }

        markHandledKeyEvent(command, event: event, route: route)
    }

    private func markHandledKeyEvent(_ command: HandledKeyCommand, event: NSEvent, route: InputDiagnostics.Route) {
        lastHandledKeyEvent = HandledKeyEvent(
            eventNumber: event.eventNumber,
            timestamp: event.timestamp,
            keyCode: event.keyCode,
            route: route,
            command: command
        )
    }

    private func markHandledKeyEvent(_ command: HandledKeyCommand, keyCode: Int, route: InputDiagnostics.Route) {
        lastHandledKeyEvent = HandledKeyEvent(
            eventNumber: -1,
            timestamp: ProcessInfo.processInfo.systemUptime,
            keyCode: UInt16(max(0, keyCode)),
            route: route,
            command: command
        )
    }

    private func consumeDuplicateCommand(_ command: HandledKeyCommand) -> Bool {
        consumeDuplicateHandledKeyEvent(command, event: NSApp.currentEvent, route: .didCommand)
    }

    private func consumeDuplicateHandledKeyEvent(
        _ command: HandledKeyCommand,
        event currentEvent: NSEvent?,
        route: InputDiagnostics.Route
    ) -> Bool {
        guard let currentEvent, let lastHandledKeyEvent else {
            return false
        }

        guard lastHandledKeyEvent.command == command else {
            clearStaleHandledKeyEvent(relativeTo: currentEvent)
            diagnostics.record(
                .duplicateCommandRejected,
                result: .ignored,
                route: route,
                key: diagnosticKeyDescriptor(keyCode: Int(currentEvent.keyCode), modifiers: currentEvent.modifierFlags),
                state: diagnosticState
            )
            return false
        }

        guard lastHandledKeyEvent.route != route else {
            clearStaleHandledKeyEvent(relativeTo: currentEvent)
            return false
        }

        let didConsume = isSamePhysicalKeyEvent(lastHandledKeyEvent, as: currentEvent)
        if didConsume {
            self.lastHandledKeyEvent = nil
            diagnostics.record(
                .duplicateCommandConsumed,
                result: .handled,
                route: route,
                key: diagnosticKeyDescriptor(
                    keyCode: Int(currentEvent.keyCode),
                    modifiers: currentEvent.modifierFlags
                ),
                state: diagnosticState
            )
        } else {
            clearStaleHandledKeyEvent(relativeTo: currentEvent)
            diagnostics.record(
                .duplicateCommandRejected,
                result: .ignored,
                route: route,
                key: diagnosticKeyDescriptor(keyCode: Int(currentEvent.keyCode), modifiers: currentEvent.modifierFlags),
                state: diagnosticState
            )
        }
        return didConsume
    }

    private func isSamePhysicalKeyEvent(_ handled: HandledKeyEvent, as currentEvent: NSEvent) -> Bool {
        handled.eventNumber == currentEvent.eventNumber
            || abs(handled.timestamp - currentEvent.timestamp) < 0.001
            || (handled.keyCode == currentEvent.keyCode
                && abs(handled.timestamp - currentEvent.timestamp) < 0.02)
    }

    private func clearStaleHandledKeyEvent(relativeTo currentEvent: NSEvent) {
        guard let lastHandledKeyEvent,
              abs(lastHandledKeyEvent.timestamp - currentEvent.timestamp) > 0.25 else {
            return
        }

        self.lastHandledKeyEvent = nil
    }

    private func deleteBackward(to sender: Any!) -> Bool {
        guard hasComposition else {
            return false
        }

        guard compositionState.deleteBackward() else {
            diagnostics.record(.compositionDeleteBackward, result: .ignored, state: diagnosticState)
            return true
        }

        resetCandidateNavigationAfterCompositionEdit()

        if hasComposition {
            refreshCandidates()
            if currentCandidates.isEmpty {
                restoreCompositionBarOnly()
            }
            updateCandidatePanel(to: sender)
            reassertCompositionAfterEvent(to: sender, expectedComposition: composition)
        } else {
            clearMarkedText(to: sender)
            resetSession()
        }

        diagnostics.record(.compositionDeleteBackward, result: .handled, state: diagnosticState)
        return true
    }

    private func deleteForward(to sender: Any!) -> Bool {
        guard hasComposition else {
            return false
        }

        guard compositionState.deleteForward() else {
            diagnostics.record(.compositionDeleteForward, result: .ignored, state: diagnosticState)
            return true
        }

        resetCandidateNavigationAfterCompositionEdit()

        if hasComposition {
            refreshCandidates()
            if currentCandidates.isEmpty {
                restoreCompositionBarOnly()
            }
            updateCandidatePanel(to: sender)
            reassertCompositionAfterEvent(to: sender, expectedComposition: composition)
        } else {
            clearMarkedText(to: sender)
            resetSession()
        }

        diagnostics.record(.compositionDeleteForward, result: .handled, state: diagnosticState)
        return true
    }

    private func resetCandidateNavigationAfterCompositionEdit() {
        candidatePageStart = 0
        selectedCandidateIndex = nil
    }

    private func commitCandidate(displayText: String, to sender: Any!) {
        _ = commitDisplayCandidate(displayText: displayText, to: sender)
    }

    private func commitVisibleCandidate(atDisplayIndex index: Int, to sender: Any!) -> Bool {
        guard visibleCandidates.indices.contains(index) else {
            return false
        }

        return commit(candidate: visibleCandidates[index], to: sender)
    }

    private func commitDisplayCandidate(displayText: String, to sender: Any!) -> Bool {
        guard let index = currentCandidateDisplayItems.firstIndex(where: { $0.displayText == displayText }) else {
            return commitOriginalText(to: sender)
        }

        return commitVisibleCandidate(atDisplayIndex: index, to: sender)
    }

    private func commitSpace(to sender: Any!) -> Bool {
        guard hasComposition else {
            return false
        }

        if let selectedCandidateIndex {
            return commitVisibleCandidate(atDisplayIndex: selectedCandidateIndex, to: sender)
        }

        if let candidate = defaultSpaceCandidate() {
            return commit(candidate: candidate, to: sender)
        }

        return commitOriginalText(to: sender, suffix: " ")
    }

    private func defaultSpaceCandidate() -> InputCandidate? {
        guard let index = defaultSpaceCandidateIndex() else {
            return nil
        }

        return visibleCandidates[index]
    }

    private func defaultSpaceCandidateIndex() -> Int? {
        visibleCandidates.firstIndex { candidate in
            if case .rime = candidate {
                return true
            }
            return false
        }
    }

    private func candidateSelectionIndex(for keyCode: Int) -> Int? {
        guard hasComposition, currentCandidateDisplayItems.isEmpty == false else {
            return nil
        }

        guard let index = Self.numberSelectionKeyCodes.firstIndex(of: keyCode),
              visibleCandidates.indices.contains(index) else {
            return nil
        }

        return index
    }

    private func commit(candidate: InputCandidate, to sender: Any!) -> Bool {
        switch candidate {
        case .original:
            return commitOriginalText(to: sender)
        case let .rime(_, _, index, input):
            return commitRimeCandidate(input: input, index: index, to: sender)
        case let .english(text):
            return commitLiteralText(text, to: sender)
        case let .template(template):
            return commitTemplateCandidate(template, to: sender)
        }
    }

    private func commitRimeCandidate(input: String, index: Int, to sender: Any!) -> Bool {
        guard let client = sender as? IMKTextInput else {
            diagnostics.record(
                .candidateCommitFailed,
                result: .failed,
                state: diagnosticState,
                detail: .candidateKind(.rime)
            )
            return false
        }

        let queryInput = input.isEmpty ? composition : input
        let stateBeforeCommit = diagnosticStateIfEnabled()
        let committedText: String
        do {
            committedText = try bridge.selectRimeCandidate(input: queryInput, index: index)
        } catch {
            NSLog("AgentIME Rime candidate selection failed: \(error)")
            NSSound.beep()
            diagnostics.record(
                .candidateCommitFailed,
                result: .failed,
                state: stateBeforeCommit ?? diagnosticState,
                detail: .candidateKind(.rime)
            )
            return commitOriginalText(to: sender)
        }

        client.insertText(committedText, replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
        resetSession()
        diagnostics.record(
            .candidateCommitted,
            result: .committed,
            state: stateBeforeCommit ?? diagnosticState,
            detail: .candidateKind(.rime)
        )
        return true
    }

    private func commitLiteralText(_ text: String, to sender: Any!) -> Bool {
        guard let client = sender as? IMKTextInput else {
            resetSession()
            diagnostics.record(
                .candidateCommitFailed,
                result: .failed,
                state: diagnosticState,
                detail: .candidateKind(.english)
            )
            return false
        }

        let stateBeforeCommit = diagnosticStateIfEnabled()
        client.insertText(text, replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
        resetSession()
        diagnostics.record(
            .candidateCommitted,
            result: .committed,
            state: stateBeforeCommit ?? diagnosticState,
            detail: .candidateKind(.english)
        )
        return true
    }

    private func commitTemplateCandidate(_ candidate: TemplateCandidate, to sender: Any!) -> Bool {
        guard let client = sender as? IMKTextInput else {
            diagnostics.record(
                .candidateCommitFailed,
                result: .failed,
                state: diagnosticState,
                detail: .candidateKind(.template)
            )
            return false
        }

        let stateBeforeCommit = diagnosticStateIfEnabled()
        let expanded: String
        do {
            expanded = try bridge.expand(templateId: candidate.templateId)
        } catch {
            NSLog("AgentIME template expansion failed: \(error)")
            NSSound.beep()
            diagnostics.record(
                .candidateCommitFailed,
                result: .failed,
                state: stateBeforeCommit ?? diagnosticState,
                detail: .candidateKind(.template)
            )
            _ = commitOriginalText(to: sender)
            return true
        }
        client.insertText(expanded, replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
        recordUsage(for: candidate)
        resetSession()
        diagnostics.record(
            .candidateCommitted,
            result: .committed,
            state: stateBeforeCommit ?? diagnosticState,
            detail: .candidateKind(.template)
        )
        return true
    }

    private func recordUsage(for candidate: TemplateCandidate) {
        guard settings.usageHistoryEnabled else {
            return
        }

        do {
            try bridge.recordUsage(templateId: candidate.templateId)
        } catch {
            NSLog("AgentIME usage cache update failed: \(error)")
            diagnostics.record(.usageRecordFailed, result: .failed, state: diagnosticState)
        }
    }

    private func commitOriginalText(to sender: Any!, suffix: String = "") -> Bool {
        guard hasComposition else {
            resetSession()
            return false
        }

        let stateBeforeCommit = diagnosticStateIfEnabled()
        guard let client = sender as? IMKTextInput else {
            resetSession()
            diagnostics.record(.candidateCommitFailed, result: .failed, state: stateBeforeCommit ?? diagnosticState)
            return false
        }

        client.insertText(composition + suffix, replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
        resetSession()
        diagnostics.record(
            .originalCommitted,
            result: .committed,
            state: stateBeforeCommit ?? diagnosticState,
            detail: .suffixApplied(suffix.isEmpty == false)
        )
        return true
    }

    private func discardComposition(to sender: Any!) -> Bool {
        guard hasComposition else {
            return false
        }

        clearMarkedText(to: sender)
        resetSession()
        diagnostics.record(.compositionCanceled, result: .handled, state: diagnosticState)
        return true
    }

    private func discardCompositionForLifecycle(to sender: Any!) {
        clearMarkedText(to: sender)
        resetSession()
    }

    private func updateMarkedText(to sender: Any!) {
        guard Self.usesInlineMarkedText else {
            return
        }

        guard let client = sender as? IMKTextInput else {
            return
        }

        client.setMarkedText(
            composition,
            selectionRange: selectionRange(),
            replacementRange: replacementRange(for: client)
        )
    }

    private func clearMarkedText(to sender: Any!) {
        guard Self.usesInlineMarkedText else {
            return
        }

        guard let client = sender as? IMKTextInput else {
            return
        }

        client.setMarkedText(
            "",
            selectionRange: NSRange(location: 0, length: 0),
            replacementRange: replacementRange(for: client)
        )

        if let textInputClient = sender as? NSTextInputClient {
            textInputClient.unmarkText()
        }
    }

    private func replacementRange(for client: IMKTextInput) -> NSRange {
        let markedRange = client.markedRange()
        if markedRange.location != NSNotFound {
            return markedRange
        }

        return replacementRange()
    }

    private func updateCompositionState(to sender: Any!) {
        refreshCandidates()
        if currentCandidates.isEmpty {
            restoreCompositionBarOnly()
        }
        updateMarkedText(to: sender)
        updateCandidatePanel(to: sender)
    }

    private func reassertCompositionAfterEvent(to sender: Any!, expectedComposition: String) {
        DispatchQueue.main.async { [weak self] in
            guard let self,
                  self.composition == expectedComposition,
                  self.hasComposition,
                  self.isSecureInputActive == false else {
                return
            }

            self.updateMarkedText(to: sender)
            self.updateCandidatePanel(to: sender)
        }
    }

    private func refreshCandidates() {
        currentCandidates = hasComposition ? queryCandidates() : []
        rebuildCandidateDisplayMap()
        if let selectedCandidateIndex,
           visibleCandidates.indices.contains(selectedCandidateIndex) == false {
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
        visibleCandidates = pagedCandidates(from: currentCandidates)
        defaultCommitIndex = defaultSpaceCandidateIndex()
        guard visibleCandidates.isEmpty == false else {
            currentCandidateDisplayItems = []
            return
        }

        currentCandidateDisplayItems = visibleCandidates
            .enumerated()
            .map { index, candidate in
                displayItem(for: candidate, at: index)
            }
    }

    private func pagedCandidates(from candidates: [InputCandidate]) -> [InputCandidate] {
        let selectableCandidates = selectableCandidates(from: candidates)

        guard selectableCandidates.isEmpty == false else {
            candidatePageStart = 0
            return []
        }

        if candidatePageStart >= selectableCandidates.count {
            candidatePageStart = 0
        }

        let end = min(candidatePageStart + settings.visibleCandidateLimit, selectableCandidates.count)
        return Array(selectableCandidates[candidatePageStart..<end])
    }

    private func selectableCandidates(from candidates: [InputCandidate]) -> [InputCandidate] {
        candidates.filter { candidate in
            if case .original = candidate {
                return false
            }
            if case .template = candidate, settings.promptCandidatesEnabled == false {
                return false
            }
            return true
        }
    }

    private func displayItem(for candidate: InputCandidate, at index: Int) -> CandidateDisplayItem {
        switch candidate {
        case .original:
            return CandidateDisplayItem(
                number: index + 1,
                primary: composition,
                secondary: "原文",
                badge: nil
            )
        case let .rime(text, comment, _, _):
            return CandidateDisplayItem(
                number: index + 1,
                primary: text,
                secondary: comment.isEmpty ? nil : comment,
                badge: defaultCommitIndex == index ? "space" : nil
            )
        case let .english(text):
            return CandidateDisplayItem(
                number: index + 1,
                primary: text,
                secondary: "英文",
                badge: nil
            )
        case let .template(candidate):
            return CandidateDisplayItem(
                number: index + 1,
                primary: candidate.title,
                secondary: "prompt: \(candidate.trigger)",
                badge: nil
            )
        }
    }

    private func updateCandidatePanel(to sender: Any!) {
        guard hasComposition else {
            hideCandidatePanel()
            return
        }

        if currentCandidates.isEmpty {
            restoreCompositionBarOnly()
        }

        updateCandidatePanelLevel(for: sender)
        candidatePanel.show(
            composition: composition,
            compositionCursorOffset: compositionState.cursorOffset,
            items: currentCandidateDisplayItems,
            selectedIndex: selectedCandidateIndex,
            defaultCommitIndex: defaultCommitIndex,
            near: candidateAnchorRect(for: sender),
            onSelectionChanged: { [weak self] index in
                self?.selectedCandidateIndex = index
            },
            onCommit: { [weak self] index in
                guard let self else {
                    return
                }

                _ = self.commitVisibleCandidate(atDisplayIndex: index, to: self.client())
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

    private func restoreCompositionBarOnly() {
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
        compositionState.reset()
        currentCandidates = []
        visibleCandidates = []
        currentCandidateDisplayItems = []
        selectedCandidateIndex = nil
        defaultCommitIndex = nil
        candidatePageStart = 0
        hideCandidatePanel()
    }
}
