import Compression
import Foundation

/// Low-level writer that produces ZIP archive binary data per the PKZIP spec.
enum ZipWriter {

    // MARK: - Internal record used during archive construction

    private struct EntryRecord {
        let path: Data
        let crc32: UInt32
        let uncompressedSize: UInt32
        let compressedSize: UInt32
        let compressedData: Data
        let compressionMethod: UInt16
        let generalPurposeBitFlag: UInt16
        let localHeaderOffset: UInt32
        let externalAttributes: UInt32
    }

    // MARK: - Public API

    static func createArchive(from entries: [ZipEntry]) throws -> Data {
        var archive = Data()
        var records: [EntryRecord] = []

        for entry in entries {
            let record = try buildRecord(for: entry, offset: UInt32(archive.count))
            records.append(record)
            writeLocalFileHeader(to: &archive, record: record)
            archive.append(record.compressedData)
        }

        let centralDirOffset = UInt32(archive.count)
        for record in records {
            writeCentralDirectoryHeader(to: &archive, record: record)
        }
        let centralDirSize = UInt32(archive.count) - centralDirOffset

        writeEndOfCentralDirectory(
            to: &archive,
            entryCount: UInt16(records.count),
            centralDirSize: centralDirSize,
            centralDirOffset: centralDirOffset
        )

        return archive
    }

    // MARK: - Record building

    private static func buildRecord(for entry: ZipEntry, offset: UInt32) throws -> EntryRecord {
        let pathData = Data(entry.path.utf8)
        let externalAttrs: UInt32 = entry.isDirectory ? 0x10 : 0
        // Bit 11 (0x0800): Language encoding flag — signals UTF-8 filenames per APPNOTE 4.4.4
        let utf8Flag: UInt16 = entry.path.utf8.contains(where: { $0 > 0x7F }) ? 0x0800 : 0

        guard !entry.isDirectory else {
            return EntryRecord(
                path: pathData,
                crc32: 0,
                uncompressedSize: 0,
                compressedSize: 0,
                compressedData: Data(),
                compressionMethod: 0,
                generalPurposeBitFlag: utf8Flag,
                localHeaderOffset: offset,
                externalAttributes: externalAttrs
            )
        }

        let crc = CRC32.checksum(entry.data)

        guard !entry.data.isEmpty else {
            return EntryRecord(
                path: pathData,
                crc32: crc,
                uncompressedSize: 0,
                compressedSize: 0,
                compressedData: Data(),
                compressionMethod: 0,
                generalPurposeBitFlag: utf8Flag,
                localHeaderOffset: offset,
                externalAttributes: externalAttrs
            )
        }

        let deflated = try deflate(entry.data)
        let useDeflate = deflated.count < entry.data.count

        return EntryRecord(
            path: pathData,
            crc32: crc,
            uncompressedSize: UInt32(entry.data.count),
            compressedSize: UInt32(useDeflate ? deflated.count : entry.data.count),
            compressedData: useDeflate ? deflated : entry.data,
            compressionMethod: useDeflate ? 8 : 0,
            generalPurposeBitFlag: utf8Flag,
            localHeaderOffset: offset,
            externalAttributes: externalAttrs
        )
    }

    // MARK: - Compression

    private static func deflate(_ data: Data) throws -> Data {
        let sourceCount = data.count
        let destinationCapacity = sourceCount + 4096
        let destinationBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: destinationCapacity)
        defer { destinationBuffer.deallocate() }

        let compressedSize = data.withUnsafeBytes { rawBuffer -> Int in
            guard let source = rawBuffer.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                return 0
            }
            return compression_encode_buffer(
                destinationBuffer, destinationCapacity,
                source, sourceCount,
                nil,
                COMPRESSION_ZLIB
            )
        }

        guard compressedSize > 0 else { throw ZipError.compressionFailed }
        return Data(bytes: destinationBuffer, count: compressedSize)
    }

    // MARK: - Binary format writers

    private static func writeLocalFileHeader(to data: inout Data, record: EntryRecord) {
        data.appendLittleEndian(UInt32(0x0403_4B50))       // Local file header signature
        data.appendLittleEndian(UInt16(20))                 // Version needed to extract (2.0)
        data.appendLittleEndian(record.generalPurposeBitFlag)
        data.appendLittleEndian(record.compressionMethod)
        data.appendLittleEndian(UInt16(0))                  // Last mod file time
        data.appendLittleEndian(UInt16(0))                  // Last mod file date
        data.appendLittleEndian(record.crc32)
        data.appendLittleEndian(record.compressedSize)
        data.appendLittleEndian(record.uncompressedSize)
        data.appendLittleEndian(UInt16(record.path.count))  // File name length
        data.appendLittleEndian(UInt16(0))                  // Extra field length
        data.append(record.path)
    }

    private static func writeCentralDirectoryHeader(to data: inout Data, record: EntryRecord) {
        data.appendLittleEndian(UInt32(0x0201_4B50))       // Central directory header signature
        data.appendLittleEndian(UInt16(20))                 // Version made by
        data.appendLittleEndian(UInt16(20))                 // Version needed to extract
        data.appendLittleEndian(record.generalPurposeBitFlag)
        data.appendLittleEndian(record.compressionMethod)
        data.appendLittleEndian(UInt16(0))                  // Last mod file time
        data.appendLittleEndian(UInt16(0))                  // Last mod file date
        data.appendLittleEndian(record.crc32)
        data.appendLittleEndian(record.compressedSize)
        data.appendLittleEndian(record.uncompressedSize)
        data.appendLittleEndian(UInt16(record.path.count))  // File name length
        data.appendLittleEndian(UInt16(0))                  // Extra field length
        data.appendLittleEndian(UInt16(0))                  // File comment length
        data.appendLittleEndian(UInt16(0))                  // Disk number start
        data.appendLittleEndian(UInt16(0))                  // Internal file attributes
        data.appendLittleEndian(record.externalAttributes)  // External file attributes
        data.appendLittleEndian(record.localHeaderOffset)
        data.append(record.path)
    }

    private static func writeEndOfCentralDirectory(
        to data: inout Data,
        entryCount: UInt16,
        centralDirSize: UInt32,
        centralDirOffset: UInt32
    ) {
        data.appendLittleEndian(UInt32(0x0605_4B50))       // End of central directory signature
        data.appendLittleEndian(UInt16(0))                  // Number of this disk
        data.appendLittleEndian(UInt16(0))                  // Disk where central directory starts
        data.appendLittleEndian(entryCount)                 // Entries on this disk
        data.appendLittleEndian(entryCount)                 // Total entries
        data.appendLittleEndian(centralDirSize)
        data.appendLittleEndian(centralDirOffset)
        data.appendLittleEndian(UInt16(0))                  // Comment length
    }
}
