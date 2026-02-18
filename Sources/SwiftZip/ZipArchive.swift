import Foundation

/// A value type representing a ZIP archive that can be built from files, directories, or raw data.
public struct ZipArchive: Sendable {
    public private(set) var entries: [ZipEntry]

    public init(entries: [ZipEntry] = []) {
        self.entries = entries
    }

    // MARK: - Building archives

    /// Returns a new archive with the given entry appended.
    public func adding(_ entry: ZipEntry) -> ZipArchive {
        ZipArchive(entries: entries + [entry])
    }

    /// Appends an entry in place.
    public mutating func add(_ entry: ZipEntry) {
        entries.append(entry)
    }

    // MARK: - Creating from FileManager

    /// Creates an archive from the contents of a directory.
    ///
    /// Each file inside `directoryURL` is added with a path relative to that directory.
    /// Subdirectories are traversed recursively.
    public static func compressing(
        contentsOf directoryURL: URL,
        fileManager: FileManager = .default
    ) throws -> ZipArchive {
        var isDir: ObjCBool = false
        guard fileManager.fileExists(atPath: directoryURL.path, isDirectory: &isDir),
              isDir.boolValue else {
            throw ZipError.invalidPath(directoryURL.path)
        }

        guard let enumerator = fileManager.enumerator(
            at: directoryURL,
            includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            throw ZipError.invalidPath(directoryURL.path)
        }

        var entries: [ZipEntry] = []
        let basePath = directoryURL.standardizedFileURL.path

        for case let fileURL as URL in enumerator {
            let resourceValues = try fileURL.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey])
            let relativePath = String(fileURL.standardizedFileURL.path.dropFirst(basePath.count + 1))

            if resourceValues.isDirectory == true {
                entries.append(ZipEntry(path: relativePath + "/", isDirectory: true))
            } else if resourceValues.isRegularFile == true {
                let data = try Data(contentsOf: fileURL)
                entries.append(ZipEntry(path: relativePath, data: data))
            }
        }

        return ZipArchive(entries: entries)
    }

    /// Creates an archive from a list of file URLs.
    ///
    /// Each file is stored at the top level of the archive using its last path component as the name.
    public static func compressing(
        files: [URL],
        fileManager: FileManager = .default
    ) throws -> ZipArchive {
        var entries: [ZipEntry] = []
        for fileURL in files {
            guard fileManager.fileExists(atPath: fileURL.path) else {
                throw ZipError.fileNotFound(fileURL.path)
            }
            let data = try Data(contentsOf: fileURL)
            entries.append(ZipEntry(path: fileURL.lastPathComponent, data: data))
        }
        return ZipArchive(entries: entries)
    }

    // MARK: - Output

    /// Generates the ZIP archive as in-memory `Data`.
    public func data() throws -> Data {
        try ZipWriter.createArchive(from: entries)
    }

    /// Writes the ZIP archive to the given file URL.
    public func write(to url: URL) throws {
        try data().write(to: url)
    }
}
