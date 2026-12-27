import AppKit
import BoloCore

/// Watches one modifier key. Other keys are only noticed while it is held, to spot
/// shortcuts such as fn+Delete, and are never recorded.
@MainActor
final class HotkeyMonitor {
    var onDown: () -> Void = {}
    var onUp: () -> Void = {}
    var onCancel: () -> Void = {}
    var key: Hotkey = .fn { didSet { if held { held = false; onCancel() } } }

    private var monitors: [Any] = []
    private var keyMonitors: [Any] = []
    private var held = false

    /// Call again after Accessibility is granted; earlier monitors stay silent.
    func start() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged, handler: { [weak self] e in
            MainActor.assumeIsolated { self?.flags(e) }
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged, handler: { [weak self] e in
            MainActor.assumeIsolated { self?.flags(e) }
            return e
        }) { monitors.append(m) }
    }

    private func flags(_ e: NSEvent) {
        let code: UInt16 = key == .fn ? 63 : 61
        guard e.keyCode == code else {
            if held { release(cancelled: true) }
            return
        }
        // 0x40 is the right-hand Option key; plain .option would also match the left one.
        let down = key == .fn ? e.modifierFlags.contains(.function) : e.modifierFlags.rawValue & 0x40 != 0
        if down && !held {
            let others = e.modifierFlags.intersection([.command, .control, .shift, key == .fn ? .option : .function])
            guard others.isEmpty else { return }
            held = true
            if let m = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { [weak self] _ in
                MainActor.assumeIsolated { self?.release(cancelled: true) }
            }) { keyMonitors.append(m) }
            onDown()
        } else if !down && held {
            release(cancelled: false)
        }
    }

    private func release(cancelled: Bool) {
        guard held else { return }
        held = false
        keyMonitors.forEach(NSEvent.removeMonitor)
        keyMonitors = []
        cancelled ? onCancel() : onUp()
    }
}
