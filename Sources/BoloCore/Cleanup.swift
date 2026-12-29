import Foundation

public enum Cleanup {
    /// Removes filler sounds and non-speech tags, and tidies spacing. Never rewords.
    public static func light(_ raw: String) -> String {
        var s = raw
        s = sub(s, #"\[[A-Za-z_ ]+\]|\((?i:music|silence|applause|laughter|laughs|coughs|sighs|inaudible|blank audio)\)|[♪♫]+"#, " ")
        s = sub(s, #"(?i)(?<![\p{L}\p{N}'’-])(?:u+m+|u+h+m*|e+rm+)(?![\p{L}\p{N}'’-])[,…]*"#, " ")
        s = sub(s, #"\s+"#, " ")
        s = sub(s, #"([.!?])(?:\s+[.,](?=\s|$))+"#, "$1")
        s = sub(s, #"\s+([,.!?;:])(?![\p{L}\p{N}])"#, "$1")
        s = sub(s, #",(?:\s*,)+"#, ",")
        s = sub(s, #",\s*([.!?])"#, "$1")
        s = sub(s, #"([.!?]),(?=\s|$)"#, "$1")
        s = sub(s, #"^[\s,.;:]+(?=[\p{L}\p{N}])"#, "")
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if !s.contains(where: { $0.isLetter || $0.isNumber }) { return "" }
        // Removing a leading filler can leave a lowercase start; only fix that case.
        if let r = raw.trimmingCharacters(in: .whitespacesAndNewlines).first, r.isUppercase,
           let f = s.first, f.isLowercase {
            s = f.uppercased() + s.dropFirst()
        }
        return s
    }

    static func sub(_ s: String, _ pattern: String, _ template: String) -> String {
        s.replacingOccurrences(of: pattern, with: template, options: .regularExpression)
    }
}
