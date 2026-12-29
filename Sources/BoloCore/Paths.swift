import Foundation

public enum Paths {
    public static let home = FileManager.default.homeDirectoryForCurrentUser
    public static let configDir = home.appendingPathComponent(".config/bolo")
    public static let config = configDir.appendingPathComponent("config.json")
    public static let dictionary = configDir.appendingPathComponent("dictionary.json")
    public static let models = home.appendingPathComponent("Library/Application Support/Bolo/models")

    static func write(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
