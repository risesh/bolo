import AVFoundation
import BoloCore
import ObjCTry

/// Records the microphone to memory only. A fresh audio engine per recording follows device changes.
final class Recorder: @unchecked Sendable {
    static let maxSeconds = 600.0
    static let noMic = "No microphone. Connect AirPods, a headset or your iPhone"
    static var hasMic: Bool { AVCaptureDevice.default(for: .audio) != nil }
    private let queue = DispatchQueue(label: "bolo.recorder", qos: .userInteractive)
    private let lock = NSLock()
    private var samples: [Float] = []
    private var engine: AVAudioEngine?
    var onLevel: @Sendable (Float) -> Void = { _ in }

    func start(onError: @escaping @Sendable (String) -> Void) {
        queue.async { [self] in
            teardown()
            lock.withLock { samples = [] }
            guard Self.hasMic else { onError(Self.noMic); return }
            // AVAudioEngine raises exceptions when a device vanishes or changes, e.g. AirPods disconnecting.
            var problem: String?
            let raised = BoloTry { problem = self.open() }
            if let why = raised ?? problem {
                NSLog("Microphone failed to start: %@", why)
                teardown()
                onError(Self.hasMic ? "Couldn't start the microphone. Try again" : Self.noMic)
            }
        }
    }

    /// Returns what went wrong, or nil.
    private func open() -> String? {
        let e = AVAudioEngine()
        engine = e
        let input = e.inputNode
        // With no usable input, only the hardware-side format reveals it.
        let hw = input.inputFormat(forBus: 0), fmt = input.outputFormat(forBus: 0)
        guard hw.sampleRate > 0, hw.channelCount > 0, fmt.sampleRate > 0,
              let conv = AVAudioConverter(from: fmt, to: Audio.format) else { return "no usable input" }
        input.installTap(onBus: 0, bufferSize: 2048, format: fmt) { [weak self] buf, _ in
            guard let self else { return }
            let s = Audio.convert(buf, with: conv)
            self.lock.withLock {
                if Double(self.samples.count) < Self.maxSeconds * Audio.sampleRate { self.samples += s }
            }
            let rms = (s.reduce(0) { $0 + $1 * $1 } / Float(max(s.count, 1))).squareRoot()
            self.onLevel(min(1, rms * 12))
        }
        do { try e.start(); return nil } catch { return error.localizedDescription }
    }

    /// Stops and returns what was recorded, at 16 kHz mono.
    func stop() async -> [Float] {
        await withCheckedContinuation { k in
            // A short tail keeps the last word when the key is released early.
            queue.asyncAfter(deadline: .now() + 0.12) { [self] in
                teardown()
                k.resume(returning: lock.withLock { defer { samples = [] }; return samples })
            }
        }
    }

    func discard() { queue.async { [self] in teardown(); lock.withLock { samples = [] } } }

    private func teardown() {
        guard let e = engine else { return }
        engine = nil
        if let why = BoloTry({ e.inputNode.removeTap(onBus: 0); e.stop() }) { NSLog("Microphone failed to stop: %@", why) }
    }
}
