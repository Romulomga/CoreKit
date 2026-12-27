import Foundation

/// What a backup file says about itself, read before anything else in it.
///
/// The file is a contract with every backup already saved and with the app on the other platform: a field may be added
/// (optional, so older files still decode), never renamed or removed. A change that can't follow that rule raises
/// `version`, and an older app then refuses the file instead of misreading it. Twin of CoreKit-Android's
/// `BackupManifest`.
public struct BackupManifest: Sendable, Equatable {
    /// The app's own name for its files (`acme.backup`): what tells one of its backups from any other zip.
    public var format: String

    /// The version of what the app put inside, starting at 1.
    public var version: Int

    public var createdAt: Date

    /// The app that wrote it ("1.2.0 (34)"): for support, never a reason to refuse a file.
    public var appVersion: String

    /// Where it was written (`ios`, `android`): for support too, because the file reads the same on both.
    public var platform: String

    public init(format: String, version: Int, createdAt: Date, appVersion: String, platform: String = "ios") {
        self.format = format
        self.version = version
        self.createdAt = createdAt
        self.appVersion = appVersion
        self.platform = platform
    }

    /// Always the first entry of the zip, and never compressed: a file cut in transit loses the directory at its end,
    /// and this is what still says whose it was.
    static let path = "manifest.json"
}

// MARK: - JSON

extension BackupManifest: Codable {
    private enum CodingKeys: String, CodingKey {
        case format
        case version
        case createdAt
        case appVersion
        case platform
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let timestamp = try values.decode(String.self, forKey: .createdAt)

        guard let createdAt = Self.date(from: timestamp) else {
            throw DecodingError.dataCorruptedError(forKey: .createdAt, in: values, debugDescription: "not an ISO 8601 instant")
        }

        self.init(
            format: try values.decode(String.self, forKey: .format),
            version: try values.decode(Int.self, forKey: .version),
            createdAt: createdAt,
            appVersion: try values.decode(String.self, forKey: .appVersion),
            platform: try values.decode(String.self, forKey: .platform)
        )
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)

        try values.encode(format, forKey: .format)
        try values.encode(version, forKey: .version)
        try values.encode(createdAt.formatted(Date.ISO8601FormatStyle()), forKey: .createdAt)
        try values.encode(appVersion, forKey: .appVersion)
        try values.encode(platform, forKey: .platform)
    }

    /// With or without fractions of a second: Java's `Instant` prints them whenever they aren't zero.
    private static func date(from timestamp: String) -> Date? {
        (try? Date(timestamp, strategy: Date.ISO8601FormatStyle()))
            ?? (try? Date(timestamp, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]

        return try encoder.encode(self)
    }
}
