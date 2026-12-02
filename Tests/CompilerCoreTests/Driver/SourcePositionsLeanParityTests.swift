#if canImport(Testing)
import CompilerCore
import Foundation
import Testing

@Suite
struct SourcePositionsLeanParityTests {
    @Test
    func matchesPreviousSwiftPositions() {
        let alphabet = ["a", "é", "日", "😀", "\u{0301}", "\0", "\r", "\n"]
        let pairs = alphabet.flatMap { head in alphabet.map { head + $0 } }
        let valid = ["", "a😀\r\n\r\né\n", "a\rb😀\n", "\u{10FFFF}\n"] + alphabet + pairs
        let malformed: [[UInt8]] = [
            [0x80, 0x0A, 0x61],
            [0xE2, 0x82, 0x0D, 0x0A],
            [0xF0, 0x9F, 0x98],
            [0xED, 0xA0, 0x80, 0xC0, 0xAF, 0x0A],
        ]
        let samples = valid.map { Data($0.utf8) } + malformed.map { Data($0) }
        let manager = SourceManager()

        for contents in samples {
            let file = manager.addFile(path: "parity.kt", contents: contents)
            let legacy = LegacyPositions(contents: contents)
            let offsets = [Int.min, Int.max] + Array(-1 ... (contents.count + 1))
            for offset in offsets {
                let actual = manager.lspPosition(of: SourceLocation(file: file, offset: offset))
                let expected = legacy.lspPosition(at: offset)
                #expect(actual == expected, "Bytes: \(Array(contents)), offset: \(offset)")
            }
            let lines = [Int.min, Int.max] + Array(-1 ... legacy.lineStarts.count)
            for line in lines {
                for character in offsets {
                    let actual = manager.offset(ofLine: line, utf16Character: character, in: file)
                    let expected = legacy.offset(line: line, character: character)
                    #expect(actual == expected, "Bytes: \(Array(contents)), position: \(line):\(character)")
                }
            }
        }
    }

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

    private struct LegacyPositions {
        let contents: Data
        let lineStarts: [Int]

        init(contents: Data) {
            self.contents = contents
            lineStarts = [0] + contents.indices.filter { contents[$0] == 0x0A }.map { $0 + 1 }
        }

        func lspPosition(at offset: Int) -> (Int, Int) {
            let clamped = max(0, min(offset, contents.count))
            let line = lineStarts.lastIndex { $0 <= clamped } ?? 0
            let prefix = contents[lineStarts[line] ..< clamped]
            return (line, String(decoding: prefix, as: UTF8.self).utf16.count)
        }

        func offset(line: Int, character: Int) -> Int {
            if line < 0 { return 0 }
            if line >= lineStarts.count { return contents.count }

            let start = lineStarts[line]
            if character <= 0 { return start }

            let end = line + 1 < lineStarts.count ? lineStarts[line + 1] : contents.count
            let text = String(decoding: contents[start ..< end], as: UTF8.self)
            var utf16Seen = 0
            var byteOffset = start
            for scalar in text.unicodeScalars {
                if utf16Seen >= character || scalar == "\r" || scalar == "\n" { break }
                utf16Seen += scalar.value > 0xFFFF ? 2 : 1
                byteOffset += String(scalar).utf8.count
            }
            return byteOffset
        }
    }
}
#endif
