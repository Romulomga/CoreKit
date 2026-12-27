import Foundation

/// The name a backup is saved under: "Acme 2026-12-26.zip". The day comes last, so the files of one app sort by date in
/// a folder.
public enum BackupFileName {
    /// - Parameters:
    ///   - prefix: the app's name, in the language of the phone.
    ///   - timeZone: whose day it is. The ISO 8601 style defaults to GMT, already tomorrow for a Brazilian evening.
    ///   - fileExtension: for an app that declares its own document type; the contents are a zip either way.
    public static func make(
        prefix: String,
        createdAt: Date,
        timeZone: TimeZone = .current,
        fileExtension: String = "zip"
    ) -> String {
        let day = createdAt.formatted(Date.ISO8601FormatStyle(timeZone: timeZone).year().month().day())
        // A slash would turn the name into a folder.
        let name = prefix.replacing("/", with: "-")

        return "\(name) \(day).\(fileExtension)"
    }
}
