import Foundation

public enum SourceOrigin: String, Equatable, Sendable, Codable {
    case user
    case bundledStdlib
    case residualStdlib

    public var isBundledStdlib: Bool {
        self == .bundledStdlib || self == .residualStdlib
    }
}

/// Concurrency model:
/// `SourceManager` is populated sequentially during source loading and target preparation,
/// and treated as read-only after that phase completes.
public final class SourceManager: @unchecked Sendable {
    private struct FileRecord {
        let path: String
        let contents: Data
        let lineStartOffsets: [Int]
        let origin: SourceOrigin

        func prefix(at offset: Int) -> (line: Int, bytes: Range<Int>) {
            LeanParser.sourceWindow(lineStarts: lineStartOffsets, fileSize: contents.count, coordinate: offset)
        }
    }

    private var files: [FileRecord] = []
    private var fileIDByPath: [String: FileID] = [:]

    public init() {}

    func makeSnapshotCopy() -> SourceManager {
        let copy = SourceManager()
        copy.files = files
        copy.fileIDByPath = fileIDByPath
        return copy
    }

    public func addFile(path: String, contents: Data, origin: SourceOrigin = .user) -> FileID {
        if let existingID = fileIDByPath[path] {
            let index = Int(existingID.rawValue)
            guard index >= 0, index < files.count else {
                return existingID
            }
            let existingRecord = files[index]
            if existingRecord.contents != contents {
                files[index] = FileRecord(
                    path: path,
                    contents: contents,
                    lineStartOffsets: LeanParser.sourceLineStarts(contents),
                    origin: origin
                )
            }
            return existingID
        }
        let id = FileID(rawValue: files.count)
        let record = FileRecord(
            path: path,
            contents: contents,
            lineStartOffsets: LeanParser.sourceLineStarts(contents),
            origin: origin
        )
        files.append(record)
        fileIDByPath[path] = id
        return id
    }

    public func addFile(path: String, origin: SourceOrigin = .user) throws -> FileID {
        let contents = try Data(contentsOf: URL(fileURLWithPath: path))
        return addFile(path: path, contents: contents, origin: origin)
    }

    public func contents(of file: FileID) -> Data {
        guard let record = fileRecord(for: file) else {
            return Data()
        }
        return record.contents
    }

    public func path(of file: FileID) -> String {
        guard let record = fileRecord(for: file) else {
            return ""
        }
        return record.path
    }

    public func origin(of file: FileID) -> SourceOrigin? {
        fileRecord(for: file)?.origin
    }

    package var fileCount: Int {
        files.count
    }

    func containsFile(path: String) -> Bool {
        fileIDByPath[path] != nil
    }

    public func fileID(forPath path: String) -> FileID? {
        fileIDByPath[path]
    }

    package func fileIDs() -> [FileID] {
        files.indices.map { FileID(rawValue: $0) }
    }

    public func lineColumn(of loc: SourceLocation) -> LineColumn {
        guard let record = fileRecord(for: loc.file), !record.contents.isEmpty else {
            return LineColumn(line: 1, column: 1)
        }

        let prefix = record.prefix(at: loc.offset)
        let column = decode(prefix.bytes, in: record.contents).unicodeScalars.count + 1
        return LineColumn(line: prefix.line + 1, column: column)
    }

    public func slice(_ range: SourceRange) -> Substring {
        guard let record = fileRecord(for: range.start.file) else {
            return ""
        }

        let fileSize = record.contents.count
        let start = max(0, min(range.start.offset, fileSize))
        let end = max(start, min(range.end.offset, fileSize))
        return Substring(decode(start ..< end, in: record.contents))
    }

    /// Converts a byte `SourceLocation` to a 0-based LSP position. `character`
    /// counts UTF-16 code units from the start of the line, matching LSP's
    /// default `utf-16` position encoding.
    public func lspPosition(of loc: SourceLocation) -> (line: Int, character: Int) {
        guard let record = fileRecord(for: loc.file), !record.contents.isEmpty else {
            return (0, 0)
        }
        let prefix = record.prefix(at: loc.offset)
        var bytes = prefix.bytes
        let stop = record.contents.startIndex + bytes.upperBound
        // A byte offset inside CRLF is not a separate LSP character position.
        if !bytes.isEmpty, stop < record.contents.endIndex,
           record.contents[stop] == 0x0A, record.contents[stop - 1] == 0x0D
        {
            bytes = bytes.lowerBound ..< (bytes.upperBound - 1)
        }
        return (prefix.line, LeanParser.sourceColumn(decode(bytes, in: record.contents)))
    }

    /// Converts a 0-based LSP position (line + UTF-16 character offset) into a
    /// byte offset within the given file. Returns `nil` when the file is
    /// unknown. Out-of-range lines and characters are clamped to the nearest
    /// valid offset so callers always receive a usable location.
    public func offset(ofLine line: Int, utf16Character character: Int, in file: FileID) -> Int? {
        guard let record = fileRecord(for: file) else {
            return nil
        }
        let window = LeanParser.sourceWindow(
            lineStarts: record.lineStartOffsets, fileSize: record.contents.count, coordinate: line, utf16Character: character
        )
        guard !window.bytes.isEmpty else { return window.bytes.lowerBound }
        let text = decode(window.bytes, in: record.contents)
        return window.bytes.lowerBound + LeanParser.sourceColumn(text, utf16Character: character)
    }

    private func decode(_ bytes: Range<Int>, in contents: Data) -> String {
        let start = contents.startIndex + bytes.lowerBound
        let stop = contents.startIndex + bytes.upperBound
        return String(decoding: contents[start ..< stop], as: UTF8.self)
    }

    private func fileRecord(for id: FileID) -> FileRecord? {
        let index = Int(id.rawValue)
        guard index >= 0, index < files.count else {
            return nil
        }
        return files[index]
    }
}
