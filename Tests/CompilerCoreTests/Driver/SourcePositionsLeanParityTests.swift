#if canImport(Testing)
import CompilerCore
import Foundation
import Testing

@Suite
struct SourcePositionsLeanParityTests {
    @Test
    func convertsColumnsNearBothEndsOfALongLine() {
        let manager = SourceManager()
        let contents = Data(("a😀" + String(repeating: "é", count: 16_384) + "\r\n").utf8)
        let file = manager.addFile(path: "long-line.kt", contents: contents)

        #expect(manager.offset(ofLine: 0, utf16Character: 2, in: file) == 5)
        #expect(manager.offset(ofLine: 0, utf16Character: Int.max, in: file) == contents.count - 2)
    }

    @Test
    func unknownFilesPreserveFallbacks() {
        let manager = SourceManager()
        let file = FileID(rawValue: 0)
        #expect(manager.lspPosition(of: SourceLocation(file: file, offset: 99)) == (0, 0))
        #expect(manager.offset(ofLine: 0, utf16Character: 0, in: file) == nil)
    }

    @Test
    func positionsAreRelativeToTheStartOfADataSlice() {
        let manager = SourceManager()
        let contents = Data("x\r\n😀".utf8).dropFirst()
        let file = manager.addFile(path: "slice.kt", contents: contents)
        let end = SourceLocation(file: file, offset: contents.count)

        #expect(manager.lspPosition(of: end) == (1, 2))
        #expect(manager.offset(ofLine: 1, utf16Character: 2, in: file) == end.offset)
        #expect(manager.lineColumn(of: end) == LineColumn(line: 2, column: 2))
        #expect(manager.slice(SourceRange(start: SourceLocation(file: file, offset: 2), end: end)) == "😀")
    }

    @Test
    func diagnosticRenderersPreserveScalarAndUTF16Columns() throws {
        let manager = SourceManager()
        let prefix = "// first\r\n\r\n/* 😀 */ "
        let file = manager.addFile(path: "coordinates.kt", contents: Data((prefix + "~\r\n").utf8))
        let offset = prefix.utf8.count
        let range = SourceRange(
            start: SourceLocation(file: file, offset: offset),
            end: SourceLocation(file: file, offset: offset + 1)
        )
        let diagnostics = DiagnosticEngine()
        diagnostics.emit(Diagnostic(
            severity: .error,
            code: "KSWIFTK-LEX-0001",
            message: "Unknown character",
            primaryRange: range,
            secondaryRanges: [range]
        ))

        #expect(diagnostics.render(manager).hasPrefix("coordinates.kt:3:9: error KSWIFTK-LEX-0001:"))
        let rendered = Data(diagnostics.renderJSON(manager).utf8)
        let document = try #require(JSONSerialization.jsonObject(with: rendered) as? [String: Any])
        let items = try #require(document["diagnostics"] as? [[String: Any]])
        let item = try #require(items.first)
        #expect(item["range"] as? [String: [String: Int]] == [
            "start": ["line": 2, "character": 8],
            "end": ["line": 2, "character": 9],
        ])
        let related = try #require(item["relatedInformation"] as? [[String: Any]])
        let location = try #require(related.first?["location"] as? [String: Any])
        #expect(location["range"] as? [String: [String: Int]] == [
            "start": ["line": 2, "character": 9],
            "end": ["line": 2, "character": 10],
        ])
    }
}
#endif
