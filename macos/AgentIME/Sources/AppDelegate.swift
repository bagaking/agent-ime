import Cocoa
import Foundation
import InputMethodKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var server: IMKServer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        configureBundledRuntimeData()

        let bundle = Bundle.main
        let connectionName = bundle.object(forInfoDictionaryKey: "InputMethodConnectionName") as? String
            ?? "AgentIME_Connection"

        server = IMKServer(name: connectionName, bundleIdentifier: bundle.bundleIdentifier)
    }

    private func configureBundledRuntimeData() {
        guard let openccPath = Bundle.main.resourceURL?
            .appendingPathComponent("opencc", isDirectory: true)
            .path else {
            return
        }

        guard FileManager.default.fileExists(atPath: openccPath) else {
            return
        }

        setenv("OPENCC_DATA_DIR", openccPath, 0)
    }
}
