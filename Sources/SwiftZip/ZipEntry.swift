import Foundation

/// Represents a single file or directory within a zip archive.
public struct ZipEntry: Sendable {
    public let path: String
    public let data: Data
    public let isDirectory: Bool

    public init(path: String, data: Data = Data(), isDirectory: Bool = false) {
        self.path = path
        self.data = data
        self.isDirectory = isDirectory
    }
}
