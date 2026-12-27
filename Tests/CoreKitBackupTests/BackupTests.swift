import Foundation
import Testing
@testable import CoreKitBackup

/// Serialized: one test counts the private copies the readers leave in the temporary folder.
@Suite(.serialized)
final class BackupTests {
    private let folder: URL
    private let createdAt = Date(timeIntervalSince1970: 1_798_324_800) // 2026-12-26T22:40:00Z

    init() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "corekit-backup-tests-\(UUID().uuidString)")

        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: - Round trip

    @Test func whatIsWrittenComesBackTheSame() throws {
        let photo = try photoFile()
        let backup = folder.appending(path: "Acme.zip")
        let records = Data(#"{"vehicles":["Titan","Gol"]}"#.utf8)

        let skipped = try BackupWriter.write(
            manifest(),
            entries: [.data(records, at: "data.json"), .file(photo, at: "photos/1.jpg"), .data(Data(), at: "empty.json")],
            to: backup
        )

        let reader = try open(backup)
        let extracted = folder.appending(path: "extracted.jpg")

        #expect(skipped.isEmpty)
        #expect(reader.manifest == manifest())
        #expect(reader.paths == ["data.json", "empty.json", "photos/1.jpg"])
        #expect(try reader.data(at: "data.json") == records)
        #expect(try reader.data(at: "empty.json") == Data())
        #expect(try reader.extract("photos/1.jpg", to: extracted))
        #expect(try Data(contentsOf: extracted) == Data(contentsOf: photo))
    }

    /// The file is a real one, written by CoreKit-Android's `BackupWriter`: Java puts the sizes after the contents.
    @Test func aBackupWrittenByTheAndroidTwinReadsTheSame() throws {
        let reader = try open(fixture("from-android.zip"))
        var written = manifest()
        written.platform = "android"

        #expect(reader.manifest == written)
        #expect(reader.paths == ["data.json", "photos/1.jpg"])
        #expect(try reader.data(at: "data.json") == Data(#"{"vehicles":["Titan","Gol"]}"#.utf8))
        #expect(try reader.data(at: "photos/1.jpg") == Data(contentsOf: fixture("photo.jpg")))
    }

    /// The Files app opens a zip on a tap, and the person compresses the folder again: the backup is one folder down, next
    /// to what macOS adds.
    @Test func aBackupCompressedAgainByTheFinderStillReads() throws {
        let reader = try open(fixture("from-finder.zip"))

        #expect(reader.paths == ["data.json", "photos/1.jpg"])
        #expect(try reader.data(at: "data.json") == Data(#"{"vehicles":["Titan","Gol"]}"#.utf8))
        #expect(try reader.data(at: "photos/1.jpg") == Data(contentsOf: fixture("photo.jpg")))
    }

    @Test func aPathTheBackupDoesNotHaveIsNotADamagedBackup() throws {
        let reader = try open(sample())

        #expect(try reader.data(at: "photos/none.jpg") == nil)
        #expect(try !reader.extract("photos/none.jpg", to: folder.appending(path: "none.jpg")))
    }

    // MARK: - Writing

    /// What makes a cut file recognizable: the manifest comes first, in plain text.
    @Test func theManifestIsTheFirstEntryAndIsNotCompressed() throws {
        let bytes = try Data(contentsOf: sample())
        let text = try #require(String(bytes: manifest().encoded(), encoding: .utf8))

        #expect(try ZipReader.firstEntryName(of: sample()) == "manifest.json")
        #expect(bytes.prefix(400).range(of: Data(text.utf8)) != nil)
    }

    /// The shape every saved file has, and the one the Android twin writes.
    @Test func theManifestKeepsItsShape() throws {
        #expect(String(bytes: try manifest().encoded(), encoding: .utf8)
            == #"{"appVersion":"1.0 (1)","createdAt":"2026-12-26T22:40:00Z","format":"acme.backup","platform":"ios","version":1}"#)
    }

    @Test func aFileThatCannotBeReadIsLeftOutAndNamed() throws {
        let backup = folder.appending(path: "Acme.zip")
        let missing = folder.appending(path: "missing.jpg")

        let skipped = try BackupWriter.write(
            manifest(),
            entries: [
                .file(missing, at: "photos/missing.jpg"),
                .file(folder, at: "photos/a-folder.jpg"),
                .file(try photoFile(), at: "photos/1.jpg"),
            ],
            to: backup
        )

        let reader = try open(backup)

        #expect(skipped == ["photos/missing.jpg", "photos/a-folder.jpg"])
        #expect(reader.paths == ["photos/1.jpg"])
        #expect(try reader.data(at: "photos/1.jpg") == Data(contentsOf: photoFile()))
    }

    @Test func aWriteThatFailsLeavesTheOldFileAndNothingElse() throws {
        let backup = folder.appending(path: "Acme.zip")
        try Data("the last good backup".utf8).write(to: backup)

        #expect(throws: ZipError.invalidName("../outside.json")) {
            try BackupWriter.write(manifest(), entries: [.data(Data("{}".utf8), at: "../outside.json")], to: backup)
        }

        #expect(try Data(contentsOf: backup) == Data("the last good backup".utf8))
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["Acme.zip"])
    }

    @Test(arguments: ["data.json", "manifest.json"])
    func aPathGivenTwiceIsRefusedOnTheWayOut(path: String) throws {
        #expect(throws: ZipError.invalidName(path)) {
            try BackupWriter.write(
                manifest(),
                entries: [.data(Data("1".utf8), at: "data.json"), .data(Data("2".utf8), at: path)],
                to: folder.appending(path: "Acme.zip")
            )
        }
    }

    @Test func aNewBackupReplacesTheOneWithTheSameName() throws {
        let backup = try sample()

        try BackupWriter.write(manifest(), entries: [.data(Data("new".utf8), at: "data.json")], to: backup)

        #expect(try open(backup).data(at: "data.json") == Data("new".utf8))
    }

    // MARK: - Files that aren't a backup we can read

    @Test(arguments: ["", "just some text", "PK but not a zip, only long enough to have a header in it"])
    func aFileThatIsNotAZipIsNotABackup(contents: String) throws {
        #expect(try openingError(of: file(Data(contents.utf8))) == .notABackup)
    }

    @Test func aZipFromAnotherAppIsNotABackup() throws {
        #expect(try openingError(of: zip(["notes.txt": Data("hi".utf8)])) == .notABackup)
        // A browser extension has a `manifest.json` too.
        #expect(try openingError(of: zip(["manifest.json": Data(#"{"manifest_version":3,"version":"1.2"}"#.utf8)])) == .notABackup)
        #expect(try openingError(of: zip(["manifest.json": manifest(format: "other.backup").encoded()])) == .notABackup)
        // With a password: nothing in it can be read, and it isn't ours to call damaged.
        #expect(try openingError(of: withPassword(zip(["notes.txt": Data("hi".utf8)]))) == .notABackup)
    }

    /// Read whole before anything is known about the file, so its size is the first thing checked.
    @Test func aHugeManifestIsNotOurs() throws {
        let json = #"{"format":"acme.backup","version":1,"padding":""# + String(repeating: "x", count: 100_000) + #""}"#

        #expect(try openingError(of: zip(["manifest.json": Data(json.utf8)])) == .notABackup)
    }

    @Test func aBackupFromANewerAppSaysSo() throws {
        #expect(try openingError(of: zip(["manifest.json": manifest(version: 2).encoded()])) == .newerVersion)
        #expect(try open(zip(["manifest.json": manifest(version: 2).encoded()]), supportedVersion: 2).manifest.version == 2)
    }

    @Test func aBackupOfOursWithAManifestWeCannotReadIsDamaged() throws {
        #expect(try openingError(of: zip(["manifest.json": Data(#"{"format":"acme.backup","version":1}"#.utf8)])) == .damaged)
        #expect(try openingError(of: zip(["manifest.json": manifest(version: 0).encoded()])) == .damaged)
    }

    /// At any point after its name: with the directory gone, it is still ours.
    @Test(arguments: [0.05, 0.5, 0.95, 0.9999])
    func aBackupCutInTransitIsDamagedNotSomeOtherFile(kept: Double) throws {
        let whole = try Data(contentsOf: sample(photoSize: 20_000))

        #expect(try openingError(of: file(whole.prefix(Int(Double(whole.count) * kept)))) == .damaged)
    }

    @Test func aFileThatIsNotThereIsTheSystemsErrorNotABackupError() {
        let error = #expect(throws: (any Error).self) { try open(folder.appending(path: "gone.zip")) }

        #expect(error is BackupReadError == false)
    }

    // MARK: - Contents that can't be trusted

    @Test func aDamagedPhotoIsReportedAndLeavesNoFileBehind() throws {
        let photo = try Data(contentsOf: photoFile())
        var bytes = try Data(contentsOf: sample())
        let position = try #require(bytes.range(of: photo)?.lowerBound) + 1_000
        bytes[position] ^= 0xFF

        let reader = try open(file(bytes))
        let destination = folder.appending(path: "photo.jpg")

        #expect(throws: BackupReadError.damaged) { try reader.extract("photos/1.jpg", to: destination) }
        #expect(throws: BackupReadError.damaged) { try reader.data(at: "photos/1.jpg") }
        #expect(!FileManager.default.fileExists(atPath: destination.path))
        #expect(try reader.data(at: "data.json") != nil)
    }

    @Test(arguments: ["../evil.json", "/etc/evil.json", "photos/../../evil.json", "photos//evil.json", #"photos\evil.json"#])
    func aNameThatLeavesTheFolderIsDamaged(name: String) throws {
        #expect(!ZipPath.isSafe(name))
        #expect(try openingError(of: tampered(replacing: "photos/safe-name-here.json", with: name)) == .damaged)
    }

    @Test func twoEntriesUnderOneNameAreDamaged() throws {
        let contents = ["manifest.json": try manifest().encoded(), "a.json": Data("1".utf8), "b.json": Data("2".utf8)]

        #expect(try openingError(of: tampered(contents, replacing: "b.json", with: "a.json")) == .damaged)
    }

    /// A few kilobytes that claim to be 100 bytes and inflate to ten million.
    @Test func anEntryLargerThanItSaysStopsAtWhatItSaid() throws {
        let url = try zip(["manifest.json": manifest().encoded(), "bomb.json": Data(count: 10_000_000)])
        var bytes = try Data(contentsOf: url)
        let entry = try #require(bytes.range(of: Data("bomb.json".utf8), options: .backwards)?.lowerBound) - 46
        bytes.replaceSubrange(entry + 24..<entry + 28, with: [100, 0, 0, 0])

        let reader = try ZipReader(url: file(bytes))
        var received = 0

        #expect(throws: ZipError.corrupt) {
            try reader.read(#require(reader.entries.first { $0.name == "bomb.json" })) { received += $0.count }
        }
        #expect(received == 0)
    }

    @Test func aBackupPastTheLimitsIsRefused() throws {
        let backup = try sample()

        #expect(try openingError(of: backup, limits: BackupLimits(entries: 2)) == .damaged)
        #expect(try openingError(of: backup, limits: BackupLimits(totalBytes: 2_000)) == .damaged)

        let reader = try open(backup, limits: BackupLimits(memoryBytes: 1_000))

        #expect(throws: BackupReadError.damaged) { try reader.data(at: "photos/1.jpg") }
        #expect(try reader.extract("photos/1.jpg", to: folder.appending(path: "photo.jpg")))
    }

    /// Whatever the writer can write, the reader opens with nothing passed: a limit below that would export backups nobody
    /// can restore.
    @Test func theDefaultLimitsAreWhatTheFormatHolds() {
        #expect(BackupLimits() == BackupLimits(entries: Int(UInt16.max), totalBytes: Int64(UInt32.max), memoryBytes: 268_435_456))
    }

    // MARK: - The private copy

    @Test func theReaderOutlivesTheFileItWasOpenedFrom() throws {
        let backup = try sample()
        let reader = try open(backup)

        try FileManager.default.removeItem(at: backup)

        #expect(try reader.data(at: "photos/1.jpg") == Data(contentsOf: photoFile()))

        reader.close()

        #expect(throws: (any Error).self) { try reader.data(at: "photos/1.jpg") }
    }

    @Test func noCopyIsLeftBehind() throws {
        let before = try privateCopies()

        _ = try? open(file(Data("not a zip".utf8)))
        _ = try open(sample()).manifest

        #expect(try privateCopies() == before)
    }

    // MARK: - Names and dates

    /// 22:30 in São Paulo is already tomorrow in GMT.
    @Test func theFileNameHasTheDayOfThePersonNotOfGreenwich() throws {
        let evening = try Date("2026-12-27T01:30:00Z", strategy: .iso8601)
        let saoPaulo = try #require(TimeZone(identifier: "America/Sao_Paulo"))

        #expect(BackupFileName.make(prefix: "Acme", createdAt: evening, timeZone: saoPaulo) == "Acme 2026-12-26.zip")
        #expect(BackupFileName.make(prefix: "A/B", createdAt: evening, timeZone: .gmt, fileExtension: "acme") == "A-B 2026-12-27.acme")
    }

    /// Java prints the fraction of an `Instant` whenever it isn't zero.
    @Test func aDateWithAFractionOfASecondReads() throws {
        let json = #"{"appVersion":"1","createdAt":"2026-12-26T22:40:00.500Z","format":"acme.backup","platform":"android","version":1}"#
        let manifest = try JSONDecoder().decode(BackupManifest.self, from: Data(json.utf8))

        #expect(manifest.createdAt == createdAt.addingTimeInterval(0.5))
        #expect(manifest.platform == "android")
    }

    // MARK: - Help

    private func manifest(format: String = "acme.backup", version: Int = 1) -> BackupManifest {
        BackupManifest(format: format, version: version, createdAt: createdAt, appVersion: "1.0 (1)")
    }

    private func open(_ url: URL, supportedVersion: Int = 1, limits: BackupLimits = BackupLimits()) throws -> BackupReader {
        try BackupReader.open(url, format: "acme.backup", supportedVersion: supportedVersion, limits: limits)
    }

    private func openingError(of url: URL, limits: BackupLimits = BackupLimits()) throws -> BackupReadError? {
        do {
            _ = try open(url, limits: limits)
            return nil
        } catch let error as BackupReadError {
            return error
        }
    }

    private func sample(photoSize: Int = 3_000) throws -> URL {
        let backup = folder.appending(path: "Sample.zip")

        try BackupWriter.write(
            manifest(),
            entries: [.data(Data(#"{"vehicles":[]}"#.utf8), at: "data.json"), .file(try photoFile(size: photoSize), at: "photos/1.jpg")],
            to: backup
        )

        return backup
    }

    /// Bytes that don't repeat, so a search finds the one place they are.
    private func photoFile(size: Int = 3_000) throws -> URL {
        let url = folder.appending(path: "photo-\(size)")
        var generator = SystemRandomNumberGenerator()

        if !FileManager.default.fileExists(atPath: url.path) {
            try Data((0..<size).map { _ in UInt8.random(in: .min ... .max, using: &generator) }).write(to: url)
        }

        return url
    }

    private func file(_ data: Data) throws -> URL {
        let url = folder.appending(path: UUID().uuidString)
        try data.write(to: url)

        return url
    }

    /// Any zip at all, the manifest first when it has one.
    private func zip(_ contents: [String: Data]) throws -> URL {
        let url = folder.appending(path: UUID().uuidString)
        let zip = try ZipWriter(url: url, date: createdAt)

        for name in contents.keys.sorted(by: { $0 == "manifest.json" || $1 != "manifest.json" && $0 < $1 }) {
            try zip.add(contents[name] ?? Data(), named: name, isCompressed: true)
        }

        try zip.finish()

        return url
    }

    /// The writer refuses these names, so they go in by changing the bytes of a finished zip: the same length, padded in a
    /// part of the name that doesn't matter.
    private func tampered(_ contents: [String: Data]? = nil, replacing name: String, with other: String) throws -> URL {
        let contents = try contents ?? ["manifest.json": manifest().encoded(), name: Data("{}".utf8)]
        var bytes = try Data(contentsOf: zip(contents))
        let padded = other + String(repeating: "x", count: name.utf8.count - other.utf8.count)

        while let range = bytes.range(of: Data(name.utf8)) { bytes.replaceSubrange(range, with: Data(padded.utf8)) }

        return try file(bytes)
    }

    /// The bit that says an entry is encrypted, set in the directory.
    private func withPassword(_ url: URL) throws -> URL {
        var bytes = try Data(contentsOf: url)
        let entry = try #require(bytes.range(of: Data([0x50, 0x4b, 0x01, 0x02]))?.lowerBound)
        bytes[entry + 8] |= 1

        return try file(bytes)
    }

    private func fixture(_ name: String) throws -> URL {
        try #require(Bundle.module.resourceURL).appending(path: "Fixtures/\(name)")
    }

    private func privateCopies() throws -> Set<String> {
        Set(try FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path)
            .filter { $0.hasPrefix("corekit-backup-") && $0.hasSuffix(".zip") })
    }
}
