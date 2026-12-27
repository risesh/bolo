import AVFoundation
import BoloCore

/// Records the microphone to memory only. A fresh audio engine per recording follows device changes.
final class Recorder: @unchecked Sendable {
    static let maxSeconds = 600.0
    private let queue = DispatchQueue(label: "bolo.recorder", qos: .userInteractive)
    private let lock = NSLock()
    private var samples: [Float] = []
    private var engine: AVAudioEngine?
    var onLevel: @Sendable (Float) -> Void = { _ in }

    func start(onError: @escaping @Sendable (String) -> Void) {
        queue.async { [self] in
            teardown()
            lock.withLock { samples = [] }
            let e = AVAudioEngine()
            let input = e.inputNode
            let fmt = input.outputFormat(forBus: 0)
            guard fmt.sampleRate > 0, fmt.channelCount > 0,
                  let conv = AVAudioConverter(from: fmt, to: Audio.format) else {
                onError("No microphone found"); return
            }
            input.installTap(onBus: 0, bufferSize: 2048, format: fmt) { [weak self] buf, _ in
                guard let self else { return }
                let s = Audio.convert(buf, with: conv)
                self.lock.withLock {
                    if Double(self.samples.count) < Self.maxSeconds * Audio.sampleRate { self.samples += s }
                }
                let rms = (s.reduce(0) { $0 + $1 * $1 } / Float(max(s.count, 1))).squareRoot()
                self.onLevel(min(1, rms * 12))
            }
            do { try e.start(); engine = e }
            catch { input.removeTap(onBus: 0); onError("Couldn't start the microphone") }
        }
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
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
    }
}
