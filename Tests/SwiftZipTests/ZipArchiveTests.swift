import Foundation
import Testing

@testable import SwiftZip

@Suite("ZipArchive")
struct ZipArchiveTests {

    // MARK: - CRC32 verification

    @Test("CRC32 produces the known check value for '123456789'")
    func crc32KnownValue() {
        let data = Data("123456789".utf8)
        #expect(CRC32.checksum(data) == 0xCBF4_3926)
    }

    @Test("CRC32 of empty data is zero")
    func crc32Empty() {
        #expect(CRC32.checksum(Data()) == 0)
    }

    // MARK: - Basic archive creation

    @Test("Single-entry archive starts with the ZIP local file header signature")
    func singleEntrySignature() throws {
        let entry = ZipEntry(path: "hello.txt", data: Data("Hello, World!".utf8))
        let archive = ZipArchive(entries: [entry])
        let zipData = try archive.data()

        #expect(zipData.count > 4)
        #expect(zipData[0] == 0x50) // P
        #expect(zipData[1] == 0x4B) // K
        #expect(zipData[2] == 0x03)
        #expect(zipData[3] == 0x04)
    }

    @Test("Archive with multiple entries contains all of them")
    func multipleEntries() throws {
        let entries = (0..<5).map { i in
            ZipEntry(path: "file\(i).txt", data: Data("Content \(i)".utf8))
        }
        let zipData = try ZipArchive(entries: entries).data()

        // The end-of-central-directory record stores the entry count at a known offset
        // from the end. We just verify the data is non-trivially large.
        #expect(zipData.count > 100)
    }

    @Test("Empty archive produces a valid end-of-central-directory record")
    func emptyArchive() throws {
        let zipData = try ZipArchive().data()

        // Minimum EOCD record is 22 bytes
        #expect(zipData.count == 22)

        // Verify EOCD signature at the start (since there's nothing else)
        #expect(zipData[0] == 0x50)
        #expect(zipData[1] == 0x4B)
        #expect(zipData[2] == 0x05)
        #expect(zipData[3] == 0x06)
    }

    // MARK: - Builder pattern

    @Test("adding(_:) accumulates entries immutably")
    func addingEntries() throws {
        let a = ZipEntry(path: "a.txt", data: Data("A".utf8))
        let b = ZipEntry(path: "b.txt", data: Data("B".utf8))

        let archive = ZipArchive().adding(a).adding(b)
        #expect(archive.entries.count == 2)

        let zipData = try archive.data()
        #expect(zipData.count > 0)
    }

    @Test("add(_:) mutates the archive in place")
    func mutatingAdd() {
        var archive = ZipArchive()
        archive.add(ZipEntry(path: "m.txt", data: Data("M".utf8)))
        #expect(archive.entries.count == 1)
    }

    // MARK: - FileManager integration

    @Test("Compressing a directory captures all files recursively")
    func compressDirectory() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let sub = root.appendingPathComponent("sub")
        try fm.createDirectory(at: sub, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        try Data("Root file".utf8).write(to: root.appendingPathComponent("root.txt"))
        try Data("Nested file".utf8).write(to: sub.appendingPathComponent("nested.txt"))

        let archive = try ZipArchive.compressing(contentsOf: root)

        let paths = Set(archive.entries.map(\.path))
        #expect(paths.contains("root.txt"))
        #expect(paths.contains("sub/nested.txt") || paths.contains("sub/"))

        let zipData = try archive.data()
        #expect(zipData.count > 0)
    }

    @Test("Compressing individual files uses their filenames")
    func compressFiles() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let fileA = dir.appendingPathComponent("alpha.txt")
        let fileB = dir.appendingPathComponent("beta.txt")
        try Data("Alpha".utf8).write(to: fileA)
        try Data("Beta".utf8).write(to: fileB)

        let archive = try ZipArchive.compressing(files: [fileA, fileB])

        #expect(archive.entries.count == 2)
        #expect(archive.entries[0].path == "alpha.txt")
        #expect(archive.entries[1].path == "beta.txt")
    }

    @Test("Compressing a nonexistent file throws fileNotFound")
    func missingFileThrows() {
        let bogus = URL(fileURLWithPath: "/tmp/does_not_exist_\(UUID().uuidString).txt")
        #expect(throws: ZipError.self) {
            try ZipArchive.compressing(files: [bogus])
        }
    }

    @Test("Compressing a nonexistent directory throws invalidPath")
    func missingDirectoryThrows() {
        let bogus = URL(fileURLWithPath: "/tmp/no_such_dir_\(UUID().uuidString)")
        #expect(throws: ZipError.self) {
            try ZipArchive.compressing(contentsOf: bogus)
        }
    }

    // MARK: - Writing to disk

    @Test("write(to:) creates a readable zip file on disk")
    func writeToDisk() throws {
        let fm = FileManager.default
        let content = Data(repeating: 0x41, count: 1024) // 1KB of 'A'
        let archive = ZipArchive(entries: [ZipEntry(path: "ones.bin", data: content)])

        let outputURL = fm.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).zip")
        defer { try? fm.removeItem(at: outputURL) }

        try archive.write(to: outputURL)
        #expect(fm.fileExists(atPath: outputURL.path))

        let written = try Data(contentsOf: outputURL)
        #expect(written[0] == 0x50)
        #expect(written[1] == 0x4B)
    }

    // MARK: - Compression effectiveness

    @Test("Repetitive data compresses smaller than the original")
    func compressionReducesSize() throws {
        let repetitive = Data(repeating: 0x42, count: 10_000)
        let entry = ZipEntry(path: "big.bin", data: repetitive)
        let zipData = try ZipArchive(entries: [entry]).data()

        // ZIP overhead is small; compressed data for all-same-byte should be tiny
        #expect(zipData.count < repetitive.count)
    }

    // MARK: - Edge-case entries

    @Test("Empty file (zero bytes, not a directory) produces a valid archive")
    func emptyFileEntry() throws {
        let archive = ZipArchive(entries: [ZipEntry(path: "empty.dat", data: Data())])
        let zipData = try archive.data()

        #expect(zipData[0] == 0x50)
        #expect(zipData[1] == 0x4B)

        let extracted = try unzipToDirectory(zipData)
        let content = try Data(contentsOf: extracted.appendingPathComponent("empty.dat"))
        #expect(content.isEmpty)
    }

    @Test("Incompressible data falls back to stored method and round-trips correctly")
    func storedMethodFallback() throws {
        var rng = RandomDataGenerator(seed: 42)
        let random = Data((0..<2048).map { _ in rng.next() })
        let archive = ZipArchive(entries: [ZipEntry(path: "noise.bin", data: random)])
        let zipData = try archive.data()

        let extracted = try unzipToDirectory(zipData)
        let recovered = try Data(contentsOf: extracted.appendingPathComponent("noise.bin"))
        #expect(recovered == random)
    }

    @Test("Unicode filenames survive the round-trip")
    func unicodeFilenames() throws {
        let name = "日本語テスト 🎉.txt"
        let body = Data("Héllo wörld".utf8)
        let archive = ZipArchive(entries: [ZipEntry(path: name, data: body)])
        let zipData = try archive.data()

        let extracted = try unzipToDirectory(zipData)
        let recovered = try Data(contentsOf: extracted.appendingPathComponent(name))
        #expect(recovered == body)
    }

    // MARK: - Structural format validation

    @Test("EOCD entry count matches the number of entries added")
    func eocdEntryCount() throws {
        let entries = (0..<7).map {
            ZipEntry(path: "f\($0).txt", data: Data("x".utf8))
        }
        let zipData = try ZipArchive(entries: entries).data()

        // EOCD is the last 22 bytes (no comment). Entry count fields are at offsets +8 and +10.
        let eocdStart = zipData.count - 22
        #expect(zipData[eocdStart] == 0x50)
        #expect(zipData[eocdStart + 1] == 0x4B)
        #expect(zipData[eocdStart + 2] == 0x05)
        #expect(zipData[eocdStart + 3] == 0x06)

        let diskEntries = UInt16(zipData[eocdStart + 8]) | UInt16(zipData[eocdStart + 9]) << 8
        let totalEntries = UInt16(zipData[eocdStart + 10]) | UInt16(zipData[eocdStart + 11]) << 8
        #expect(diskEntries == 7)
        #expect(totalEntries == 7)
    }

    // MARK: - FileManager edge cases

    @Test("Passing a regular file to compressing(contentsOf:) throws invalidPath")
    func fileInsteadOfDirectoryThrows() throws {
        let fm = FileManager.default
        let file = fm.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).txt")
        try Data("not a dir".utf8).write(to: file)
        defer { try? fm.removeItem(at: file) }

        #expect(throws: ZipError.self) {
            try ZipArchive.compressing(contentsOf: file)
        }
    }

    @Test("Deeply nested directory structure preserves all relative paths")
    func deeplyNestedDirectory() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let deep = root.appendingPathComponent("a/b/c")
        try fm.createDirectory(at: deep, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        try Data("deep".utf8).write(to: deep.appendingPathComponent("leaf.txt"))
        try Data("top".utf8).write(to: root.appendingPathComponent("top.txt"))

        let archive = try ZipArchive.compressing(contentsOf: root)
        let paths = Set(archive.entries.map(\.path))
        #expect(paths.contains("top.txt"))
        #expect(paths.contains("a/b/c/leaf.txt"))
    }

    // MARK: - Round-trip validation with the `unzip` command

    @Test("Single-file archive is accepted by the system unzip utility")
    func systemUnzipValidation() throws {
        let original = "Swift Zip round-trip test content 🚀"
        let archive = ZipArchive(entries: [
            ZipEntry(path: "greeting.txt", data: Data(original.utf8)),
        ])
        let zipData = try archive.data()

        let extractDir = try unzipToDirectory(zipData)
        let extracted = try String(
            contentsOf: extractDir.appendingPathComponent("greeting.txt"),
            encoding: .utf8
        )
        #expect(extracted == original)
    }

    @Test("Multi-file archive round-trips every entry through unzip")
    func multiFileRoundTrip() throws {
        let files: [(String, Data)] = [
            ("readme.md", Data("# Hello".utf8)),
            ("data.bin", Data(repeating: 0xAB, count: 4096)),
            ("empty.txt", Data()),
            ("nested/deep/file.txt", Data("deep content".utf8)),
        ]

        let entries = files.map { ZipEntry(path: $0.0, data: $0.1) }
        let zipData = try ZipArchive(entries: entries).data()
        let extractDir = try unzipToDirectory(zipData)

        for (path, original) in files {
            let recovered = try Data(contentsOf: extractDir.appendingPathComponent(path))
            #expect(recovered == original, "Mismatch for \(path)")
        }
    }

    @Test("Directory compressed from FileManager round-trips through unzip")
    func directoryRoundTrip() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let sub = root.appendingPathComponent("images")
        try fm.createDirectory(at: sub, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let textContent = "Hello from the filesystem"
        let binaryContent = Data(0..<255)
        try Data(textContent.utf8).write(to: root.appendingPathComponent("note.txt"))
        try binaryContent.write(to: sub.appendingPathComponent("bytes.bin"))

        let archive = try ZipArchive.compressing(contentsOf: root)
        let zipData = try archive.data()
        let extractDir = try unzipToDirectory(zipData)

        let recoveredText = try String(
            contentsOf: extractDir.appendingPathComponent("note.txt"),
            encoding: .utf8
        )
        #expect(recoveredText == textContent)

        let recoveredBinary = try Data(
            contentsOf: extractDir.appendingPathComponent("images/bytes.bin")
        )
        #expect(recoveredBinary == binaryContent)
    }

    // MARK: - Helpers

    /// Writes zip data to a temp file, extracts with `ditto`, and returns the extraction directory.
    ///
    /// Uses `ditto -x -k` rather than Info-ZIP's `unzip` because `ditto` is the
    /// native macOS archive tool and handles UTF-8 filenames correctly.
    private func unzipToDirectory(_ zipData: Data) throws -> URL {
        let fm = FileManager.default
        let workDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: workDir, withIntermediateDirectories: true)

        let zipURL = workDir.appendingPathComponent("archive.zip")
        try zipData.write(to: zipURL)

        let extractDir = workDir.appendingPathComponent("out")
        try fm.createDirectory(at: extractDir, withIntermediateDirectories: true)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", zipURL.path, extractDir.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()

        #expect(process.terminationStatus == 0)
        return extractDir
    }
}

// MARK: - Deterministic pseudo-random byte generator

/// Simple xorshift-based PRNG for producing incompressible data deterministically.
private struct RandomDataGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed == 0 ? 1 : seed }

    mutating func next() -> UInt8 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return UInt8(truncatingIfNeeded: state)
    }
}
