import SwiftUI
import AppKit
import BoloCore

@MainActor
final class PillModel: ObservableObject {
    enum Status: Equatable { case idle, starting, listening, working, message(String) }
    @Published var status: Status = .idle
    @Published var level: Float = 0
    @Published var provider: Provider = .bolo
    @Published var showSwitch = false
    @Published var undo: (() -> Void)?
    var choose: (Provider) -> Void = { _ in }
}

private struct PillView: View {
    @ObservedObject var m: PillModel

    var body: some View {
        HStack(spacing: 10) {
            status
            if let undo = m.undo {
                Button("Undo", action: undo).buttonStyle(.plain).font(.callout.weight(.semibold)).foregroundStyle(.tint)
            }
            if m.showSwitch {
                HStack(spacing: 2) {
                    choice("Wispr Flow", .wispr)
                    choice("Bolo", .bolo)
                }
                .padding(2)
                .background(.quaternary, in: Capsule())
            }
        }
        .font(.callout)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.quaternary))
        .fixedSize()
        .padding(12)
    }

    @ViewBuilder private var status: some View {
        switch m.status {
        case .idle: EmptyView()
        case .starting:
            HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Starting mic") }
        case .listening:
            HStack(spacing: 6) {
                Circle().fill(.red).frame(width: 8, height: 8).scaleEffect(1 + CGFloat(m.level) * 0.9)
                Text("Listening")
            }
            .accessibilityElement(children: .combine)
        case .working:
            HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Writing") }
        case .message(let s): Text(s)
        }
    }

    private func choice(_ title: String, _ p: Provider) -> some View {
        Button { m.choose(p) } label: {
            Text(title)
                .padding(.horizontal, 9).padding(.vertical, 3)
                .foregroundStyle(m.provider == p ? Color.white : Color.primary)
                .background(m.provider == p ? Color.accentColor : .clear, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(m.provider == p ? .isSelected : [])
    }
}

private final class ClickThroughHost<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Small floating panel. Never takes focus from the app being typed in.
@MainActor
final class Pill {
    let model = PillModel()
    private let panel: NSPanel
    private var hideTask: Task<Void, Never>?

    init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.contentView = ClickThroughHost(rootView: PillView(m: model))
    }

    func show(_ status: PillModel.Status, hideAfter seconds: Double? = nil, undo: (() -> Void)? = nil) {
        hideTask?.cancel()
        model.status = status
        model.undo = undo
        if status == .idle && !model.showSwitch && undo == nil { panel.orderOut(nil); return }
        layout()
        // Again after SwiftUI has applied the change, since the width depends on it.
        DispatchQueue.main.async { [weak self] in self?.layout() }
        panel.orderFrontRegardless()
        if let seconds {
            hideTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(seconds))
                if !Task.isCancelled { self?.panel.orderOut(nil) }
            }
        }
    }

    func hide() { hideTask?.cancel(); panel.orderOut(nil) }

    private func layout() {
        guard let v = panel.contentView else { return }
        let size = v.fittingSize
        let mouse = NSEvent.mouseLocation
        guard let f = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main)?.visibleFrame else { return }
        panel.setFrame(NSRect(x: f.midX - size.width / 2, y: f.minY + 24, width: size.width, height: size.height), display: true)
    }
}
