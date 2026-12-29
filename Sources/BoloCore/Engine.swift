import Foundation

public enum SpeechLanguage: String { case english, hinglish }

public struct Transcript {
    public let text: String
    public let language: SpeechLanguage
    public let englishScore: Float?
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
    /// When unsure, prefer the Hinglish model: it copes well with English, while the English
    /// model turns Hindi into made-up English translations.
    static func pick(english: Float, confidence: Float) -> SpeechLanguage { english >= confidence ? .english : .hinglish }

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
            if mode == .english || (mode == .auto && keepBoth) { _ = try? model(.english) }
            if mode != .english { _ = try? model(.hinglish) }
        }
    }

    /// Frees the models. Must run before the process exits, or the GPU code aborts.
    public func shutdown() {
        queue.sync { loaded.removeAll(); detector = nil }
    }

    /// Language scores from the small detector and the full English model, for tuning.
    public func languageScores(_ samples: [Float]) throws -> (small: (en: Float, hi: Float), large: (en: Float, hi: Float)) {
        try queue.sync {
            let small = try detectorModel().detect(samples)
            let large = try model(.english).detect(samples)
            return (small: small, large: large)
        }
    }

    public func transcribe(_ samples: [Float], mode: LanguageMode, hints: [String], englishConfidence: Float) async throws -> Transcript {
        try await withCheckedThrowingContinuation { k in
            queue.async { [self] in
                k.resume(with: Result {
                    let t0 = Date()
                    let audio = Audio.prepare(samples)
                    var score: Float?
                    let lang: SpeechLanguage
                    switch mode {
                    case .english: lang = .english
                    case .hinglish: lang = .hinglish
                    case .auto:
                        let p = try detectorModel().detect(audio)
                        score = p.en
                        lang = Self.pick(english: p.en, confidence: englishConfidence)
                    }
                    let text = try model(lang).transcribe(audio, language: "en", hints: hints)
                    return Transcript(text: text, language: lang, englishScore: score, seconds: Date().timeIntervalSince(t0))
                })
            }
        }
    }
}
