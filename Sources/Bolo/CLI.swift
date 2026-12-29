import AVFoundation
import BoloCore

enum CLI {
    /// Opens the microphone for four seconds and reports how quickly sound arrives. Nothing is kept.
    static func micTest() -> Never {
        let r = Recorder()
        let t0 = Date()
        final class Seen: @unchecked Sendable { var buffer = false, sound = false }
        let seen = Seen()
        func ms() -> Int { Int(Date().timeIntervalSince(t0) * 1000) }
        print("Microphone: \(AVCaptureDevice.default(for: .audio)?.localizedName ?? "none")")
        r.onLevel = { l in
            if !seen.buffer { seen.buffer = true; print("First audio after \(ms()) ms") }
            // Devices can send pure digital silence while they wake up.
            if l > 0 && !seen.sound { seen.sound = true; print("First real sound after \(ms()) ms") }
        }
        r.start { why in print(why); exit(1) }
        Task {
            try? await Task.sleep(for: .seconds(4))
            let s = await r.stop()
            print("Received \(String(format: "%.1f", Double(s.count) / Audio.sampleRate))s of audio in 4s")
            exit(s.isEmpty ? 1 : 0)
        }
        dispatchMain()
    }

    /// bolo detect file.wav ... prints language scores.
    static func detect(_ files: [String]) -> Never {
        let engine = Engine()
        for f in files {
            guard let s = (try? Audio.load(URL(fileURLWithPath: f))).map(Audio.prepare), let r = try? engine.languageScores(s) else { print("\(f): failed"); continue }
            print(String(format: "%@  small en=%.3f hi=%.3f   large en=%.3f hi=%.3f", (f as NSString).lastPathComponent, r.small.en, r.small.hi, r.large.en, r.large.hi))
        }
        engine.shutdown()
        exit(0)
    }

    /// bolo transcribe [--lang auto|english|hinglish] file.wav ...
    static func transcribe(_ args: [String]) -> Never {
        var mode = LanguageMode.auto
        var files: [String] = []
        var i = 0
        while i < args.count {
            if args[i] == "--lang", i + 1 < args.count, let m = LanguageMode(rawValue: args[i + 1]) { mode = m; i += 2 }
            else { files.append(args[i]); i += 1 }
        }
        guard !files.isEmpty else {
            print("Usage: Bolo transcribe [--lang auto|english|hinglish] file.wav ..."); exit(2)
        }
        let config = Config.load()
        let dict = (try? PersonalDictionary.load()) ?? PersonalDictionary()
        let engine = Engine()
        let paths = files, chosen = mode
        Task {
            var failed = false
            for f in paths {
                do {
                    let s = try Audio.load(URL(fileURLWithPath: f))
                    let r = try await engine.transcribe(s, mode: chosen, hints: dict.hints, englishConfidence: config.englishConfidence)
                    let hi = r.englishScore.map { String(format: " english=%.3f", $0) } ?? ""
                    print("\((f as NSString).lastPathComponent) [\(r.language.rawValue)\(hi) audio=\(String(format: "%.1f", Double(s.count) / Audio.sampleRate))s took=\(String(format: "%.2f", r.seconds))s]")
                    print("  " + dict.apply(to: Cleanup.light(r.text)))
                } catch { print("\(f): \(error.localizedDescription)"); failed = true }
            }
            engine.shutdown()
            exit(failed ? 1 : 0)
        }
        dispatchMain()
    }
}
