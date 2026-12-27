import Foundation

public enum SpeechLanguage: String { case english, hinglish }

public struct Transcript {
    public let text: String
    public let language: SpeechLanguage
    public let hindiProbability: Float?
    public let seconds: Double
}

/// Owns the speech models and picks one per recording. All work runs on one serial queue.
public final class Engine: @unchecked Sendable {
    private let queue = DispatchQueue(label: "bolo.engine", qos: .userInitiated)
    private let dir: URL
    private let keepBoth: Bool
    private var loaded: [SpeechLanguage: WhisperModel] = [:]
    private var detector: WhisperModel?

    public static var memoryGB: Double { Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824 }

    public init(models: URL = Paths.models, keepBoth: Bool = Engine.memoryGB > 12) {
        dir = models
        self.keepBoth = keepBoth
    }

    static func files(_ l: SpeechLanguage) -> [String] {
        let base = l == .english ? "ggml-large-v3-turbo" : "ggml-apex-hinglish"
        return ["\(base)-q8_0.bin", "\(base)-q5_0.bin"]
    }
    static let detectorFile = "ggml-base-q5_1.bin"

    private func model(_ l: SpeechLanguage) throws -> WhisperModel {
        if let m = loaded[l] { return m }
        if !keepBoth { loaded.removeAll() }
        guard let url = Self.files(l).map({ dir.appendingPathComponent($0) })
            .first(where: { FileManager.default.fileExists(atPath: $0.path) }) else {
            throw BoloError("The \(l.rawValue) speech model is missing. Run the installer again.")
        }
        let m = try WhisperModel(url)
        loaded[l] = m
        return m
    }

    private func detectorModel() throws -> WhisperModel {
        if let d = detector { return d }
        let d = try WhisperModel(dir.appendingPathComponent(Self.detectorFile))
        detector = d
        return d
    }

    /// Loads models ahead of the first dictation.
    public func warmUp(_ mode: LanguageMode) {
        queue.async { [self] in
            if mode == .auto { _ = try? detectorModel() }
            if mode != .hinglish { _ = try? model(.english) }
            if mode == .hinglish || (mode == .auto && keepBoth) { _ = try? model(.hinglish) }
        }
    }

    /// Frees the models. Must run before the process exits, or the GPU code aborts.
    public func shutdown() {
        queue.sync { loaded.removeAll(); detector = nil }
    }

    public func transcribe(_ samples: [Float], mode: LanguageMode, hints: [String], hindiThreshold: Float) async throws -> Transcript {
        try await withCheckedThrowingContinuation { k in
            queue.async { [self] in
                k.resume(with: Result {
                    let t0 = Date()
                    var hi: Float?
                    let lang: SpeechLanguage
                    switch mode {
                    case .english: lang = .english
                    case .hinglish: lang = .hinglish
                    case .auto:
                        let p = try detectorModel().detect(samples)
                        hi = p.hi
                        lang = p.hi >= hindiThreshold ? .hinglish : .english
                    }
                    let text = try model(lang).transcribe(samples, language: "en", hints: hints)
                    return Transcript(text: text, language: lang, hindiProbability: hi, seconds: Date().timeIntervalSince(t0))
                })
            }
        }
    }
}
