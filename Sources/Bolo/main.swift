import AppKit
import BoloCore

let args = Array(CommandLine.arguments.dropFirst())
switch args.first {
case "transcribe": CLI.transcribe(Array(args.dropFirst()))
case "detect": CLI.detect(Array(args.dropFirst()))
case "mic-test": CLI.micTest()
case "--version": print(AppInfo.version)
case let unknown? where !unknown.hasPrefix("-"):
    print("Unknown command \(unknown). Use transcribe, detect or mic-test.")
    exit(2)
default:
    MainActor.assumeIsolated {
        if let id = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: { $0 != .current }) {
            exit(0)
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}

enum AppInfo {
    static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev" }
}
