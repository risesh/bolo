import Foundation

public struct Correction: Equatable {
    public let heard: String
    public let word: String
    public init(heard: String, word: String) { self.heard = heard; self.word = word }
}

/// Tracks where dictated text sits inside a text field, so only that part is compared later.
public struct InsertedRegion {
    let prefix: String
    let suffix: String
    public let inserted: String

    /// Nil if the text can't be located exactly once around the cursor.
    public init?(field: String, inserted: String, cursorUTF16: Int?) {
        guard !inserted.isEmpty else { return nil }
        let ns = field as NSString
        let len = (inserted as NSString).length
        var range = NSRange(location: NSNotFound, length: 0)
        if let c = cursorUTF16, c >= len, c <= ns.length {
            let r = NSRange(location: c - len, length: len)
            if ns.substring(with: r) == inserted { range = r }
        }
        if range.location == NSNotFound {
            let first = ns.range(of: inserted)
            guard first.location != NSNotFound,
                  ns.range(of: inserted, options: .backwards).location == first.location else { return nil }
            range = first
        }
        prefix = ns.substring(to: range.location)
        suffix = ns.substring(from: NSMaxRange(range))
        self.inserted = inserted
    }

    /// The current version of the dictated text, or nil if text around it changed.
    public func current(in field: String) -> String? {
        guard field.utf16.count >= prefix.utf16.count + suffix.utf16.count,
              field.hasPrefix(prefix), field.hasSuffix(suffix) else { return nil }
        return String(field.dropFirst(prefix.count).dropLast(suffix.count))
    }
}

public enum CorrectionMatcher {
    /// Finds word-level fixes. Returns nothing when the sentence was rewritten.
    public static func find(original: String, edited: String) -> [Correction] {
        let a = tokens(original), b = tokens(edited)
        guard !a.isEmpty, !b.isEmpty, a.count <= 600, b.count <= 900 else { return [] }
        let hunks = diff(a.map(\.text), b.map(\.text))
        let changed = hunks.reduce(0) { $0 + max($1.old.count, $1.new.count) }
        if hunks.count > 4 || (a.count >= 6 && changed * 2 > a.count) { return [] }

        return hunks.compactMap { h in
            guard (1...4).contains(h.old.count), (1...3).contains(h.new.count) else { return nil }
            let old = a[h.old].map(\.text).joined(separator: " ")
            let new = b[h.new].map(\.text).joined(separator: " ")
            guard new.contains(where: \.isLetter), new.count >= 2, new.count <= 60 else { return nil }
            if old.lowercased() == new.lowercased() {
                // Case-only fix: useful for names, not for sentence-start capitals.
                let start = b[h.new.lowerBound].startsSentence
                let upper = new.dropFirst(start ? 1 : 0).contains(where: \.isUppercase)
                return upper ? Correction(heard: old.lowercased(), word: new) : nil
            }
            guard similarity(old, new) >= 0.4 else { return nil }
            return Correction(heard: old.lowercased(), word: new)
        }
    }

    struct Token { let text: String; let startsSentence: Bool }

    static func tokens(_ s: String) -> [Token] {
        var out: [Token] = []
        var start = true
        for part in s.split(whereSeparator: \.isWhitespace) {
            let t = part.trimmingCharacters(in: CharacterSet.alphanumerics.union(.init(charactersIn: "+#")).inverted)
            if !t.isEmpty { out.append(Token(text: t, startsSentence: start)) }
            start = part.last.map { ".!?".contains($0) } ?? false
        }
        return out
    }

    struct Hunk { let old: Range<Int>; let new: Range<Int> }

    static func diff(_ a: [String], _ b: [String]) -> [Hunk] {
        var t = [[Int]](repeating: [Int](repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in stride(from: a.count - 1, through: 0, by: -1) {
            for j in stride(from: b.count - 1, through: 0, by: -1) {
                t[i][j] = a[i] == b[j] ? t[i + 1][j + 1] + 1 : max(t[i + 1][j], t[i][j + 1])
            }
        }
        var hunks: [Hunk] = []
        var i = 0, j = 0, si = 0, sj = 0
        func flush() { if si < i || sj < j { hunks.append(Hunk(old: si..<i, new: sj..<j)) } }
        while i < a.count && j < b.count {
            if a[i] == b[j] { flush(); i += 1; j += 1; si = i; sj = j }
            else if t[i + 1][j] >= t[i][j + 1] { i += 1 } else { j += 1 }
        }
        i = a.count; j = b.count
        flush()
        return hunks
    }

    /// 1 means identical letters, 0 means nothing in common.
    static func similarity(_ x: String, _ y: String) -> Double {
        let a = Array(x.lowercased().filter { $0.isLetter || $0.isNumber })
        let b = Array(y.lowercased().filter { $0.isLetter || $0.isNumber })
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        var row = Array(0...b.count)
        for i in 1...a.count {
            var diag = row[0]
            row[0] = i
            for j in 1...b.count {
                let cost = diag + (a[i - 1] == b[j - 1] ? 0 : 1)
                diag = row[j]
                row[j] = min(cost, row[j] + 1, row[j - 1] + 1)
            }
        }
        return 1 - Double(row[b.count]) / Double(max(a.count, b.count))
    }
}
