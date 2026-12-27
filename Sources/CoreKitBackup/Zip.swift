import Compression
import Foundation
import zlib

// The part of the ZIP format a backup needs, and nothing more. iOS makes a zip of a folder (`NSFileCoordinator`) but has
// no public way to read one, and a dependency for this would be downloaded by every app that resolves the package.
// Reading follows the directory at the end of the file, as the format asks, so it also reads what Java's
// `ZipOutputStream`, the Finder and the `zip` command write. 32-bit only: up to 4 GB and 65,535 entries.

enum ZipError: Error, Equatable {
    /// No directory at the end: not a zip, or one that was cut.
    case noDirectory

    /// What the file says about itself doesn't hold: a range outside it, a checksum that doesn't match, two entries with
    /// one name, encryption, a compression we don't read.
    case corrupt

    /// Past what a 32-bit zip can address.
    case tooLarge

    /// A name that could land outside the folder it is extracted to, or that is already in the zip.
    case invalidName(String)
}

enum ZipMethod: UInt16, Sendable {
    case stored = 0

    case deflated = 8
}

enum ZipPath {
    /// Whether a name stays inside the folder it is extracted to: relative, with no way up and no empty part.
    static func isSafe(_ name: String) -> Bool {
        !name.isEmpty
            && !name.contains("\\")
            && !name.contains("\0")
            && name.split(separator: "/", omittingEmptySubsequences: false).allSatisfy { !["", ".", ".."].contains($0) }
    }
}

private enum Signature {
    static let localHeader: UInt32 = 0x0403_4b50
    static let directoryEntry: UInt32 = 0x0201_4b50
    static let endOfDirectory: UInt32 = 0x0605_4b50
}

private let localHeaderLength = 30
private let directoryEntryLength = 46
private let endOfDirectoryLength = 22
private let chunkLength = 256 * 1024

// MARK: - Writing

/// Writes entries one after the other and the directory at the end.
final class ZipWriter {
    private struct Record {
        let name: Data
        let method: ZipMethod
        let checksum: UInt32
        let compressedSize: UInt32
        let size: UInt32
        let offset: UInt32
    }

    private let handle: FileHandle
    private let timestamp: DOSTimestamp
    private var records: [Record] = []
    private var names: Set<String> = []
    private var offset: UInt64 = 0

    init(url: URL, date: Date, timeZone: TimeZone = .current) throws {
        guard FileManager.default.createFile(atPath: url.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }

        handle = try FileHandle(forWritingTo: url)
        timestamp = DOSTimestamp(date, timeZone: timeZone)
    }

    deinit {
        try? handle.close()
    }

    func add(_ data: Data, named name: String, isCompressed: Bool) throws {
        try claim(name)

        // An empty input has nothing to deflate, and Foundation refuses it.
        let method: ZipMethod = isCompressed && !data.isEmpty ? .deflated : .stored
        let contents = method == .deflated ? try (data as NSData).compressed(using: .zlib) as Data : data
        var checksum = ZipChecksum()
        checksum.update(data)

        let record = Record(
            name: Data(name.utf8),
            method: method,
            checksum: checksum.value,
            compressedSize: try size32(UInt64(contents.count)),
            size: try size32(UInt64(data.count)),
            offset: try size32(offset)
        )

        try write(localHeader(record))
        try write(contents)
        records.append(record)
    }

    /// `false` when the file can't be read to its end: the zip goes back to how it was, without the entry.
    func addFile(at url: URL, named name: String) throws -> Bool {
        try claim(name)

        guard let source = try? FileHandle(forReadingFrom: url) else { return false }

        defer { try? source.close() }

        let start = offset
        let header = Record(name: Data(name.utf8), method: .stored, checksum: 0, compressedSize: 0, size: 0, offset: try size32(start))
        var checksum = ZipChecksum()
        var size: UInt64 = 0

        // The checksum and the size come before the contents and are only known after them: written twice.
        try write(localHeader(header))

        while true {
            // Drained on every turn: `FileHandle` hands out autoreleased data, and a phone full of photos would keep all of
            // it in memory until the end.
            let chunk: Data? = autoreleasepool { try? source.read(upToCount: chunkLength) ?? Data() }

            guard let chunk else {
                try rewind(to: start)
                return false
            }

            if chunk.isEmpty { break }

            checksum.update(chunk)
            size += UInt64(chunk.count)
            try write(chunk)
        }

        let record = Record(
            name: header.name,
            method: .stored,
            checksum: checksum.value,
            compressedSize: try size32(size),
            size: try size32(size),
            offset: header.offset
        )

        try handle.seek(toOffset: start)
        try handle.write(contentsOf: localHeader(record))
        try handle.seek(toOffset: offset)
        records.append(record)

        return true
    }

    func finish() throws {
        let start = offset

        for record in records {
            try write(directoryEntry(record))
        }

        guard let count = UInt16(exactly: records.count), count < .max else { throw ZipError.tooLarge }

        var end = Data(capacity: endOfDirectoryLength)
        end.append(littleEndian: Signature.endOfDirectory)
        end.append(littleEndian: UInt16(0)) // this disk
        end.append(littleEndian: UInt16(0)) // the directory's disk
        end.append(littleEndian: count)
        end.append(littleEndian: count)
        end.append(littleEndian: try size32(offset - start))
        end.append(littleEndian: try size32(start))
        end.append(littleEndian: UInt16(0)) // comment

        try write(end)
        try handle.synchronize()
        try handle.close()
    }

    private func claim(_ name: String) throws {
        guard ZipPath.isSafe(name), name.utf8.count < UInt16.max, names.insert(name).inserted else {
            throw ZipError.invalidName(name)
        }
    }

    private func write(_ data: Data) throws {
        try handle.write(contentsOf: data)
        offset += UInt64(data.count)
    }

    private func rewind(to start: UInt64) throws {
        try handle.truncate(atOffset: start)
        try handle.seek(toOffset: start)
        offset = start
    }

    /// The largest value is taken: in a zip it means "look in the 64-bit record".
    private func size32(_ value: UInt64) throws -> UInt32 {
        guard let value = UInt32(exactly: value), value < .max else { throw ZipError.tooLarge }

        return value
    }

    private func localHeader(_ record: Record) -> Data {
        var header = Data(capacity: localHeaderLength + record.name.count)
        header.append(littleEndian: Signature.localHeader)
        appendCommonFields(of: record, to: &header)
        header.append(littleEndian: UInt16(0)) // extra field
        header.append(record.name)

        return header
    }

    private func directoryEntry(_ record: Record) -> Data {
        var entry = Data(capacity: directoryEntryLength + record.name.count)
        entry.append(littleEndian: Signature.directoryEntry)
        entry.append(littleEndian: UInt16(0x031E)) // made on Unix, so the permissions below count
        appendCommonFields(of: record, to: &entry)
        entry.append(littleEndian: UInt16(0)) // extra field
        entry.append(littleEndian: UInt16(0)) // comment
        entry.append(littleEndian: UInt16(0)) // disk
        entry.append(littleEndian: UInt16(0)) // internal attributes
        entry.append(littleEndian: UInt32(0o100644) << 16) // a regular file its owner can write
        entry.append(littleEndian: record.offset)
        entry.append(record.name)

        return entry
    }

    private func appendCommonFields(of record: Record, to data: inout Data) {
        data.append(littleEndian: UInt16(20)) // version needed: 2.0, for deflate
        data.append(littleEndian: UInt16(1 << 11)) // names in UTF-8
        data.append(littleEndian: record.method.rawValue)
        data.append(littleEndian: timestamp.time)
        data.append(littleEndian: timestamp.date)
        data.append(littleEndian: record.checksum)
        data.append(littleEndian: record.compressedSize)
        data.append(littleEndian: record.size)
        data.append(littleEndian: UInt16(record.name.count))
    }
}

// MARK: - Reading

/// The entries of a zip, from its directory, and the contents of each one on demand.
struct ZipReader: Sendable {
    struct Entry: Sendable {
        let name: String
        let method: ZipMethod
        let checksum: UInt32
        let compressedSize: Int64
        let size: Int64
        let offset: UInt64
    }

    let url: URL
    let entries: [Entry]

    /// Where the directory starts: no entry's contents may reach it.
    private let directoryOffset: UInt64

    init(url: URL, maxEntries: Int = .max) throws {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        let end = try Self.endOfDirectory(in: handle)

        guard end.count <= maxEntries else { throw ZipError.corrupt }

        try handle.seek(toOffset: end.offset)

        var directory = ByteCursor(try handle.readExactly(Int(end.size)))
        var entries: [Entry] = []
        var names: Set<String> = []

        for _ in 0..<end.count {
            let entry = try Self.directoryEntry(&directory)

            // Two entries under one name: what is checked could be one and what is extracted, the other.
            guard names.insert(entry.name).inserted else { throw ZipError.corrupt }

            entries.append(entry)
        }

        self.url = url
        self.entries = entries
        directoryOffset = end.offset
    }

    /// Hands the entry's contents to `sink` in pieces. Throws `ZipError.corrupt` if they aren't exactly what the directory
    /// says, so what `sink` received only counts when this returns.
    func read(_ entry: Entry, sink: (Data) throws -> Void) throws {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        try handle.seek(toOffset: entry.offset)

        var header = ByteCursor(try handle.readExactly(localHeaderLength))
        guard try header.uint32() == Signature.localHeader else { throw ZipError.corrupt }

        // The sizes here can be zero (Java writes them after the contents); only the directory's count.
        try header.skip(22)
        let start = entry.offset + UInt64(localHeaderLength) + UInt64(try header.uint16()) + UInt64(try header.uint16())

        guard start + UInt64(entry.compressedSize) <= directoryOffset else { throw ZipError.corrupt }

        try handle.seek(toOffset: start)

        var remaining = Int(entry.compressedSize)
        var checksum = ZipChecksum()
        var received: Int64 = 0

        func nextChunk() throws -> Data? {
            guard remaining > 0 else { return nil }

            let chunk = try autoreleasepool { try handle.readExactly(min(remaining, chunkLength)) }
            remaining -= chunk.count

            return chunk
        }

        func deliver(_ chunk: Data) throws {
            received += Int64(chunk.count)

            // Stops at the declared size instead of inflating whatever the file has: a few bytes can become gigabytes.
            guard received <= entry.size else { throw ZipError.corrupt }

            checksum.update(chunk)
            try sink(chunk)
        }

        switch entry.method {
        case .stored:
            while let chunk = try nextChunk() { try deliver(chunk) }

        case .deflated:
            try inflate(nextChunk, into: deliver)
        }

        guard received == entry.size, checksum.value == entry.checksum else { throw ZipError.corrupt }
    }

    /// The name of the first entry, read from the start of the file: all that is left to go by when the directory at the
    /// end is missing.
    static func firstEntryName(of url: URL) throws -> String? {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        do {
            var header = ByteCursor(try handle.readExactly(localHeaderLength))
            guard try header.uint32() == Signature.localHeader else { return nil }

            try header.skip(22)

            return String(bytes: try handle.readExactly(Int(try header.uint16())), encoding: .utf8)
        } catch is ZipError {
            return nil
        }
    }

    private func inflate(_ nextChunk: @escaping () throws -> Data?, into deliver: (Data) throws -> Void) throws {
        do {
            // Apple's "zlib" is the bare DEFLATE stream, with no zlib header: what a zip holds.
            let filter = try InputFilter(.decompress, using: .zlib, bufferCapacity: chunkLength) { _ in try nextChunk() }

            while let chunk = try filter.readData(ofLength: chunkLength), !chunk.isEmpty { try deliver(chunk) }
        } catch is FilterError {
            throw ZipError.corrupt
        }
    }

    private static func endOfDirectory(in handle: FileHandle) throws -> (offset: UInt64, size: UInt64, count: Int) {
        let length = try handle.seekToEnd()
        let tailLength = min(length, UInt64(endOfDirectoryLength + Int(UInt16.max)))

        try handle.seek(toOffset: length - tailLength)

        let tail = [UInt8](try handle.readExactly(Int(tailLength)))

        // From the end: the record is the last thing in the file, followed only by the comment whose length it gives.
        let position = stride(from: tail.count - endOfDirectoryLength, through: 0, by: -1).first { start in
            tail[start] == 0x50 && tail[start + 1] == 0x4b && tail[start + 2] == 0x05 && tail[start + 3] == 0x06
                && Int(tail[start + 20]) | Int(tail[start + 21]) << 8 == tail.count - start - endOfDirectoryLength
        }

        guard let position else { throw ZipError.noDirectory }

        var record = ByteCursor(Data(tail[position...]))
        try record.skip(4)

        let disks = (try record.uint16(), try record.uint16())
        let counts = (try record.uint16(), try record.uint16())
        let size = UInt64(try record.uint32())
        let offset = UInt64(try record.uint32())

        // The largest values send the reader to the 64-bit record, which no backup of ours has.
        guard disks == (0, 0), counts.0 == counts.1, counts.0 < .max,
              offset + size == length - tailLength + UInt64(position) else {
            throw ZipError.corrupt
        }

        return (offset, size, Int(counts.0))
    }

    private static func directoryEntry(_ directory: inout ByteCursor) throws -> Entry {
        guard try directory.uint32() == Signature.directoryEntry else { throw ZipError.corrupt }

        try directory.skip(4)

        let flags = try directory.uint16()
        let method = ZipMethod(rawValue: try directory.uint16())
        try directory.skip(4)

        let checksum = try directory.uint32()
        let compressedSize = Int64(try directory.uint32())
        let size = Int64(try directory.uint32())
        let nameLength = Int(try directory.uint16())
        let trailingLength = Int(try directory.uint16()) + Int(try directory.uint16())
        try directory.skip(8)

        let offset = UInt64(try directory.uint32())
        let nameBytes = try directory.bytes(nameLength)
        try directory.skip(trailingLength)

        guard let method, flags & 1 == 0, method == .deflated || compressedSize == size,
              let name = String(bytes: nameBytes, encoding: .utf8) ?? String(bytes: nameBytes, encoding: .isoLatin1) else {
            throw ZipError.corrupt
        }

        return Entry(name: name, method: method, checksum: checksum, compressedSize: compressedSize, size: size, offset: offset)
    }
}

// MARK: - Pieces

/// The CRC-32 of a zip entry.
struct ZipChecksum {
    private(set) var value: UInt32 = 0

    mutating func update(_ data: Data) {
        // zlib restarts the sum when it gets no bytes.
        guard !data.isEmpty else { return }

        let current = UInt(value)

        value = data.withUnsafeBytes { bytes in
            UInt32(truncatingIfNeeded: zlib.crc32(current, bytes.bindMemory(to: Bytef.self).baseAddress, uInt(bytes.count)))
        }
    }
}

/// The date of an entry, for whoever opens the zip on a computer: local time, from 1980, in steps of two seconds.
private struct DOSTimestamp {
    let time: UInt16
    let date: UInt16

    init(_ instant: Date, timeZone: TimeZone) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone

        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: instant)
        let year = min(max(parts.year ?? 1980, 1980), 2107) - 1980

        date = UInt16(year << 9 | (parts.month ?? 1) << 5 | (parts.day ?? 1))
        time = UInt16((parts.hour ?? 0) << 11 | (parts.minute ?? 0) << 5 | (parts.second ?? 0) / 2)
    }
}

/// Reads little-endian numbers in order and throws instead of running past the end.
private struct ByteCursor {
    private let bytes: Data
    private var position: Data.Index

    init(_ bytes: Data) {
        self.bytes = bytes
        position = bytes.startIndex
    }

    mutating func bytes(_ count: Int) throws -> Data {
        guard count <= bytes.endIndex - position else { throw ZipError.corrupt }

        defer { position += count }

        return bytes[position..<position + count]
    }

    mutating func skip(_ count: Int) throws {
        _ = try bytes(count)
    }

    mutating func uint16() throws -> UInt16 {
        try bytes(2).reversed().reduce(0) { $0 << 8 | UInt16($1) }
    }

    mutating func uint32() throws -> UInt32 {
        try bytes(4).reversed().reduce(0) { $0 << 8 | UInt32($1) }
    }
}

extension Data {
    fileprivate mutating func append(littleEndian value: some FixedWidthInteger) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }
}

extension FileHandle {
    /// `read(upToCount:)` may return less than it was asked for at the end of the file: here that is a cut zip.
    fileprivate func readExactly(_ count: Int) throws -> Data {
        guard count > 0 else { return Data() }

        guard let data = try read(upToCount: count), data.count == count else { throw ZipError.corrupt }

        return data
    }
}
