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

enum RustBridgeError: Error {
    case engineUnavailable(String?)
    case queryFailed(String?)
    case expansionFailed(String?)
    case usageRecordFailed(String?)
    case invalidCandidatePayload
}

final class RustBridge {
    private let engine: OpaquePointer?

    static func defaultBridge() -> RustBridge {
        RustBridge(
            configPath: RustBridge.defaultConfigPath(),
            usagePath: RustBridge.defaultUsagePath()
        )
    }

    init(configPath: String, usagePath: String?) {
        engine = configPath.withCString { configPointer in
            if let usagePath {
                return usagePath.withCString { usagePointer in
                    agent_ime_engine_load_from_files(configPointer, usagePointer)
                }
            }

            return agent_ime_engine_load_from_files(configPointer, nil)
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

    private static func applicationSupportDirectory() -> URL? {
        FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first?
            .appendingPathComponent("AgentIME", isDirectory: true)
    }
}
