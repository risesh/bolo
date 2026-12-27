import Foundation
import whisper

public struct BoloError: LocalizedError {
    public let errorDescription: String?
    public init(_ m: String) { errorDescription = m }
}

/// One loaded speech model. Not thread-safe; `Engine` serialises access.
final class WhisperModel {
    private let ctx: OpaquePointer
    private static let threads = Int32(max(2, min(4, ProcessInfo.processInfo.activeProcessorCount - 2)))
    private static let quiet: Void = {
        if ProcessInfo.processInfo.environment["BOLO_DEBUG"] == nil { whisper_log_set({ _, _, _ in }, nil) }
    }()

    init(_ url: URL) throws {
        _ = Self.quiet
        var p = whisper_context_default_params()
        p.use_gpu = true
        p.flash_attn = true
        guard let c = whisper_init_from_file_with_params(url.path, p) else {
            throw BoloError("Could not load the speech model \(url.lastPathComponent). Run the installer again.")
        }
        ctx = c
    }

    deinit { whisper_free(ctx) }

    /// Probabilities for English and Hindi-like languages, from the first 30 seconds.
    func detect(_ samples: [Float]) -> (en: Float, hi: Float) {
        let n = min(samples.count, Int(Audio.sampleRate) * 30)
        guard whisper_pcm_to_mel(ctx, samples, Int32(n), Self.threads) == 0 else { return (1, 0) }
        var probs = [Float](repeating: 0, count: Int(whisper_lang_max_id()) + 1)
        guard whisper_lang_auto_detect(ctx, 0, Self.threads, &probs) >= 0 else { return (1, 0) }
        func p(_ code: String) -> Float { probs[Int(whisper_lang_id(code))] }
        // Urdu sounds the same as spoken Hindi, and close neighbours are often confused with it.
        return (p("en"), p("hi") + p("ur") + p("pa") + p("mr") + p("ne"))
    }

    func transcribe(_ samples: [Float], language: String, hints: [String]) throws -> String {
        var p = whisper_full_default_params(WHISPER_SAMPLING_GREEDY)
        p.n_threads = Self.threads
        p.print_progress = false
        p.print_realtime = false
        p.print_timestamps = false
        p.no_context = true
        p.suppress_blank = true
        p.suppress_nst = true
        p.greedy.best_of = 1
        let prompt = hints.isEmpty ? "" : "Glossary: " + hints.joined(separator: ", ") + "."
        let rc = language.withCString { lang in
            prompt.withCString { pr -> Int32 in
                p.language = lang
                if !hints.isEmpty { p.initial_prompt = pr }
                return whisper_full(ctx, p, samples, Int32(samples.count))
            }
        }
        guard rc == 0 else { throw BoloError("Transcription failed (code \(rc)).") }
        var text = ""
        for i in 0..<whisper_full_n_segments(ctx) {
            if whisper_full_get_segment_no_speech_prob(ctx, i) > 0.8 { continue }
            if let c = whisper_full_get_segment_text(ctx, i) { text += String(cString: c) }
        }
        return text
    }
}
