import Cocoa
import Foundation

final class InputDiagnostics {
    enum Event: String {
        case serverActivated = "server_activated"
        case serverDeactivated = "server_deactivated"
        case controllerClosed = "controller_closed"
        case settingsApplied = "settings_applied"
        case secureInputReset = "secure_input_reset"
        case routeEntered = "route_entered"
        case routeReturned = "route_returned"
        case duplicateCommandConsumed = "duplicate_command_consumed"
        case duplicateCommandRejected = "duplicate_command_rejected"
        case compositionInserted = "composition_inserted"
        case compositionDeleteBackward = "composition_delete_backward"
        case compositionDeleteForward = "composition_delete_forward"
        case compositionCursorMoved = "composition_cursor_moved"
        case compositionCanceled = "composition_canceled"
        case compositionFallbackShown = "composition_fallback_shown"
        case originalCommitted = "original_committed"
        case candidateCommitted = "candidate_committed"
        case candidateCommitFailed = "candidate_commit_failed"
        case candidateQueryUpdated = "candidate_query_updated"
        case candidateQueryFailed = "candidate_query_failed"
        case candidatePageChanged = "candidate_page_changed"
        case candidateSelectionChanged = "candidate_selection_changed"
        case numberSelectionRequested = "number_selection_requested"
        case horizontalMoveBlockedByModifier = "horizontal_move_blocked_by_modifier"
        case usageRecordFailed = "usage_record_failed"
        case diagnosticsCopied = "diagnostics_copied"
        case diagnosticsCleared = "diagnostics_cleared"
    }

    enum Result: String {
        case observed
        case handled
        case ignored
        case committed
        case failed
    }

    enum CandidateKind: String {
        case original
        case rime
        case english
        case template
    }

    enum Route: String {
        case lifecycle
        case menu
        case inputText = "input_text"
        case handle
        case didCommand = "did_command"
        case stateTransition = "state_transition"
        case asyncRefresh = "async_refresh"
    }

    enum KeyCategory: String {
        case enter
        case escape
        case deleteBackward = "delete_backward"
        case deleteForward = "delete_forward"
        case arrowLeft = "arrow_left"
        case arrowRight = "arrow_right"
        case arrowUp = "arrow_up"
        case arrowDown = "arrow_down"
        case pageUp = "page_up"
        case pageDown = "page_down"
        case space
        case numberSelection = "number_selection"
        case printableRedacted = "printable_redacted"
        case system
    }

    enum Modifier: String {
        case command
        case control
        case option
        case shift
        case capsLock = "caps_lock"
    }

    enum Direction: String {
        case backward
        case forward

        init(delta: Int) {
            self = delta < 0 ? .backward : .forward
        }
    }

    enum Detail {
        case none
        case candidateKind(CandidateKind)
        case movement(Direction)
        case selectionIndex(Int)
        case suffixApplied(Bool)
        case settings(SettingsSnapshot)
        case trace(String)

        var description: String {
            switch self {
            case .none:
                return "none"
            case let .candidateKind(kind):
                return "candidate_kind=\(kind.rawValue)"
            case let .movement(direction):
                return "direction=\(direction.rawValue)"
            case let .selectionIndex(index):
                return "selection_index=\(index)"
            case let .suffixApplied(isApplied):
                return "suffix_applied=\(isApplied)"
            case let .settings(settings):
                return settings.description
            case let .trace(trace):
                return trace
            }
        }
    }

    struct SettingsSnapshot {
        let visibleCandidateLimit: Int
        let candidateLayoutDensity: CandidateLayoutDensity
        let leftRightPagingEnabled: Bool
        let promptCandidatesEnabled: Bool
        let usageHistoryEnabled: Bool
        let diagnosticsEnabled: Bool

        init(settings: InputSettings) {
            visibleCandidateLimit = settings.visibleCandidateLimit
            candidateLayoutDensity = settings.candidateLayoutDensity
            leftRightPagingEnabled = settings.leftRightPagingEnabled
            promptCandidatesEnabled = settings.promptCandidatesEnabled
            usageHistoryEnabled = settings.usageHistoryEnabled
            diagnosticsEnabled = settings.diagnosticsEnabled
        }

        var description: String {
            [
                "visible_limit=\(visibleCandidateLimit)",
                "density=\(candidateLayoutDensity.rawValue)",
                "left_right_paging=\(leftRightPagingEnabled)",
                "prompt_candidates=\(promptCandidatesEnabled)",
                "usage_history=\(usageHistoryEnabled)",
                "diagnostics_enabled=\(diagnosticsEnabled)",
            ].joined(separator: " ")
        }
    }

    struct State {
        let hasComposition: Bool
        let compositionLength: Int
        let cursorOffset: Int
        let secureInputActive: Bool
        let hostBundleIdentifier: String?
        let candidateCount: Int
        let visibleCandidateCount: Int
        let selectedCandidateIndex: Int?
        let defaultCommitIndex: Int?
        let candidatePageStart: Int

        var description: String {
            if secureInputActive {
                return "secure_input=true state=redacted"
            }

            return [
                "has_composition=\(hasComposition)",
                "composition_length=\(compositionLength)",
                "cursor_offset=\(cursorOffset)",
                "secure_input=\(secureInputActive)",
                "host_bundle=\(hostBundleIdentifier ?? "unknown")",
                "candidate_count=\(candidateCount)",
                "visible_candidate_count=\(visibleCandidateCount)",
                "selected_index=\(Self.optionalDescription(selectedCandidateIndex))",
                "default_commit_index=\(Self.optionalDescription(defaultCommitIndex))",
                "candidate_page_start=\(candidatePageStart)",
            ].joined(separator: " ")
        }

        private static func optionalDescription(_ value: Int?) -> String {
            value.map(String.init) ?? "none"
        }
    }

    struct KeyDescriptor {
        let category: KeyCategory
        let retainedKeyCode: Int?
        let modifiers: [Modifier]

        var description: String {
            let code = retainedKeyCode.map(String.init) ?? "redacted"
            let modifierText = modifiers.isEmpty
                ? "none"
                : modifiers.map(\.rawValue).joined(separator: "+")
            return "key_category=\(category.rawValue) key_code=\(code) modifiers=\(modifierText)"
        }
    }

    private struct Breadcrumb {
        let sequence: Int
        let elapsedSeconds: TimeInterval
        let event: Event
        let result: Result
        let route: Route
        let key: KeyDescriptor?
        let state: State
        let detail: Detail

        var description: String {
            let elapsed = String(format: "%.3f", elapsedSeconds)
            let keyText = key?.description ?? "key=none"
            return [
                "#\(sequence)",
                "+\(elapsed)s",
                "event=\(event.rawValue)",
                "result=\(result.rawValue)",
                "route=\(route.rawValue)",
                keyText,
                "state{\(state.description)}",
                "detail{\(detail.description)}",
            ].joined(separator: " ")
        }
    }

    private static let defaultCapacity = 200
    private static let numberSelectionKeyCodes: Set<Int> = [18, 19, 20, 21, 23, 22, 26, 28, 25]

    private final class Store {
        let lock = NSLock()
        var startedAt = ProcessInfo.processInfo.systemUptime
        var breadcrumbs: [Breadcrumb] = []
        var nextSequence = 1
        var isEnabled = false
    }

    private static let store = Store()

    private let capacity: Int
    var isEnabled: Bool {
        get {
            Self.store.lock.lock()
            let enabled = Self.store.isEnabled
            Self.store.lock.unlock()
            return enabled
        }
        set {
            Self.store.lock.lock()
            Self.store.isEnabled = newValue
            Self.store.lock.unlock()
        }
    }

    init(capacity: Int = InputDiagnostics.defaultCapacity, isEnabled: Bool = false) {
        self.capacity = max(1, capacity)
        Self.store.lock.lock()
        Self.store.isEnabled = isEnabled
        Self.store.lock.unlock()
    }

    func record(
        _ event: Event,
        result: Result = .observed,
        route: Route = .stateTransition,
        key: @autoclosure () -> KeyDescriptor? = nil,
        state: @autoclosure () -> State,
        detail: Detail = .none
    ) {
        Self.store.lock.lock()
        guard Self.store.isEnabled else {
            Self.store.lock.unlock()
            return
        }

        let sequence = Self.store.nextSequence
        Self.store.nextSequence += 1
        let breadcrumb = Breadcrumb(
            sequence: sequence,
            elapsedSeconds: ProcessInfo.processInfo.systemUptime - Self.store.startedAt,
            event: event,
            result: result,
            route: route,
            key: key(),
            state: state(),
            detail: detail
        )

        Self.store.breadcrumbs.append(breadcrumb)
        if Self.store.breadcrumbs.count > capacity {
            Self.store.breadcrumbs.removeFirst(Self.store.breadcrumbs.count - capacity)
        }
        Self.store.lock.unlock()
    }

    func clear() {
        Self.store.lock.lock()
        Self.store.breadcrumbs.removeAll(keepingCapacity: true)
        Self.store.nextSequence = 1
        Self.store.startedAt = ProcessInfo.processInfo.systemUptime
        Self.store.lock.unlock()
    }

    func report() -> String {
        let (enabled, snapshot) = snapshotBreadcrumbs()
        var lines = [
            "AgentIME diagnostics",
            "privacy=typed_text_candidate_text_committed_text_and_file_paths_are_not_recorded",
            "buffer_scope=process_shared",
            "enabled=\(enabled)",
            "capacity=\(capacity)",
            "count=\(snapshot.count)",
        ]
        lines.append(contentsOf: snapshot.map(\.description))
        return lines.joined(separator: "\n")
    }

    @discardableResult
    func copyReportToPasteboard() -> Bool {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        return pasteboard.setString(report(), forType: .string)
    }

    static func keyDescriptor(keyCode: Int, modifiers: NSEvent.ModifierFlags) -> KeyDescriptor {
        let category = keyCategory(for: keyCode)
        return KeyDescriptor(
            category: category,
            retainedKeyCode: retainedKeyCode(keyCode, category: category),
            modifiers: modifierDescriptions(for: modifiers)
        )
    }

    private func snapshotBreadcrumbs() -> (Bool, [Breadcrumb]) {
        Self.store.lock.lock()
        let enabled = Self.store.isEnabled
        let snapshot = Self.store.breadcrumbs
        Self.store.lock.unlock()
        return (enabled, snapshot)
    }

    private static func keyCategory(for keyCode: Int) -> KeyCategory {
        switch keyCode {
        case 36, 76:
            return .enter
        case 53:
            return .escape
        case 51:
            return .deleteBackward
        case 117:
            return .deleteForward
        case 123:
            return .arrowLeft
        case 124:
            return .arrowRight
        case 125:
            return .arrowDown
        case 126:
            return .arrowUp
        case 116:
            return .pageUp
        case 121:
            return .pageDown
        case 49:
            return .space
        default:
            if numberSelectionKeyCodes.contains(keyCode) {
                return .numberSelection
            }
            return keyCode >= 0 && keyCode <= 50 ? .printableRedacted : .system
        }
    }

    private static func retainedKeyCode(_ keyCode: Int, category: KeyCategory) -> Int? {
        switch category {
        case .enter,
            .escape,
            .deleteBackward,
            .deleteForward,
            .arrowLeft,
            .arrowRight,
            .arrowUp,
            .arrowDown,
            .pageUp,
            .pageDown,
            .space:
            return keyCode
        case .printableRedacted, .numberSelection, .system:
            return nil
        }
    }

    private static func modifierDescriptions(for modifiers: NSEvent.ModifierFlags) -> [Modifier] {
        var descriptions: [Modifier] = []
        if modifiers.contains(.command) {
            descriptions.append(.command)
        }
        if modifiers.contains(.control) {
            descriptions.append(.control)
        }
        if modifiers.contains(.option) {
            descriptions.append(.option)
        }
        if modifiers.contains(.shift) {
            descriptions.append(.shift)
        }
        if modifiers.contains(.capsLock) {
            descriptions.append(.capsLock)
        }
        return descriptions
    }
}
