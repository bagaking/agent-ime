import Foundation

enum CandidateLayoutDensity: String, Codable {
    case compact
    case comfortable
}

struct InputSettings: Codable {
    private static let maximumNumberedCandidateLimit = 9

    let visibleCandidateLimit: Int
    let candidateLayoutDensity: CandidateLayoutDensity
    let leftRightPagingEnabled: Bool
    let promptCandidatesEnabled: Bool
    let usageHistoryEnabled: Bool
    let diagnosticsEnabled: Bool

    init(
        visibleCandidateLimit: Int = 9,
        candidateLayoutDensity: CandidateLayoutDensity = .compact,
        leftRightPagingEnabled: Bool = false,
        promptCandidatesEnabled: Bool = true,
        usageHistoryEnabled: Bool = true,
        diagnosticsEnabled: Bool = false
    ) {
        self.visibleCandidateLimit = min(
            max(visibleCandidateLimit, 1),
            Self.maximumNumberedCandidateLimit
        )
        self.candidateLayoutDensity = candidateLayoutDensity
        self.leftRightPagingEnabled = leftRightPagingEnabled
        self.promptCandidatesEnabled = promptCandidatesEnabled
        self.usageHistoryEnabled = usageHistoryEnabled
        self.diagnosticsEnabled = diagnosticsEnabled
    }

    static func loadDefault() -> InputSettings {
        let decoder = JSONDecoder()
        if let userSettingsURL, FileManager.default.fileExists(atPath: userSettingsURL.path) {
            do {
                let data = try Data(contentsOf: userSettingsURL)
                return try decoder.decode(InputSettingsPayload.self, from: data).settings(
                    loggingPrefix: "user settings"
                )
            } catch {
                NSLog("AgentIME user settings load failed at \(userSettingsURL.path): \(error)")
            }
        }

        if let bundledURL = Bundle.main.url(forResource: "settings", withExtension: "json"),
           FileManager.default.fileExists(atPath: bundledURL.path) {
            do {
                let data = try Data(contentsOf: bundledURL)
                return try decoder.decode(InputSettingsPayload.self, from: data).settings(
                    loggingPrefix: "bundled settings"
                )
            } catch {
                NSLog("AgentIME bundled settings load failed at \(bundledURL.path): \(error)")
            }
        }

        return InputSettings()
    }

    static var userSettingsURL: URL? {
        let applicationSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first

        return applicationSupport?
            .appendingPathComponent("AgentIME", isDirectory: true)
            .appendingPathComponent("settings.json")
    }

    func saveUserSettings() throws {
        guard let userSettingsURL = Self.userSettingsURL else {
            return
        }

        try FileManager.default.createDirectory(
            at: userSettingsURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(InputSettingsPayload(settings: self))
        try data.write(to: userSettingsURL, options: .atomic)
    }

    private enum CodingKeys: String, CodingKey {
        case visibleCandidateLimit = "visible_candidate_limit"
        case candidateLayoutDensity = "candidate_layout_density"
        case leftRightPagingEnabled = "left_right_paging_enabled"
        case promptCandidatesEnabled = "prompt_candidates_enabled"
        case usageHistoryEnabled = "usage_history_enabled"
        case diagnosticsEnabled = "diagnostics_enabled"
    }
}

private struct InputSettingsPayload: Codable {
    let visibleCandidateLimit: Int?
    let candidateLayoutDensity: String?
    let leftRightPagingEnabled: Bool?
    let promptCandidatesEnabled: Bool?
    let usageHistoryEnabled: Bool?
    let diagnosticsEnabled: Bool?

    init(
        visibleCandidateLimit: Int? = nil,
        candidateLayoutDensity: String? = nil,
        leftRightPagingEnabled: Bool? = nil,
        promptCandidatesEnabled: Bool? = nil,
        usageHistoryEnabled: Bool? = nil,
        diagnosticsEnabled: Bool? = nil
    ) {
        self.visibleCandidateLimit = visibleCandidateLimit
        self.candidateLayoutDensity = candidateLayoutDensity
        self.leftRightPagingEnabled = leftRightPagingEnabled
        self.promptCandidatesEnabled = promptCandidatesEnabled
        self.usageHistoryEnabled = usageHistoryEnabled
        self.diagnosticsEnabled = diagnosticsEnabled
    }

    init(settings: InputSettings) {
        self.visibleCandidateLimit = settings.visibleCandidateLimit
        self.candidateLayoutDensity = settings.candidateLayoutDensity.rawValue
        self.leftRightPagingEnabled = settings.leftRightPagingEnabled
        self.promptCandidatesEnabled = settings.promptCandidatesEnabled
        self.usageHistoryEnabled = settings.usageHistoryEnabled
        self.diagnosticsEnabled = settings.diagnosticsEnabled
    }

    func settings(loggingPrefix: String) -> InputSettings {
        InputSettings(
            visibleCandidateLimit: visibleCandidateLimit ?? 9,
            candidateLayoutDensity: decodedLayoutDensity(loggingPrefix: loggingPrefix),
            leftRightPagingEnabled: leftRightPagingEnabled ?? false,
            promptCandidatesEnabled: promptCandidatesEnabled ?? true,
            usageHistoryEnabled: usageHistoryEnabled ?? true,
            diagnosticsEnabled: diagnosticsEnabled ?? false
        )
    }

    private func decodedLayoutDensity(loggingPrefix: String) -> CandidateLayoutDensity {
        guard let candidateLayoutDensity else {
            return .compact
        }

        guard let density = CandidateLayoutDensity(rawValue: candidateLayoutDensity) else {
            NSLog("AgentIME \(loggingPrefix) ignored invalid candidate_layout_density: \(candidateLayoutDensity)")
            return .compact
        }

        return density
    }

    private enum CodingKeys: String, CodingKey {
        case visibleCandidateLimit = "visible_candidate_limit"
        case candidateLayoutDensity = "candidate_layout_density"
        case leftRightPagingEnabled = "left_right_paging_enabled"
        case promptCandidatesEnabled = "prompt_candidates_enabled"
        case usageHistoryEnabled = "usage_history_enabled"
        case diagnosticsEnabled = "diagnostics_enabled"
    }
}
