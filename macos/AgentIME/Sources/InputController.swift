import Cocoa
import Carbon.HIToolbox
import InputMethodKit

@objc(InputController)
final class InputController: IMKInputController {
    private struct HandledKeyEvent {
        let eventNumber: Int
        let timestamp: TimeInterval
        let keyCode: UInt16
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
        handleInputText(string, key: keyCode, modifiers: flags, client: sender, route: .inputText)
    }

    private func handleInputText(
        _ string: String!,
        key keyCode: Int,
        modifiers flags: Int,
        client sender: Any!,
        route: InputDiagnostics.Route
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

        guard let string, !string.isEmpty else {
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
            return commitVisibleCandidate(atDisplayIndex: selectionIndex, to: sender)
        }

        if Self.enterCharacters.contains(string) {
            guard hasComposition else {
                return false
            }
            diagnostics.record(
                .originalCommitted,
                result: .observed,
                route: route,
                key: diagnosticKeyDescriptor(keyCode: keyCode, modifiers: flags),
                state: diagnosticState
            )
            markCurrentKeyEvent(.commitOriginal)
            return commitOriginalText(to: sender)
        }

        if string == " " {
            guard hasComposition else {
                return false
            }
            diagnostics.record(
                .candidateCommitted,
                result: .observed,
                route: route,
                key: diagnosticKeyDescriptor(keyCode: keyCode, modifiers: flags),
                state: diagnosticState
            )
            return commitSpace(to: sender)
        }

        if string == Self.escapeCharacter {
            guard hasComposition else {
                return false
            }
            diagnostics.record(
                .compositionCanceled,
                result: .observed,
                route: route,
                key: diagnosticKeyDescriptor(keyCode: keyCode, modifiers: flags),
                state: diagnosticState
            )
            markCurrentKeyEvent(.cancel)
            return discardComposition(to: sender)
        }

        if string == Self.deleteCharacter {
            guard hasComposition else {
                return false
            }
            diagnostics.record(
                .compositionDeleteBackward,
                result: .observed,
                route: route,
                key: diagnosticKeyDescriptor(keyCode: keyCode, modifiers: flags),
                state: diagnosticState
            )
            markCurrentKeyEvent(.deleteBackward)
            return deleteBackward(to: sender)
        }

        if string == Self.forwardDeleteCharacter {
            guard hasComposition else {
                return false
            }
            diagnostics.record(
                .compositionDeleteForward,
                result: .observed,
                route: route,
                key: diagnosticKeyDescriptor(keyCode: keyCode, modifiers: flags),
                state: diagnosticState
            )
            markCurrentKeyEvent(.deleteForward)
            return deleteForward(to: sender)
        }

        if handleNavigationIfNeeded(keyCode: keyCode, modifiers: flags, sender: sender, route: route) {
            return true
        }

        if pageCandidatesByTextShortcut(string, modifiers: flags, sender: sender, route: route) {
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
                markHandledKeyEvent(.deleteBackward, event: event)
                return deleteBackward(to: sender)
            case Self.forwardDeleteKeyCode:
                diagnostics.record(
                    .compositionDeleteForward,
                    result: .observed,
                    route: .handle,
                    key: diagnosticKeyDescriptor(keyCode: Int(event.keyCode), modifiers: event.modifierFlags),
                    state: diagnosticState
                )
                markHandledKeyEvent(.deleteForward, event: event)
                return deleteForward(to: sender)
            case Self.rightArrowKeyCode:
                diagnostics.record(
                    .compositionCursorMoved,
                    result: .observed,
                    route: .handle,
                    key: diagnosticKeyDescriptor(keyCode: Int(event.keyCode), modifiers: event.modifierFlags),
                    state: diagnosticState,
                    detail: .movement(.forward)
                )
                markHandledKeyEvent(.moveRight, event: event)
                return moveHorizontally(delta: 1, modifiers: event.modifierFlags, sender: sender)
            case Self.leftArrowKeyCode:
                diagnostics.record(
                    .compositionCursorMoved,
                    result: .observed,
                    route: .handle,
                    key: diagnosticKeyDescriptor(keyCode: Int(event.keyCode), modifiers: event.modifierFlags),
                    state: diagnosticState,
                    detail: .movement(.backward)
                )
                markHandledKeyEvent(.moveLeft, event: event)
                return moveHorizontally(delta: -1, modifiers: event.modifierFlags, sender: sender)
            case Self.downArrowKeyCode:
                guard visibleCandidates.isEmpty == false else {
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
                markHandledKeyEvent(.moveDown, event: event)
                moveSelection(delta: 1)
                return true
            case Self.upArrowKeyCode:
                guard visibleCandidates.isEmpty == false else {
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
                markHandledKeyEvent(.moveUp, event: event)
                moveSelection(delta: -1)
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
                markHandledKeyEvent(.pageDown, event: event)
                pageCandidates(delta: 1)
                updateCandidatePanel(to: sender)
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
                markHandledKeyEvent(.pageUp, event: event)
                pageCandidates(delta: -1)
                updateCandidatePanel(to: sender)
                return true
            default:
                break
            }
        }

        guard let string = event.characters, string.isEmpty == false else {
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
            markHandledKeyEvent(.commitOriginal, event: event)
            return commitOriginalText(to: sender)
        }

        if hasComposition, string == Self.escapeCharacter {
            diagnostics.record(
                .compositionCanceled,
                result: .observed,
                route: .handle,
                key: diagnosticKeyDescriptor(keyCode: Int(event.keyCode), modifiers: event.modifierFlags),
                state: diagnosticState
            )
            markHandledKeyEvent(.cancel, event: event)
            return discardComposition(to: sender)
        }

        return handleInputText(
            string,
            key: Int(event.keyCode),
            modifiers: Int(event.modifierFlags.rawValue),
            client: sender,
            route: .handle
        )
    }

    override func inputText(_ string: String!, client sender: Any!) -> Bool {
        inputText(string, key: 0, modifiers: 0, client: sender)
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

        switch aSelector {
        case #selector(NSResponder.insertNewline(_:)),
            #selector(NSResponder.insertLineBreak(_:)):
            if consumeDuplicateCommand(.commitOriginal) {
                return true
            }
            diagnostics.record(
                .originalCommitted,
                result: .observed,
                route: .didCommand,
                key: diagnosticKeyDescriptorForCurrentEvent(),
                state: diagnosticState
            )
            return commitOriginalText(to: sender)
        case #selector(NSResponder.deleteBackward(_:)):
            if consumeDuplicateCommand(.deleteBackward) {
                return true
            }
            diagnostics.record(
                .compositionDeleteBackward,
                result: .observed,
                route: .didCommand,
                key: diagnosticKeyDescriptorForCurrentEvent(),
                state: diagnosticState
            )
            return deleteBackward(to: sender)
        case #selector(NSResponder.deleteForward(_:)):
            if consumeDuplicateCommand(.deleteForward) {
                return true
            }
            diagnostics.record(
                .compositionDeleteForward,
                result: .observed,
                route: .didCommand,
                key: diagnosticKeyDescriptorForCurrentEvent(),
                state: diagnosticState
            )
            return deleteForward(to: sender)
        case #selector(NSResponder.cancelOperation(_:)),
            Self.cancelSelector:
            if consumeDuplicateCommand(.cancel) {
                return true
            }
            diagnostics.record(
                .compositionCanceled,
                result: .observed,
                route: .didCommand,
                key: diagnosticKeyDescriptorForCurrentEvent(),
                state: diagnosticState
            )
            return discardComposition(to: sender)
        case #selector(NSResponder.moveDown(_:)):
            if consumeDuplicateCommand(.moveDown) {
                return true
            }
            return moveSelectionByCommand(delta: 1)
        case #selector(NSResponder.moveUp(_:)):
            if consumeDuplicateCommand(.moveUp) {
                return true
            }
            return moveSelectionByCommand(delta: -1)
        case #selector(NSResponder.moveRight(_:)):
            if consumeDuplicateCommand(.moveRight) {
                return true
            }
            diagnostics.record(
                .compositionCursorMoved,
                result: .observed,
                route: .didCommand,
                key: diagnosticKeyDescriptorForCurrentEvent(),
                state: diagnosticState,
                detail: .movement(.forward)
            )
            return moveHorizontally(delta: 1, modifiers: modifierFlagsForCurrentEvent(), sender: sender)
        case #selector(NSResponder.moveLeft(_:)):
            if consumeDuplicateCommand(.moveLeft) {
                return true
            }
            diagnostics.record(
                .compositionCursorMoved,
                result: .observed,
                route: .didCommand,
                key: diagnosticKeyDescriptorForCurrentEvent(),
                state: diagnosticState,
                detail: .movement(.backward)
            )
            return moveHorizontally(delta: -1, modifiers: modifierFlagsForCurrentEvent(), sender: sender)
        case #selector(NSResponder.pageDown(_:)):
            if consumeDuplicateCommand(.pageDown) {
                return true
            }
            return pageCandidatesByCommand(delta: 1, sender: sender)
        case #selector(NSResponder.pageUp(_:)):
            if consumeDuplicateCommand(.pageUp) {
                return true
            }
            return pageCandidatesByCommand(delta: -1, sender: sender)
        case #selector(NSResponder.deleteToBeginningOfLine(_:)),
            #selector(NSResponder.deleteToBeginningOfParagraph(_:)),
            #selector(NSResponder.deleteToEndOfLine(_:)),
            #selector(NSResponder.deleteToEndOfParagraph(_:)),
            #selector(NSResponder.deleteWordBackward(_:)),
            #selector(NSResponder.deleteWordForward(_:)):
            return hasComposition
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
        resetSession()
        diagnostics.record(.serverActivated, route: .lifecycle, state: diagnosticState)
    }

    override func deactivateServer(_ sender: Any!) {
        if hasComposition {
            _ = commitOriginalText(to: sender)
        } else {
            resetSession()
        }
        diagnostics.record(.serverDeactivated, route: .lifecycle, state: diagnosticState)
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
        if hasComposition {
            _ = commitOriginalText(to: client())
        } else {
            resetSession()
        }
        diagnostics.record(.controllerClosed, route: .lifecycle, state: diagnosticState)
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
            markCurrentKeyEvent(.moveDown)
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
            markCurrentKeyEvent(.moveUp)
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
            markCurrentKeyEvent(.moveRight)
            return moveHorizontally(delta: 1, modifiers: NSEvent.ModifierFlags(rawValue: UInt(flags)), sender: sender)
        case Self.leftArrowKeyCode:
            diagnostics.record(
                .compositionCursorMoved,
                result: .observed,
                route: route,
                key: key,
                state: diagnosticState
            )
            markCurrentKeyEvent(.moveLeft)
            return moveHorizontally(delta: -1, modifiers: NSEvent.ModifierFlags(rawValue: UInt(flags)), sender: sender)
        case Self.pageDownKeyCode:
            diagnostics.record(
                .candidatePageChanged,
                result: .observed,
                route: route,
                key: key,
                state: diagnosticState
            )
            markCurrentKeyEvent(.pageDown)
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
            markCurrentKeyEvent(.pageUp)
            pageCandidates(delta: -1)
            updateCandidatePanel(to: sender)
            return true
        default:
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

    private func modifierFlagsForCurrentEvent() -> NSEvent.ModifierFlags {
        NSApp.currentEvent?.modifierFlags ?? []
    }

    private func moveSelectionByCommand(delta: Int) -> Bool {
        guard hasComposition, visibleCandidates.isEmpty == false else {
            return false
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

    private func markCurrentKeyEvent(_ command: HandledKeyCommand) {
        guard let event = NSApp.currentEvent else {
            return
        }

        markHandledKeyEvent(command, event: event)
    }

    private func markHandledKeyEvent(_ command: HandledKeyCommand, event: NSEvent) {
        lastHandledKeyEvent = HandledKeyEvent(
            eventNumber: event.eventNumber,
            timestamp: event.timestamp,
            keyCode: event.keyCode,
            command: command
        )
    }

    private func consumeDuplicateCommand(_ command: HandledKeyCommand) -> Bool {
        guard let currentEvent = NSApp.currentEvent,
              let lastHandledKeyEvent else {
            return false
        }

        self.lastHandledKeyEvent = nil
        guard lastHandledKeyEvent.command == command else {
            diagnostics.record(
                .duplicateCommandRejected,
                result: .ignored,
                route: .didCommand,
                key: diagnosticKeyDescriptorForCurrentEvent(),
                state: diagnosticState
            )
            return false
        }

        let didConsume = lastHandledKeyEvent.eventNumber == currentEvent.eventNumber
            || abs(lastHandledKeyEvent.timestamp - currentEvent.timestamp) < 0.001
            || (lastHandledKeyEvent.keyCode == currentEvent.keyCode
                && abs(lastHandledKeyEvent.timestamp - currentEvent.timestamp) < 0.02)
        if didConsume {
            diagnostics.record(
                .duplicateCommandConsumed,
                result: .handled,
                route: .didCommand,
                key: diagnosticKeyDescriptor(
                    keyCode: Int(currentEvent.keyCode),
                    modifiers: currentEvent.modifierFlags
                ),
                state: diagnosticState
            )
        } else {
            diagnostics.record(
                .duplicateCommandRejected,
                result: .ignored,
                route: .didCommand,
                key: diagnosticKeyDescriptorForCurrentEvent(),
                state: diagnosticState
            )
        }
        return didConsume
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
