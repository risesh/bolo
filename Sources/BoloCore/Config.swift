import Foundation

public enum LanguageMode: String, Codable, CaseIterable, Sendable { case auto, english, hinglish }
public enum Provider: String, Codable, Sendable { case bolo, wispr }
public enum Hotkey: String, Codable, CaseIterable, Sendable { case fn, rightOption }

/// User settings, stored as readable JSON. Missing keys fall back to defaults.
public struct Config: Codable, Equatable {
    public var hotkey: Hotkey = .fn
    public var language: LanguageMode = .auto
    public var provider: Provider = .bolo
    /// When Bolo should hand back to Wispr Flow. Nil means no pending reset.
    public var returnToWisprAt: Date?
    /// Setup has been shown at least once.
    public var setupSeen = false
    /// The user has picked between Bolo and Wispr Flow while both were available.
    public var providerChosen = false
    public var learnFromEdits = true
    public var aiRewrite = false
    public var aiModel = "gemma3:4b"
    /// How sure Bolo must be that speech is English (0 to 1) before using the English model.
    public var englishConfidence: Float = 0.7

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func get<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            ((try? c.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback
        }
        hotkey = get(.hotkey, hotkey)
        language = get(.language, language)
        provider = get(.provider, provider)
        returnToWisprAt = (try? c.decodeIfPresent(Date.self, forKey: .returnToWisprAt)) ?? nil
        setupSeen = get(.setupSeen, setupSeen)
        providerChosen = get(.providerChosen, providerChosen)
        learnFromEdits = get(.learnFromEdits, learnFromEdits)
        aiRewrite = get(.aiRewrite, aiRewrite)
        aiModel = get(.aiModel, aiModel)
        englishConfidence = get(.englishConfidence, englishConfidence)
    }

    public static func load(from url: URL = Paths.config) -> Config {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: url) else { return Config() }
        return (try? d.decode(Config.self, from: data)) ?? Config()
    }

    public func save(to url: URL = Paths.config) throws {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        try Paths.write(e.encode(self), to: url)
    }
}

public enum WeeklyReset {
    /// The next Wispr Flow weekly reset (Sunday 23:46 UTC) strictly after `date`.
    public static func next(after date: Date) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        return cal.nextDate(
            after: date, matching: DateComponents(hour: 23, minute: 46, second: 0, weekday: 1),
            matchingPolicy: .nextTime)!
    }
}
