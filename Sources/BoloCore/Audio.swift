import AVFoundation

public enum Audio {
    public static let sampleRate = 16_000.0
    public static let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 1, interleaved: false)!

    public static func load(_ url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        guard let input = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              let conv = AVAudioConverter(from: file.processingFormat, to: format) else { throw CocoaError(.fileReadCorruptFile) }
        try file.read(into: input)
        return convert(input, with: conv, final: true)
    }

    /// Converts one buffer. Reuse the same converter across a stream to keep it continuous.
    public static func convert(_ input: AVAudioPCMBuffer, with conv: AVAudioConverter, final: Bool = false) -> [Float] {
        let ratio = sampleRate / input.format.sampleRate
        let cap = AVAudioFrameCount(Double(input.frameLength) * ratio) + 4096
        guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: cap) else { return [] }
        var fed = false
        var err: NSError?
        conv.convert(to: out, error: &err) { _, status in
            if fed { status.pointee = final ? .endOfStream : .noDataNow; return nil }
            fed = true
            status.pointee = .haveData
            return input
        }
        guard err == nil, let ch = out.floatChannelData else { return [] }
        return Array(UnsafeBufferPointer(start: ch[0], count: Int(out.frameLength)))
    }

    /// Trims silence from both ends and evens out the volume. Quiet speech after a silent
    /// start, typical of Bluetooth mics, otherwise confuses language detection.
    public static func prepare(_ s: [Float]) -> [Float] {
        let w = 800
        let levels = stride(from: 0, to: s.count - w + 1, by: w).map { i -> Float in
            (s[i..<(i + w)].reduce(0) { $0 + $1 * $1 } / Float(w)).squareRoot()
        }
        guard let top = levels.max(), top > 0 else { return s }
        // Relative to the loudest moment, so soft syllables at the edges are kept.
        let floor = top * 0.06
        guard let first = levels.firstIndex(where: { $0 > floor }), let last = levels.lastIndex(where: { $0 > floor }) else { return s }
        let pad = Int(sampleRate * 0.25)
        let cut = s[max(0, first * w - pad)..<min(s.count, (last + 1) * w + pad)]
        let peak = cut.reduce(0) { max($0, abs($1)) }
        let gain = min(20, 0.7 / max(peak, 0.0001))
        return cut.map { $0 * gain }
    }

    /// True if any 100 ms window is loud enough to be speech. Whisper invents text from silence.
    public static func hasSpeech(_ s: [Float], threshold: Float = 0.004) -> Bool {
        let w = 1600
        guard s.count >= w * 3 else { return false }
        var loud = 0
        for i in stride(from: 0, to: s.count - w + 1, by: w) {
            var sum: Float = 0
            for x in s[i..<(i + w)] { sum += x * x }
            if (sum / Float(w)).squareRoot() > threshold { loud += 1; if loud >= 2 { return true } }
        }
        return false
    }
}
