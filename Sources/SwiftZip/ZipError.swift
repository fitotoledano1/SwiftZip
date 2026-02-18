import Foundation

public enum ZipError: Error, CustomStringConvertible, Sendable {
    case fileNotFound(String)
    case compressionFailed
    case invalidPath(String)
    case writeFailed(String)

    public var description: String {
        switch self {
        case .fileNotFound(let path): "File not found: \(path)"
        case .compressionFailed: "Failed to compress data"
        case .invalidPath(let path): "Invalid path: \(path)"
        case .writeFailed(let reason): "Write failed: \(reason)"
        }
    }
}
