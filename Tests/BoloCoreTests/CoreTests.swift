import Foundation
import Testing
@testable import BoloCore

private let everyday: (String) -> Bool = { ["right", "write", "data", "bricks", "cursor", "kal", "any", "one", "anyone", "sequel"].contains($0) }

@Suite struct CleanupTests {
    @Test func removesFillers() {
        #expect(Cleanup.light(" Um, so this is, uh, fine .") == "So this is, fine.")
        #expect(Cleanup.light("Uh, let's go") == "Let's go")
        #expect(Cleanup.light("Is it working?, yes") == "Is it working? yes")
        #expect(Cleanup.light("send it, um.") == "send it.")
        #expect(Cleanup.light("It's fine. Um. Next one.") == "It's fine. Next one.")
    }
    @Test func keepsRealWords() {
        for s in ["The umbrella is under the album.", "Hum kal aayenge, uh-huh.", "Email a.b@c.com at 3.5", "$5,000 (approx) for him", "Use .NET at .5 scale"] {
            #expect(Cleanup.light(s) == s)
        }
    }
    @Test func dropsTags() {
        #expect(Cleanup.light("[BLANK_AUDIO]") == "")
        #expect(Cleanup.light("(music) Hello") == "Hello")
        #expect(Cleanup.light(" ... ") == "")
    }
}

@Suite struct CorrectionTests {
    func fix(_ a: String, _ b: String) -> [Correction] { CorrectionMatcher.find(original: a, edited: b) }

    @Test func findsMisheardWords() {
        #expect(fix("Deploy to cooper netties today.", "Deploy to Kubernetes today.") == [.init(heard: "cooper netties", word: "Kubernetes")])
        #expect(fix("Run the sequel query", "Run the SQL query") == [.init(heard: "sequel", word: "SQL")])
        #expect(fix("push it to github now", "push it to GitHub now") == [.init(heard: "github", word: "GitHub")])
    }
    @Test func ignoresNonCorrections() {
        #expect(fix("This is good.", "This is great.").isEmpty)
        #expect(fix("send it now", "send it now please").isEmpty)
        #expect(fix("send it now", "send it now.").isEmpty)
        #expect(fix("hello there", "Hello there").isEmpty)
        #expect(fix("Let's meet on Monday to talk about it", "Can we move our Monday sync to next week").isEmpty)
        #expect(fix("same", "same").isEmpty)
    }
    @Test func regionTracksOnlyDictatedText() {
        let r = InsertedRegion(field: "Hi. ask cooper now. Bye", inserted: "ask cooper now.", cursorUTF16: 19)
        #expect(r?.current(in: "Hi. ask Kupor now. Bye") == "ask Kupor now.")
        #expect(r?.current(in: "Hey. ask Kupor now. Bye") == nil)
        #expect(r?.current(in: "") == nil)
        #expect(InsertedRegion(field: "ok ok", inserted: "ok", cursorUTF16: nil) == nil)
        #expect(InsertedRegion(field: "ok ok", inserted: "ok", cursorUTF16: 5)?.current(in: "ok OK") == "OK")
        #expect(InsertedRegion(field: "👋🏽 नमस्ते bolo", inserted: "bolo", cursorUTF16: nil)?.current(in: "👋🏽 नमस्ते Bolo") == "Bolo")
    }
}

@Suite struct DictionaryTests {
    @Test func learnsOnThirdCorrection() {
        var d = PersonalDictionary()
        let c = Correction(heard: "cooper netties", word: "Kubernetes")
        #expect(d.record(c, isEverydayWord: everyday) == nil)
        #expect(d.record(c, isEverydayWord: everyday) == nil)
        #expect(d.record(c, isEverydayWord: everyday)?.replace == true)
        #expect(d.candidates.isEmpty)
        #expect(d.record(c, isEverydayWord: everyday) == nil)
        #expect(d.apply(to: "Use Cooper Netties, not cooper.") == "Use Kubernetes, not cooper.")
        #expect(d.hints == ["Kubernetes"])
    }
    @Test func everydayWordsAreNeverSwapped() {
        for c in [Correction(heard: "right", word: "write"), .init(heard: "sequel", word: "SQL"), .init(heard: "kal", word: "Cal"), .init(heard: "any one", word: "anyone")] {
            var d = PersonalDictionary()
            for _ in 0..<3 { _ = d.record(c, isEverydayWord: everyday) }
            #expect(d.entries.count == 1)
            #expect(d.apply(to: "that is \(c.heard) here") == "that is \(c.heard) here")
        }
    }
    @Test func joinsSplitNames() {
        var d = PersonalDictionary()
        for _ in 0..<3 { _ = d.record(.init(heard: "data bricks", word: "Databricks"), isEverydayWord: everyday) }
        #expect(d.apply(to: "open data bricks") == "open Databricks")
    }
    @Test func brokenFileThrowsInsteadOfWiping() throws {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: u) }
        try Data("{ oops".utf8).write(to: u)
        #expect(throws: (any Error).self) { try PersonalDictionary.load(from: u) }
        var d = PersonalDictionary(); d.add(word: "$1 C++"); try d.save(to: u)
        #expect(try PersonalDictionary.load(from: u) == d)
    }
}

@Suite struct ConfigTests {
    @Test func weeklyReset() {
        let f = ISO8601DateFormatter()
        func next(_ s: String) -> String { f.string(from: WeeklyReset.next(after: f.date(from: s)!)) }
        #expect(next("2026-12-27T12:00:00Z") == "2026-12-27T23:46:00Z")
        #expect(next("2026-12-27T23:46:00Z") == "2027-01-03T23:46:00Z")
        #expect(next("2026-12-30T01:00:00Z") == "2027-01-03T23:46:00Z")
    }
    @Test func partialAndBadValuesFallBack() throws {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: u) }
        try Data(#"{"language":"klingon","hotkey":"rightOption"}"#.utf8).write(to: u)
        let c = Config.load(from: u)
        #expect(!c.providerChosen && !c.setupSeen && c.language == .auto && c.hotkey == .rightOption && c.learnFromEdits)
        var d = c; d.returnToWisprAt = Date(timeIntervalSince1970: 1_800_000_000); try d.save(to: u)
        #expect(Config.load(from: u) == d)
    }
}

@Suite struct OtherTests {
    @Test func silenceIsNotSpeech() {
        #expect(!Audio.hasSpeech([Float](repeating: 0.0005, count: 32000)))
        #expect(!Audio.hasSpeech([]))
        #expect(Audio.hasSpeech((0..<32000).map { sin(Float($0) * 0.1) * 0.1 }))
    }
    @Test func prepareTrimsAndLevels() {
        let voice = (0..<16000).map { sin(Float($0) * 0.1) * 0.05 }
        let out = Audio.prepare([Float](repeating: 0, count: 28800) + voice + [Float](repeating: 0, count: 16000))
        #expect(out.count >= 16000 && out.count <= 16000 + 9600)
        #expect(abs(out.max()! - 0.7) < 0.05)
        #expect(Audio.prepare([]).isEmpty)
        #expect(Audio.prepare([Float](repeating: 0, count: 4000)).count == 4000)
    }
    @Test func unsureMeansHinglish() {
        #expect(Engine.pick(english: 0.41, confidence: 0.7) == .hinglish)
        #expect(Engine.pick(english: 0.95, confidence: 0.7) == .english)
    }
    @Test func rewriteRejectsAnswers() {
        let q = "what is the capital of france"
        #expect(Rewriter.accept("What is the capital of France?", original: q) == "What is the capital of France?")
        #expect(Rewriter.accept(String(repeating: "Paris is lovely. ", count: 10), original: q) == nil)
        #expect(Rewriter.accept(" ", original: q) == nil)
    }
    @Test func rewriteFallsBackWithoutOllama() async {
        #expect(await Rewriter.polish("hello there my friend", model: "no-such-model", words: [], timeout: 2) == nil)
    }
}
