import AppKit

/// Opens and quits Wispr Flow the normal way. Nothing inside it is read.
@MainActor
enum WisprFlow {
    static let bundleID = "com.electron.wispr-flow"

    static let website = URL(string: "https://wisprflow.ai")!
    static var url: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) }
    static var isInstalled: Bool { url != nil }
    static var running: [NSRunningApplication] { NSRunningApplication.runningApplications(withBundleIdentifier: bundleID) }

    static func open() {
        guard let url, running.isEmpty else { return }
        let c = NSWorkspace.OpenConfiguration()
        c.activates = false
        NSWorkspace.shared.openApplication(at: url, configuration: c)
    }

    /// Asks it to quit. Returns false if it is still running afterwards; never forces it.
    static func quit() async -> Bool {
        running.forEach { $0.terminate() }
        for _ in 0..<20 {
            if running.isEmpty { return true }
            try? await Task.sleep(for: .milliseconds(250))
        }
        return running.isEmpty
    }
}
