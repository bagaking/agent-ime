import Carbon
import Foundation

let expectedBundleID = "dev.bagaking.inputmethod.AgentIME"
let expectedInputModeID = "dev.bagaking.inputmethod.AgentIME.Template"

enum CheckFailure: Error {
    case badArguments
    case appMissing(String)
    case registrationFailed(OSStatus)
    case preferencesWriteFailed
    case missingBundleSource
    case missingInputMode
    case inputModeNotInEnabledList
    case inputModeNotEnabled
    case inputModeNotSelectable
}

func stringProperty(_ source: TISInputSource, _ key: CFString) -> String {
    guard let value = TISGetInputSourceProperty(source, key) else {
        return "nil"
    }

    return String(describing: unsafeBitCast(value, to: CFString.self))
}

func boolProperty(_ source: TISInputSource, _ key: CFString) -> Bool? {
    guard let value = TISGetInputSourceProperty(source, key) else {
        return nil
    }

    return CFBooleanGetValue(unsafeBitCast(value, to: CFBoolean.self))
}

func inputSources(matching query: CFDictionary? = nil, includeAll: Bool = true) -> [TISInputSource] {
    guard let unmanagedSources = TISCreateInputSourceList(query, includeAll) else {
        return []
    }

    let sources = unmanagedSources.takeRetainedValue() as NSArray
    return sources.map { item in
        item as! TISInputSource
    }
}

func inputSource(id: String) -> TISInputSource? {
    let query = [kTISPropertyInputSourceID as String: id] as CFDictionary
    return inputSources(matching: query).first
}

func inputSources(id: String) -> [TISInputSource] {
    let query = [kTISPropertyInputSourceID as String: id] as CFDictionary
    return inputSources(matching: query)
}

func enabledInputSources() -> [[String: Any]] {
    let domain = "com.apple.HIToolbox" as CFString
    let key = "AppleEnabledInputSources" as CFString
    guard let rawSources = CFPreferencesCopyAppValue(key, domain) else {
        return []
    }

    guard let array = rawSources as? NSArray else {
        return []
    }

    return array.compactMap { item in
        guard let dictionary = item as? NSDictionary else {
            return nil
        }

        return dictionary as? [String: Any]
    }
}

func enabledInputSourcesContainAgentIME(_ sources: [[String: Any]]) -> Bool {
    sources.contains { source in
        source["Bundle ID"] as? String == expectedBundleID
            && source["Input Mode"] as? String == expectedInputModeID
            && source["InputSourceKind"] as? String == "Input Mode"
    }
}

func ensureEnabledInputSourceListContainsAgentIME() throws {
    let domain = "com.apple.HIToolbox" as CFString
    let enabledSourcesKey = "AppleEnabledInputSources" as CFString
    let updateTimeKey = "AppleInputSourceUpdateTime" as CFString
    var sources = enabledInputSources()

    if enabledInputSourcesContainAgentIME(sources) {
        return
    }

    sources.append([
        "Bundle ID": expectedBundleID,
        "Input Mode": expectedInputModeID,
        "InputSourceKind": "Input Mode",
    ])

    CFPreferencesSetAppValue(enabledSourcesKey, sources as CFArray, domain)
    CFPreferencesSetAppValue(updateTimeKey, Date() as CFDate, domain)

    guard CFPreferencesAppSynchronize(domain) else {
        throw CheckFailure.preferencesWriteFailed
    }
}

func registerApp(at path: String) throws {
    guard FileManager.default.fileExists(atPath: path) else {
        throw CheckFailure.appMissing(path)
    }

    let status = TISRegisterInputSource(URL(fileURLWithPath: path) as CFURL)
    if status != noErr {
        throw CheckFailure.registrationFailed(status)
    }

    if let inputMode = inputSource(id: expectedInputModeID) {
        _ = TISEnableInputSource(inputMode)
    }

    try ensureEnabledInputSourceListContainsAgentIME()
}

func checkIndexed() throws {
    guard let bundleSource = inputSource(id: expectedBundleID) else {
        throw CheckFailure.missingBundleSource
    }

    let indexedInputModes = inputSources(id: expectedInputModeID)
    guard let inputMode = indexedInputModes.first else {
        throw CheckFailure.missingInputMode
    }

    let enabledSources = enabledInputSources()
    let modeEnabled = boolProperty(inputMode, kTISPropertyInputSourceIsEnabled) ?? false
    let modeSelectable = boolProperty(inputMode, kTISPropertyInputSourceIsSelectCapable) ?? false

    guard enabledInputSourcesContainAgentIME(enabledSources) else {
        throw CheckFailure.inputModeNotInEnabledList
    }

    guard modeEnabled else {
        throw CheckFailure.inputModeNotEnabled
    }

    guard modeSelectable else {
        throw CheckFailure.inputModeNotSelectable
    }

    print("AgentIME is indexed by macOS Text Input Services")
    print("  bundle: id=\(stringProperty(bundleSource, kTISPropertyInputSourceID)) type=\(stringProperty(bundleSource, kTISPropertyInputSourceType))")
    print("  mode: id=\(stringProperty(inputMode, kTISPropertyInputSourceID)) name=\(stringProperty(inputMode, kTISPropertyLocalizedName))")
    print("  enabled input sources: contains \(expectedInputModeID)")
    if indexedInputModes.count > 1 {
        print("  warning: found \(indexedInputModes.count) indexed AgentIME Template sources; move old AgentIME.app backups out of Input Methods and restart Text Input services")
    }
}

func run() throws {
    let args = Array(CommandLine.arguments.dropFirst())
    if args.isEmpty {
        try checkIndexed()
        return
    }

    if args.count == 2, args[0] == "--register" {
        try registerApp(at: args[1])
        try checkIndexed()
        return
    }

    do {
        throw CheckFailure.badArguments
    }
}

do {
    try run()
} catch CheckFailure.badArguments {
    fputs("Usage: swift scripts/check-input-source.swift [--register path/to/AgentIME.app]\n", stderr)
    exit(64)
} catch CheckFailure.appMissing(let path) {
    fputs("AgentIME app does not exist: \(path)\n", stderr)
    exit(1)
} catch CheckFailure.registrationFailed(let status) {
    fputs("TISRegisterInputSource failed with status \(status)\n", stderr)
    exit(1)
} catch CheckFailure.preferencesWriteFailed {
    fputs("Failed to update com.apple.HIToolbox AppleEnabledInputSources\n", stderr)
    exit(1)
} catch CheckFailure.missingBundleSource {
    fputs("AgentIME bundle input source is not indexed by macOS Text Input Services\n", stderr)
    exit(1)
} catch CheckFailure.missingInputMode {
    fputs("AgentIME Template input mode is not indexed by macOS Text Input Services\n", stderr)
    exit(1)
} catch CheckFailure.inputModeNotInEnabledList {
    fputs("AgentIME Template input mode is indexed but not present in AppleEnabledInputSources\n", stderr)
    exit(1)
} catch CheckFailure.inputModeNotEnabled {
    fputs("AgentIME Template input mode is indexed but not enabled\n", stderr)
    exit(1)
} catch CheckFailure.inputModeNotSelectable {
    fputs("AgentIME Template input mode is indexed but not selectable\n", stderr)
    exit(1)
} catch {
    fputs("Unexpected AgentIME input source check failure: \(error)\n", stderr)
    exit(1)
}
