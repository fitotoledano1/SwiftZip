# SwiftZip

A lightweight, zero-dependency Swift package for creating ZIP archives. Built entirely on Foundation and Apple's `Compression` framework — no third-party libraries required.

## Features

- **Pure Swift** — no C wrappers or external dependencies
- **DEFLATE compression** via Apple's `Compression` framework, with automatic fallback to stored mode when compression doesn't reduce size
- **FileManager integration** — compress entire directories or cherry-pick individual files
- **UTF-8 filename support** — correctly sets the language encoding flag (bit 11) for non-ASCII paths
- **Value-type API** — immutable builder and mutating patterns, all types are `Sendable`
- **Swift 6 ready** — strict concurrency enabled, builds cleanly under `swift-tools-version: 6.0`

## Requirements

| | Minimum Version |
|---|---|
| Swift | 6.0 |
| macOS | 13.0 |
| iOS | 16.0 |
| tvOS | 16.0 |
| watchOS | 9.0 |

## Installation

Add SwiftZip to your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/fitotoledano1/SwiftZip.git", from: "1.0.0"),
]
```

Then add it as a dependency to your target:

```swift
.target(
    name: "YourTarget",
    dependencies: ["SwiftZip"]
),
```

## Usage

### Compress in-memory data

```swift
import SwiftZip

let archive = ZipArchive(entries: [
    ZipEntry(path: "hello.txt", data: Data("Hello, World!".utf8)),
    ZipEntry(path: "notes/todo.txt", data: Data("Buy milk".utf8)),
])

let zipData = try archive.data()
```

### Compress a directory from disk

```swift
let directoryURL = URL(fileURLWithPath: "/path/to/folder")
let archive = try ZipArchive.compressing(contentsOf: directoryURL)
try archive.write(to: URL(fileURLWithPath: "/path/to/output.zip"))
```

### Compress specific files

```swift
let files = [
    URL(fileURLWithPath: "/path/to/report.pdf"),
    URL(fileURLWithPath: "/path/to/photo.jpg"),
]
let archive = try ZipArchive.compressing(files: files)
try archive.write(to: URL(fileURLWithPath: "/path/to/bundle.zip"))
```

### Builder pattern

```swift
var archive = ZipArchive()
archive.add(ZipEntry(path: "a.txt", data: dataA))
archive.add(ZipEntry(path: "b.txt", data: dataB))

// Or immutably:
let archive = ZipArchive()
    .adding(ZipEntry(path: "a.txt", data: dataA))
    .adding(ZipEntry(path: "b.txt", data: dataB))
```

## Architecture

| File | Responsibility |
|---|---|
| `ZipArchive` | Public API — build archives from entries, files, or directories |
| `ZipEntry` | Value type representing a single file or directory in the archive |
| `ZipWriter` | Low-level binary writer implementing the PKZIP specification |
| `CRC32` | Pure-Swift CRC-32 checksum computation |
| `ZipError` | Typed error cases for missing files, invalid paths, and compression failures |

## Testing

The test suite uses Swift Testing and includes 22 tests covering:

- CRC-32 correctness against known check values
- ZIP binary format structure (signatures, EOCD entry counts)
- Compression effectiveness and stored-method fallback
- FileManager integration (directories, individual files, nested structures)
- Error handling (missing files, invalid paths)
- Full round-trip validation — archives are extracted with `ditto` and compared byte-for-byte

```bash
swift test
```

## License

MIT
