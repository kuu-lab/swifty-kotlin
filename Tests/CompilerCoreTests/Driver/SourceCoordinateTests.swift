#if canImport(Testing)
import CompilerCore
import Foundation
import Testing

@Suite
struct SourceLineIndexCapacityTests {
    @Test(arguments: [100, 1_000, 20_000])
    func indexesEveryLineOfANewlineOnlyFile(lineBreaks: Int) {
        let manager = SourceManager()
        let contents = Data(String(repeating: "\n", count: lineBreaks).utf8)
        let file = manager.addFile(path: "blank-lines.kt", contents: contents)

        #expect(manager.lineColumn(of: SourceLocation(file: file, offset: lineBreaks))
            == LineColumn(line: lineBreaks + 1, column: 1))
        #expect(manager.lspPosition(of: SourceLocation(file: file, offset: lineBreaks / 2)) == (lineBreaks / 2, 0))
        #expect(manager.offset(ofLine: lineBreaks, utf16Character: 0, in: file) == lineBreaks)
    }

    @Test
    func locatesCodeAfterManyBlankLines() {
        let manager = SourceManager()
        let prefix = String(repeating: "\n", count: 500)
        let contents = Data((prefix + "fun main() {}\n").utf8)
        let file = manager.addFile(path: "late-code.kt", contents: contents)

        #expect(manager.lineColumn(of: SourceLocation(file: file, offset: prefix.utf8.count + 4))
            == LineColumn(line: 501, column: 5))
    }
}
#endif

#if canImport(Testing)
import CompilerCore
import Foundation
import Testing

@Suite
struct SourcePositionConversionTests {
    @Test
    func convertsColumnsNearBothEndsOfALongLine() {
        let manager = SourceManager()
        let contents = Data(("a😀" + String(repeating: "é", count: 16_384) + "\r\n").utf8)
        let file = manager.addFile(path: "long-line.kt", contents: contents)

        #expect(manager.offset(ofLine: 0, utf16Character: 2, in: file) == 5)
        #expect(manager.offset(ofLine: 0, utf16Character: Int.max, in: file) == contents.count - 2)
    }

    @Test(arguments: ["", "padding"])
    func lspPositionClampsInteriorOfCRLFToEndOfContent(padding: String) {
        let manager = SourceManager()
        let source = "a😀\r\né"
        let bytes = Data((padding + source).utf8).dropFirst(padding.utf8.count)
        let file = manager.addFile(path: "crlf-position.kt", contents: bytes)
        #expect(manager.lspPosition(of: SourceLocation(file: file, offset: 1)) == (0, 1))
        #expect(manager.lspPosition(of: SourceLocation(file: file, offset: 5)) == (0, 3))
        #expect(manager.lspPosition(of: SourceLocation(file: file, offset: 6)) == (0, 3))
        #expect(manager.lspPosition(of: SourceLocation(file: file, offset: 7)) == (1, 0))
        #expect(manager.lspPosition(of: SourceLocation(file: file, offset: 9)) == (1, 1))
        #expect(manager.offset(ofLine: 0, utf16Character: 3, in: file) == 5)
        #expect(manager.offset(ofLine: 0, utf16Character: Int.max, in: file) == 5)
        #expect(manager.lineColumn(of: SourceLocation(file: file, offset: 6)) == LineColumn(line: 1, column: 4))
        #expect(manager.contents(of: file) == bytes)

        let lf = manager.addFile(path: "lf.kt", contents: Data("a\nb".utf8))
        #expect(manager.lspPosition(of: SourceLocation(file: lf, offset: 1)) == (0, 1))
        #expect(manager.lspPosition(of: SourceLocation(file: lf, offset: 2)) == (1, 0))
        let cr = manager.addFile(path: "cr.kt", contents: Data("a\rb".utf8))
        #expect(manager.lspPosition(of: SourceLocation(file: cr, offset: 1)) == (0, 1))
        let afterCR = SourceLocation(file: cr, offset: 2)
        let scalar = manager.lineColumn(of: afterCR)
        #expect(manager.lspPosition(of: afterCR) == (scalar.line - 1, scalar.column - 1))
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

    @Test(arguments: ["", "padding"])
    func lineStartsIncludeLoneCRWithoutSplittingCRLF(padding: String) {
        let manager = SourceManager()
        let source = "a\r😀\r\né\nz\r"
        let contents = Data((padding + source).utf8).dropFirst(padding.utf8.count)
        let file = manager.addFile(path: "mixed-line-endings.kt", contents: contents)
        let starts = [0, 2, 8, 11, 13]
        let ends = [1, 6, 10, 12, 13]
        for (line, start) in starts.enumerated() {
            let location = SourceLocation(file: file, offset: start)
            #expect(manager.lineColumn(of: location) == LineColumn(line: line + 1, column: 1))
            #expect(manager.lspPosition(of: location) == (line, 0))
            #expect(manager.offset(ofLine: line, utf16Character: 0, in: file) == start)
            #expect(manager.offset(ofLine: line, utf16Character: Int.max, in: file) == ends[line])
        }
        let emojiEnd = SourceLocation(file: file, offset: 6)
        #expect(manager.lineColumn(of: emojiEnd) == LineColumn(line: 2, column: 2))
        #expect(manager.lspPosition(of: emojiEnd) == (1, 2))
        #expect(manager.offset(ofLine: 1, utf16Character: 2, in: file) == 6)
        #expect(manager.lspPosition(of: SourceLocation(file: file, offset: 10)) == (2, 1))
        #expect(manager.offset(ofLine: 2, utf16Character: 1, in: file) == 10)
        #expect(manager.contents(of: file) == contents)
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

    @Test
    func diagnosticSnippetsUseRelativeOffsetsForDataSlices() {
        let source = "first\r\n\t😀x\r\n"
        let position = "first\r\n\t😀".utf8.count
        let normal = Data(source.utf8)
        let sliced = Data(("padding" + source + "suffix").utf8).dropFirst(7).dropLast(6)
        #expect(sliced.startIndex != 0)

        func render(_ bytes: Data, at offset: Int) -> String {
            let manager = SourceManager()
            let file = manager.addFile(path: "snippet.kt", contents: bytes)
            #expect(manager.contents(of: file).startIndex == bytes.startIndex)
            func point(_ offset: Int) -> SourceRange {
                let loc = SourceLocation(file: file, offset: offset)
                return SourceRange(start: loc, end: loc)
            }
            let diagnostics = DiagnosticEngine()
            diagnostics.emit(Diagnostic(severity: .error, code: "E-SLICE", message: "snippet",
                primaryRange: point(offset), secondaryRanges: [point(0), point(bytes.count)]))
            return diagnostics.render(manager)
        }
        for offset in [Int.min, 0, position, normal.count - 1, normal.count, Int.max] {
            #expect(render(sliced, at: offset) == render(normal, at: offset))
        }
        #expect(render(sliced, at: position) ==
            "snippet.kt:2:3: error E-SLICE: snippet\n\t😀x\n\t  ^\n"
            + "snippet.kt:1:1: note: related location\nfirst\n^\n"
            + "snippet.kt:3:1: note: related location\n\n^")
    }

    @Test
    func diagnosticSnippetsFollowAuthoritativeMixedLineEndings() {
        let source = "a\rb\r\n\t😀x\nc\r"
        let normal = Data(source.utf8)
        let sliced = Data(("padding" + source + "suffix").utf8).dropFirst(7).dropLast(6)
        let observations: [(offset: Int, position: String, line: String, caret: String)] = [
            (Int.min, "1:1", "a", "^"),
            (1, "1:2", "a", " ^"),
            (2, "2:1", "b", "^"),
            (3, "2:2", "b", " ^"),
            (4, "2:3", "b", " ^"), // interior LF of CRLF: header policy unchanged
            (5, "3:1", "\t😀x", "^"),
            (10, "3:3", "\t😀x", "\t  ^"),
            (11, "3:4", "\t😀x", "\t   ^"),
            (12, "4:1", "c", "^"),
            (13, "4:2", "c", " ^"),
            (Int.max, "5:1", "", "^"),
        ]
        for bytes in [normal, sliced] {
            let manager = SourceManager()
            let file = manager.addFile(path: "mixed.kt", contents: bytes)
            #expect(manager.contents(of: file).startIndex == bytes.startIndex)
            func point(_ offset: Int) -> SourceRange {
                let loc = SourceLocation(file: file, offset: offset)
                return SourceRange(start: loc, end: loc)
            }
            for observation in observations {
                let diagnostics = DiagnosticEngine()
                diagnostics.emit(Diagnostic(severity: .error, code: "E-LINE", message: "snippet",
                    primaryRange: point(observation.offset), secondaryRanges: [point(2), point(bytes.count)]))
                #expect(diagnostics.render(manager) ==
                    "mixed.kt:\(observation.position): error E-LINE: snippet\n\(observation.line)\n\(observation.caret)\n"
                    + "mixed.kt:2:1: note: related location\nb\n^\n"
                    + "mixed.kt:5:1: note: related location\n\n^")
            }
        }
    }
}
#endif
