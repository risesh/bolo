import SwiftUI
import AVFoundation
import AppKit
import BoloCore

enum Setup {
    static var micGranted: Bool { AVCaptureDevice.authorizationStatus(for: .audio) == .authorized }
    static var accessibilityGranted: Bool { AXIsProcessTrusted() }
    /// 0 means "Do Nothing", which stops macOS from also reacting to fn.
    static var fnKeyFree: Bool {
        CFPreferencesAppSynchronize("com.apple.HIToolbox" as CFString)
        return (CFPreferencesCopyAppValue("AppleFnUsageType" as CFString, "com.apple.HIToolbox" as CFString) as? Int) == 0
    }
    static func open(_ pane: String) { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:" + pane)!) }

    static func requestMic() {
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            AVCaptureDevice.requestAccess(for: .audio) { _ in }
        } else { open("com.apple.preference.security?Privacy_Microphone") }
    }
    static func requestAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }
}

struct SetupView: View {
    let usesFn: Bool
    let provider: () -> Provider
    let choose: (Provider) -> Void
    let done: () -> Void
    @State private var tick = 0
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Set up Bolo").font(.title2.weight(.semibold))
            VStack(alignment: .leading, spacing: 8) {
                Text("Which app should handle dictation?").fontWeight(.medium)
                if WisprFlow.isInstalled {
                    card(.wispr, "Wispr Flow first", "Switch to Bolo when your words run out. Goes back after the weekly reset.")
                    card(.bolo, "Bolo", "Runs on this Mac. No word limit.")
                    Text("Change this any time: hold your key and click the other name.").font(.callout).foregroundStyle(.secondary)
                } else {
                    card(.bolo, "Bolo", "Runs on this Mac. No word limit.")
                    HStack {
                        Text("Wispr Flow isn’t installed. Install it to switch between the two.").font(.callout).foregroundStyle(.secondary)
                        Spacer()
                        Button("Get Wispr Flow") { NSWorkspace.shared.open(WisprFlow.website) }
                    }
                }
            }
            Divider()
            row(Setup.micGranted, "Microphone", "Hears you while you hold the key.", "Allow", Setup.requestMic)
            if !Recorder.hasMic {
                row(false, "No microphone connected", "Connect AirPods, a headset or your iPhone.", "Sound Settings") {
                    Setup.open("com.apple.Sound-Settings.extension")
                }
            }
            row(Setup.accessibilityGranted, "Accessibility", "Notices the key, pastes your text, and learns from your edits.", "Allow", Setup.requestAccessibility)
            if usesFn {
                row(Setup.fnKeyFree, "Free up the fn key", "Set “Press 🌐 key to” to “Do Nothing”.", "Open Settings") {
                    Setup.open("com.apple.Keyboard-Settings.extension")
                }
            }
            Divider()
            HStack {
                Text(usesFn ? "Hold fn, speak, then let go." : "Hold Right Option, speak, then let go.").foregroundStyle(.secondary)
                Spacer()
                Button("Done", action: done).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 460)
        .id(tick)
        .onReceive(timer) { _ in tick += 1 }
    }

    private func card(_ p: Provider, _ title: String, _ detail: String) -> some View {
        let on = provider() == p
        return Button { choose(p); tick += 1 } label: {
            HStack(spacing: 12) {
                Image(systemName: on ? "largecircle.fill.circle" : "circle").font(.title3)
                    .foregroundStyle(on ? Color.accentColor : .secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).fontWeight(.medium)
                    Text(detail).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(10)
            .contentShape(Rectangle())
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(on ? Color.accentColor : Color.gray.opacity(0.35)))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func row(_ ok: Bool, _ title: String, _ detail: String, _ action: String, _ run: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: ok ? "checkmark.circle.fill" : "circle").foregroundStyle(ok ? .green : .secondary).font(.title3)
                .accessibilityLabel(ok ? "Done" : "Not done")
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.medium)
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if !ok { Button(action, action: run) }
        }
    }
}

struct FixView: View {
    let original: String
    let save: (String) -> Void
    let cancel: () -> Void
    @State private var text: String

    init(original: String, save: @escaping (String) -> Void, cancel: @escaping () -> Void) {
        self.original = original; self.save = save; self.cancel = cancel
        _text = State(initialValue: original)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Correct the words Bolo got wrong. The fixed text is copied when you save.").foregroundStyle(.secondary)
            TextEditor(text: $text).font(.body).frame(minHeight: 120)
            HStack {
                Spacer()
                Button("Cancel", action: cancel).keyboardShortcut(.cancelAction)
                Button("Save and Copy") { save(text) }.keyboardShortcut(.defaultAction).disabled(text == original)
            }
        }
        .padding(20)
        .frame(width: 480)
    }
}

@MainActor
final class WindowHolder {
    private var window: NSWindow?

    func show<V: View>(_ title: String, _ view: V) {
        close()
        let w = NSWindow(contentViewController: NSHostingController(rootView: view))
        w.title = title
        w.styleMask = [.titled, .closable]
        w.isReleasedWhenClosed = false
        w.center()
        window = w
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    func close() { window?.close(); window = nil }
}
