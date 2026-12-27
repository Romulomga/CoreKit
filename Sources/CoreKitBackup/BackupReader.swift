import Foundation

/// Why a file that could be read is not a backup this app can restore. Each one asks the person for something different:
/// another file, an app update, another copy of the same file.
public enum BackupReadError: Error, Equatable, Sendable {
    /// Not a zip, or a zip some other app wrote.
    case notABackup

    /// Written by a newer app, in a version this build can't trust itself to read.
    case newerVersion

    /// One of ours, cut short, altered, or larger than the limits.
    case damaged
}

/// How much a backup may hold. A zip says how large its contents are, and a few kilobytes can claim gigabytes.
///
/// The defaults are what the format itself can hold, so nothing `BackupWriter` writes is ever refused; an app that knows
/// its own sizes passes smaller ones.
public struct BackupLimits: Sendable, Equatable {
    public var entries: Int

    /// Everything in the zip, uncompressed.
    public var totalBytes: Int64

    /// One entry read into memory with `BackupReader.data(at:)`.
    public var memoryBytes: Int64

    public init(entries: Int = 65_535, totalBytes: Int64 = 4_294_967_295, memoryBytes: Int64 = 256 * 1024 * 1024) {
        self.entries = entries
        self.totalBytes = totalBytes
        self.memoryBytes = memoryBytes
    }
}

/// A backup file, open for reading. Twin of CoreKit-Android's `BackupReader`.
///
/// It reads a private copy, never the file itself: between the preview and the person's answer, a picked file can lose
/// its access, and one from a cloud folder can leave the phone. `close()` deletes the copy.
///
/// It reads files, so use it off the main actor.
public final class BackupReader: Sendable {
    public let manifest: BackupManifest

    private let zip: ZipReader
    private let limits: BackupLimits
    /// The entries by the path the app gave them.
    private let entries: [String: ZipReader.Entry]

    private init(manifest: BackupManifest, zip: ZipReader, entries: [String: ZipReader.Entry], limits: BackupLimits) {
        self.manifest = manifest
        self.zip = zip
        self.entries = entries
        self.limits = limits
    }

    deinit {
        close()
    }

    /// Opens a file the person picked, or one another app handed over, and checks what it says about itself. The entries
    /// themselves are checked as they are read.
    ///
    /// - Parameters:
    ///   - format: the app's own `BackupManifest.format`.
    ///   - supportedVersion: the newest `BackupManifest.version` this build reads.
    /// - Throws: `BackupReadError` for what is wrong with the backup, and the system's own error when the file couldn't be
    ///   read at all (no longer there, still in the cloud with no connection).
    public static func open(
        _ url: URL,
        format: String,
        supportedVersion: Int,
        limits: BackupLimits = BackupLimits()
    ) throws -> BackupReader {
        let copy = FileManager.default.temporaryDirectory.appending(path: "corekit-backup-\(UUID().uuidString).zip")

        do {
            try copyFile(at: url, to: copy)

            return try read(copy, format: format, supportedVersion: supportedVersion, limits: limits)
        } catch {
            try? FileManager.default.removeItem(at: copy)

            throw error
        }
    }

    /// Every file in the backup, by the path it was written with, manifest aside.
    public var paths: [String] {
        entries.keys.sorted()
    }

    /// An entry's contents, or `nil` when the backup has no such path.
    public func data(at path: String) throws -> Data? {
        guard let entry = entries[path] else { return nil }

        guard entry.size <= limits.memoryBytes else { throw BackupReadError.damaged }

        var data = Data(capacity: Int(entry.size))
        try readingContents { try zip.read(entry) { data.append($0) } }

        return data
    }

    /// Copies an entry to a file, replacing one already there. `false` when the backup has no such path.
    ///
    /// A damaged entry throws and leaves nothing under `destination`, never half a photo.
    @discardableResult
    public func extract(_ path: String, to destination: URL) throws -> Bool {
        guard let entry = entries[path] else { return false }

        let partial = destination.deletingLastPathComponent().appending(path: ".\(UUID().uuidString).partial")
        defer { try? FileManager.default.removeItem(at: partial) }

        guard FileManager.default.createFile(atPath: partial.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }

        let file = try FileHandle(forWritingTo: partial)
        defer { try? file.close() }

        try readingContents { try zip.read(entry) { try file.write(contentsOf: $0) } }

        guard rename(partial.path, destination.path) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }

        return true
    }

    /// Deletes the private copy. Also done when the reader goes away; nothing can be read afterwards.
    public func close() {
        try? FileManager.default.removeItem(at: zip.url)
    }

    // MARK: - Opening

    private static func copyFile(at url: URL, to copy: URL) throws {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }

        var coordinationError: NSError?
        var copyError: (any Error)?

        // Coordinated, so a file that is still in iCloud comes down before it is read.
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { readable in
            do {
                try FileManager.default.copyItem(at: readable, to: copy)
            } catch {
                copyError = error
            }
        }

        if let coordinationError { throw coordinationError }

        if let copyError { throw copyError }
    }

    private static func read(_ copy: URL, format: String, supportedVersion: Int, limits: BackupLimits) throws -> BackupReader {
        let zip: ZipReader

        do {
            zip = try ZipReader(url: copy, maxEntries: limits.entries)
        } catch is ZipError {
            // The directory is the last thing in a zip, so a cut file has none, and only its first entry still says whose
            // it was. "This isn't a backup" would send the owner of a cut one looking for another file.
            throw try ZipReader.firstEntryName(of: copy).map(isManifest) == true ? BackupReadError.damaged : .notABackup
        }

        guard let folder = folder(of: zip) else { throw BackupReadError.notABackup }

        let files = zip.entries.filter { !$0.name.hasSuffix("/") && $0.name.hasPrefix(folder) }
        var entries = Dictionary(files.map { (String($0.name.dropFirst(folder.count)), $0) }, uniquingKeysWith: { first, _ in first })

        guard let manifestEntry = entries.removeValue(forKey: BackupManifest.path) else { throw BackupReadError.notABackup }

        let manifest = try manifest(in: zip, entry: manifestEntry, format: format, supportedVersion: supportedVersion)

        guard entries.keys.allSatisfy(ZipPath.isSafe),
              zip.entries.reduce(0, { $0 + $1.size }) <= limits.totalBytes else {
            throw BackupReadError.damaged
        }

        return BackupReader(manifest: manifest, zip: zip, entries: entries, limits: limits)
    }

    private static func manifest(
        in zip: ZipReader,
        entry: ZipReader.Entry,
        format: String,
        supportedVersion: Int
    ) throws -> BackupManifest {
        /// Just enough to tell "not ours" and "too new" from "damaged".
        struct Header: Decodable {
            var format: String?
            var version: Int?
        }

        // Many zips have a `manifest.json` (a browser extension, a web app): a large one is not ours.
        guard entry.size <= 64 * 1024 else { throw BackupReadError.notABackup }

        var data = Data()

        do {
            try zip.read(entry) { data.append($0) }
        } catch is ZipError {
            throw BackupReadError.damaged
        }

        guard let header = try? JSONDecoder().decode(Header.self, from: data), header.format == format else {
            throw BackupReadError.notABackup
        }

        guard let version = header.version, version >= 1 else { throw BackupReadError.damaged }

        guard version <= supportedVersion else { throw BackupReadError.newerVersion }

        do {
            return try JSONDecoder().decode(BackupManifest.self, from: data)
        } catch {
            throw BackupReadError.damaged
        }
    }

    /// The folder the backup sits in, with its slash: none as we write it, and one when somebody opened the zip (the Files
    /// app does that on a tap) and compressed the folder again. `nil` when there is no manifest where one could be.
    private static func folder(of zip: ZipReader) -> String? {
        let manifests = zip.entries.map(\.name).filter(isManifest)

        if manifests.contains(BackupManifest.path) { return "" }

        guard manifests.count == 1, let name = manifests.first else { return nil }

        return String(name.dropLast(BackupManifest.path.count))
    }

    /// `manifest.json` at the root or one folder down.
    private static func isManifest(_ name: String) -> Bool {
        let parts = name.split(separator: "/", omittingEmptySubsequences: false)

        return parts.last == Substring(BackupManifest.path) && parts.count <= 2
    }

    private func readingContents(_ read: () throws -> Void) throws {
        do {
            try read()
        } catch is ZipError {
            throw BackupReadError.damaged
        }
    }
}
