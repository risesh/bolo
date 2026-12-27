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
