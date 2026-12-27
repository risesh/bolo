import Foundation

/// Words the user has taught Bolo. Plain JSON so it can be edited by hand.
public struct PersonalDictionary: Codable, Equatable {
    public struct Entry: Codable, Equatable {
        /// The correct spelling, given to the speech model as a hint.
        public var word: String
        /// What the model tends to write instead.
        public var heard: String?
        /// Whether `heard` is always swapped for `word`.
        public var replace: Bool
        public init(word: String, heard: String? = nil, replace: Bool = false) {
            self.word = word; self.heard = heard; self.replace = replace
        }
    }
    public struct Candidate: Codable, Equatable {
        public var heard: String
        public var word: String
        public var count: Int
    }

    public static let threshold = 3
    public var entries: [Entry] = []
    public var candidates: [Candidate] = []

    public init() {}

    /// Counts a correction. Returns the new entry when it reaches the threshold.
    public mutating func record(_ c: Correction, isEverydayWord: (String) -> Bool) -> Entry? {
        if entries.contains(where: { $0.heard == c.heard && $0.word == c.word }) { return nil }
        let i = candidates.firstIndex { $0.heard == c.heard && $0.word == c.word } ?? {
            candidates.append(Candidate(heard: c.heard, word: c.word, count: 0))
            return candidates.count - 1
        }()
        candidates[i].count += 1
        guard candidates[i].count >= Self.threshold else {
            if candidates.count > 500 { candidates.removeFirst(candidates.count - 500) }
            return nil
        }
        candidates.remove(at: i)
        let entry = Entry(word: c.word, heard: c.heard,
                          replace: Self.safeToReplace(c, isEverydayWord: isEverydayWord))
        // A newer correction for the same misheard text wins.
        entries.removeAll { $0.heard == c.heard }
        entries.append(entry)
        return entry
    }

    static func safeToReplace(_ c: Correction, isEverydayWord: (String) -> Bool) -> Bool {
        let heard = c.heard.split(separator: " ").map(String.init)
        if heard.count == 1 { return !isEverydayWord(c.heard) }
        return !c.word.split(separator: " ").allSatisfy { isEverydayWord(String($0).lowercased()) && $0 == $0.lowercased() }
    }

    public mutating func add(word: String) {
        let w = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !w.isEmpty, !entries.contains(where: { $0.word == w }) else { return }
        entries.append(Entry(word: w))
    }

    public mutating func remove(_ entry: Entry) { entries.removeAll { $0 == entry } }

    /// Newest words first, capped so the hint stays well inside the model's limit.
    public var hints: [String] {
        var seen = Set<String>()
        return Array(entries.reversed().map(\.word).filter { seen.insert($0).inserted }.prefix(40))
    }

    public func apply(to text: String) -> String {
        var s = text
        let swaps = entries.filter { $0.replace && !($0.heard ?? "").isEmpty }
            .sorted { $0.heard!.count > $1.heard!.count }
        for e in swaps {
            let words = e.heard!.split(separator: " ").map { NSRegularExpression.escapedPattern(for: String($0)) }
            let pattern = "(?i)(?<![\\p{L}\\p{N}])" + words.joined(separator: "[\\s-]+") + "(?![\\p{L}\\p{N}])"
            s = Cleanup.sub(s, pattern, NSRegularExpression.escapedTemplate(for: e.word))
        }
        return s
    }

    /// Throws on a malformed file so a hand-edit mistake never wipes the user's words.
    public static func load(from url: URL = Paths.dictionary) throws -> PersonalDictionary {
        guard FileManager.default.fileExists(atPath: url.path) else { return PersonalDictionary() }
        return try JSONDecoder().decode(PersonalDictionary.self, from: Data(contentsOf: url))
    }

    public func save(to url: URL = Paths.dictionary) throws {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try Paths.write(e.encode(self), to: url)
    }
}
