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
