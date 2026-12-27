import Foundation
import BoloCore

enum CLI {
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
                    let r = try await engine.transcribe(s, mode: chosen, hints: dict.hints, hindiThreshold: config.hindiThreshold)
                    let hi = r.hindiProbability.map { String(format: " hindi=%.3f", $0) } ?? ""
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
