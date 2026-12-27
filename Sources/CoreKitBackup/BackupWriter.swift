import Foundation

/// One thing that goes into a backup, and where in the zip it goes (`data.json`, `photos/<id>.jpg`).
public struct BackupEntry: Sendable {
    enum Source: Sendable {
        case data(Data)

        case file(URL)
    }

    public let path: String

    let source: Source

    /// What the app has in memory, such as its records as JSON. Compressed.
    public static func data(_ data: Data, at path: String) -> BackupEntry {
        BackupEntry(path: path, source: .data(data))
    }

    /// A file on disk, such as a photo. Copied in pieces and stored as it is: a JPEG doesn't get any smaller.
    public static func file(_ url: URL, at path: String) -> BackupEntry {
        BackupEntry(path: path, source: .file(url))
    }
}

/// Writes a backup: one plain zip the person keeps wherever they like, and that any computer opens. Twin of
/// CoreKit-Android's `BackupWriter`; each one reads what the other writes.
///
/// It reads and writes files, so call it off the main actor.
public enum BackupWriter {
    /// Writes the backup to `destination`, replacing a file already there.
    ///
    /// The file is built next to `destination` and only takes its name once it is whole: an export that dies half way (a
    /// full disk, the app closed) never leaves something that looks like a backup and can't be restored.
    ///
    /// - Returns: the paths left out because their file couldn't be read. One missing photo must not cost the person the
    ///   backup of everything else, but the app has to be able to say it.
    @discardableResult
    public static func write(_ manifest: BackupManifest, entries: [BackupEntry], to destination: URL) throws -> [String] {
        let partial = destination.deletingLastPathComponent().appending(path: ".\(UUID().uuidString).partial")

        // Gone already when the write succeeded: the rename took it.
        defer { try? FileManager.default.removeItem(at: partial) }

        let zip = try ZipWriter(url: partial, date: manifest.createdAt)
        var skipped: [String] = []

        try zip.add(manifest.encoded(), named: BackupManifest.path, isCompressed: false)

        for entry in entries {
            switch entry.source {
            case .data(let data):
                try zip.add(data, named: entry.path, isCompressed: true)

            case .file(let url):
                if try !zip.addFile(at: url, named: entry.path) { skipped.append(entry.path) }
            }
        }

        try zip.finish()

        // POSIX rename replaces an existing file in one step; `FileManager.moveItem` refuses it.
        guard rename(partial.path, destination.path) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }

        return skipped
    }
}
