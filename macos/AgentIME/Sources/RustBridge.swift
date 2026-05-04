import Foundation

struct TemplateCandidate: Decodable {
    let templateId: String
    let title: String
    let trigger: String
    let preview: String
    let score: Int64
    let matchKind: String

    enum CodingKeys: String, CodingKey {
        case templateId = "template_id"
        case title
        case trigger
        case preview
        case score
        case matchKind = "match_kind"
    }
}

enum InputCandidate: Decodable {
    case original(text: String)
    case rime(text: String, comment: String, index: Int, input: String)
    case english(text: String)
    case template(TemplateCandidate)

    private enum CodingKeys: String, CodingKey {
        case kind
        case text
        case comment
        case index
        case input
        case templateId = "template_id"
        case title
        case trigger
        case preview
        case score
        case matchKind = "match_kind"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try container.decode(String.self, forKey: .kind)

        switch kind {
        case "original":
            self = .original(text: try container.decode(String.self, forKey: .text))
        case "rime":
            self = .rime(
                text: try container.decode(String.self, forKey: .text),
                comment: try container.decodeIfPresent(String.self, forKey: .comment) ?? "",
                index: try container.decode(Int.self, forKey: .index),
                input: try container.decodeIfPresent(String.self, forKey: .input) ?? ""
            )
        case "english":
            self = .english(text: try container.decode(String.self, forKey: .text))
        case "template":
            self = .template(TemplateCandidate(
                templateId: try container.decode(String.self, forKey: .templateId),
                title: try container.decode(String.self, forKey: .title),
                trigger: try container.decode(String.self, forKey: .trigger),
                preview: try container.decode(String.self, forKey: .preview),
                score: try container.decode(Int64.self, forKey: .score),
                matchKind: try container.decode(String.self, forKey: .matchKind)
            ))
        default:
            throw RustBridgeError.invalidCandidatePayload
        }
    }
}

enum RustBridgeError: Error {
    case engineUnavailable(String?)
    case queryFailed(String?)
    case expansionFailed(String?)
    case rimeSelectionFailed(String?)
    case usageRecordFailed(String?)
    case invalidCandidatePayload
}

final class RustBridge {
    private let engine: OpaquePointer?

    static func defaultBridge() -> RustBridge {
        defaultBridge(settings: InputSettings.loadDefault())
    }

    static func defaultBridge(settings: InputSettings) -> RustBridge {
        return RustBridge(
            configPath: RustBridge.defaultConfigPath(),
            usagePath: settings.usageHistoryEnabled ? RustBridge.defaultUsagePath() : nil,
            rimeSharedDataPath: RustBridge.defaultRimeSharedDataPath(),
            rimeUserDataPath: RustBridge.defaultRimeUserDataPath()
        )
    }

    init(configPath: String, usagePath: String?, rimeSharedDataPath: String?, rimeUserDataPath: String?) {
        engine = configPath.withCString { configPointer in
            if let usagePath {
                return usagePath.withCString { usagePointer in
                    Self.loadEngine(
                        configPointer: configPointer,
                        usagePointer: usagePointer,
                        rimeSharedDataPath: rimeSharedDataPath,
                        rimeUserDataPath: rimeUserDataPath
                    )
                }
            }

            return Self.loadEngine(
                configPointer: configPointer,
                usagePointer: nil,
                rimeSharedDataPath: rimeSharedDataPath,
                rimeUserDataPath: rimeUserDataPath
            )
        }
    }

    deinit {
        if let engine {
            agent_ime_engine_free(engine)
        }
    }

    var startupError: String? {
        if engine == nil {
            return lastError()
        }

        return nil
    }

    func inputCandidates(for input: String) throws -> [InputCandidate] {
        guard let engine else {
            throw RustBridgeError.engineUnavailable(lastError())
        }

        let rawJson = input.withCString { inputPointer in
            agent_ime_query_input_candidates_json(engine, inputPointer)
        }
        guard let rawJson else {
            throw RustBridgeError.queryFailed(lastError())
        }
        defer {
            agent_ime_string_free(rawJson)
        }

        let json = String(cString: rawJson)
        guard let data = json.data(using: .utf8) else {
            throw RustBridgeError.invalidCandidatePayload
        }

        return try JSONDecoder().decode([InputCandidate].self, from: data)
    }

    func candidates(for input: String) throws -> [TemplateCandidate] {
        guard let engine else {
            throw RustBridgeError.engineUnavailable(lastError())
        }

        let rawJson = input.withCString { inputPointer in
            agent_ime_query_candidates_json(engine, inputPointer)
        }
        guard let rawJson else {
            throw RustBridgeError.queryFailed(lastError())
        }
        defer {
            agent_ime_string_free(rawJson)
        }

        let json = String(cString: rawJson)
        guard let data = json.data(using: .utf8) else {
            throw RustBridgeError.invalidCandidatePayload
        }

        return try JSONDecoder().decode([TemplateCandidate].self, from: data)
    }

    func expand(templateId: String) throws -> String {
        guard let engine else {
            throw RustBridgeError.engineUnavailable(lastError())
        }

        let rawExpanded = templateId.withCString { idPointer in
            agent_ime_expand_template(engine, idPointer)
        }
        guard let rawExpanded else {
            throw RustBridgeError.expansionFailed(lastError())
        }
        defer {
            agent_ime_string_free(rawExpanded)
        }

        return String(cString: rawExpanded)
    }

    func selectRimeCandidate(input: String, index: Int) throws -> String {
        guard let engine else {
            throw RustBridgeError.engineUnavailable(lastError())
        }

        let rawCommit = input.withCString { inputPointer in
            agent_ime_select_rime_candidate(engine, inputPointer, index)
        }
        guard let rawCommit else {
            throw RustBridgeError.rimeSelectionFailed(lastError())
        }
        defer {
            agent_ime_string_free(rawCommit)
        }

        return String(cString: rawCommit)
    }

    func recordUsage(templateId: String) throws {
        guard let engine else {
            throw RustBridgeError.engineUnavailable(lastError())
        }

        let didRecord = templateId.withCString { idPointer in
            agent_ime_record_template_usage(engine, idPointer)
        }
        if didRecord == false {
            throw RustBridgeError.usageRecordFailed(lastError())
        }
    }

    private static func loadEngine(
        configPointer: UnsafePointer<CChar>,
        usagePointer: UnsafePointer<CChar>?,
        rimeSharedDataPath: String?,
        rimeUserDataPath: String?
    ) -> OpaquePointer? {
        guard let rimeSharedDataPath, let rimeUserDataPath else {
            return agent_ime_engine_load_from_files(configPointer, usagePointer)
        }

        return rimeSharedDataPath.withCString { sharedPointer in
            rimeUserDataPath.withCString { userPointer in
                agent_ime_engine_load_from_all(
                    configPointer,
                    usagePointer,
                    sharedPointer,
                    userPointer
                )
            }
        }
    }

    private func lastError() -> String? {
        let rawError = agent_ime_last_error_message()
        guard let rawError else {
            return nil
        }
        defer {
            agent_ime_string_free(rawError)
        }

        return String(cString: rawError)
    }

    private static func defaultConfigPath() -> String {
        let applicationSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first

        let userConfig = applicationSupport?
            .appendingPathComponent("AgentIME", isDirectory: true)
            .appendingPathComponent("templates.json")

        if let path = userConfig?.path, FileManager.default.fileExists(atPath: path) {
            return path
        }

        if let bundledPath = Bundle.main.path(forResource: "templates", ofType: "json") {
            return bundledPath
        }

        return ""
    }

    private static func defaultUsagePath() -> String? {
        applicationSupportDirectory()?
            .appendingPathComponent("usage.json")
            .path
    }

    private static func defaultRimeSharedDataPath() -> String? {
        Bundle.main.resourceURL?
            .appendingPathComponent("rime", isDirectory: true)
            .path
    }

    private static func defaultRimeUserDataPath() -> String? {
        applicationSupportDirectory()?
            .appendingPathComponent("Rime", isDirectory: true)
            .path
    }

    private static func applicationSupportDirectory() -> URL? {
        FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first?
            .appendingPathComponent("AgentIME", isDirectory: true)
    }
}
