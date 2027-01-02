import Foundation

public enum SourceOrigin: String, Equatable, Sendable, Codable {
    case user
    case bundledStdlib
    case residualStdlib

    public var isBundledStdlib: Bool {
        self == .bundledStdlib || self == .residualStdlib
    }
}

/// JVM declaration provenance is orthogonal to SourceOrigin. In particular,
/// the stream contracts are not Java static-companion import contracts, and
/// ordinary bundled source must not inherit classfile semantics from its path.
package enum JVMSourceProvenance: Equatable, Sendable {
    case importedClassfile
    case importedProjection
    case pluginGenerated
    case jdkPlatform
    case jdkStreamPlatform

    var usesImportedDeclarationRules: Bool {
        switch self {
        case .importedClassfile, .importedProjection, .pluginGenerated: true
        case .jdkPlatform, .jdkStreamPlatform: false
        }
    }

    var exposesStaticCompanionImports: Bool {
        usesImportedDeclarationRules || self == .jdkPlatform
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
        let jvmProvenance: JVMSourceProvenance?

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
        addFile(path: path, contents: contents, origin: origin, jvmProvenance: nil)
    }

    package func addFile(path: String, contents: Data, origin: SourceOrigin,
                         jvmProvenance: JVMSourceProvenance?) -> FileID {
        let existingID = fileIDByPath[path]
        if let existingID {
            let index = Int(existingID.rawValue)
            guard index >= 0, index < files.count else {
                return existingID
            }
            if files[index].contents == contents { return existingID }
        }

        let id = existingID ?? FileID(rawValue: files.count)
        let record = FileRecord(
            path: path,
            contents: contents,
            lineStartOffsets: LeanParser.sourceLineStarts(contents),
            origin: origin,
            jvmProvenance: jvmProvenance
        )
        if let existingID {
            files[Int(existingID.rawValue)] = record
        } else {
            files.append(record)
            fileIDByPath[path] = id
        }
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

    /// Authored bundled/catalog sources and generated JDK platform contracts
    /// own bundled declaration identities. Imported and plugin source
    /// projections are intentionally excluded even when marked residual.
    func hasBundledDeclarationAuthority(for file: FileID) -> Bool {
        guard let record = fileRecord(for: file) else { return false }
        return record.origin.isBundledStdlib
            && record.jvmProvenance?.usesImportedDeclarationRules != true
    }

    /// A generated declaration may reuse its own identical source, but never
    /// claim an existing user file or overwrite another declaration contract.
    package func addGeneratedJVMDeclaration(path: String, contents: Data,
                                            provenance: JVMSourceProvenance) -> FileID? {
        if let existingID = fileIDByPath[path] {
            guard let record = fileRecord(for: existingID), record.origin == .residualStdlib,
                  record.jvmProvenance == provenance, record.contents == contents else { return nil }
            return existingID
        }
        return addFile(path: path, contents: contents, origin: .residualStdlib, jvmProvenance: provenance)
    }

    package func jvmProvenance(of file: FileID) -> JVMSourceProvenance? {
        fileRecord(for: file)?.jvmProvenance
    }

    package var fileCount: Int {
        files.count
    }

    package func containsFile(path: String) -> Bool {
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

    /// Use the same indexed line as the diagnostic header. Remove only the
    /// indexed line's terminator, and clamp the caret before that terminator.
    func diagnosticLineText(at location: SourceLocation, line: Int) -> (text: String, prefix: String)? {
        guard let record = fileRecord(for: location.file),
              line > 0, line <= record.lineStartOffsets.count else { return nil }
        let index = line - 1
        let start = record.lineStartOffsets[index]
        var end = line < record.lineStartOffsets.count
            ? record.lineStartOffsets[line] : record.contents.count
        let contents = record.contents
        let base = contents.startIndex
        if end > start, contents[base + end - 1] == 0x0A { end -= 1 }
        if end > start, contents[base + end - 1] == 0x0D { end -= 1 }
        let prefixEnd = max(start, min(location.offset, end))
        return (decode(start ..< end, in: contents), decode(start ..< prefixEnd, in: contents))
    }

    public func slice(_ range: SourceRange) -> Substring {
        guard range.start.file == range.end.file,
              let record = fileRecord(for: range.start.file) else {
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
        let start = record.contents.startIndex + window.bytes.lowerBound
        let stop = record.contents.startIndex + window.bytes.upperBound
        let bytes = record.contents[start ..< stop]
        let text = String(decoding: bytes, as: UTF8.self)
        let column = LeanParser.sourceColumn(text, utf16Character: character)
        // UTF-8 repair can expand invalid byte sequences before Lean sees them.
        // Every repaired maximal subpart has width 3 and originally spans 1...3 bytes.
        // Equal total widths therefore imply equal scalar-boundary byte coordinates.
        let originalColumn = text.utf8.count == bytes.count ? column : originalUTF8Column(column, in: bytes)
        return window.bytes.lowerBound + originalColumn
    }

    private func originalUTF8Column(_ repairedColumn: Int, in bytes: Data) -> Int {
        var parser = Unicode.UTF8.ForwardParser()
        var iterator = bytes.makeIterator()
        var remaining = repairedColumn
        var original = 0
        // Lean returns a scalar boundary in the repaired String; use the Swift
        // parser's consumed code-unit lengths, not the buffered iterator position.
        while remaining > 0 {
            switch parser.parseScalar(from: &iterator) {
            case .valid(let scalar):
                let width = UTF8.width(UTF8.decode(scalar))
                remaining -= width
                original += width
            case .error(let length):
                remaining -= 3 // U+FFFD in the repaired String
                original += length
            case .emptyInput:
                return original
            }
        }
        return original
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
