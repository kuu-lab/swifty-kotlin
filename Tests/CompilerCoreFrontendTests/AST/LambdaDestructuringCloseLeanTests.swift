@testable import CompilerCore
import Testing

@Suite
struct LambdaDestructuringCloseLeanTests {
    @Test
    func findsOuterClose() {
        #expect(LeanParser.lambdaDestructuringCloseIndex(
            in: makeTokens([.symbol(.lParen), .symbol(.rParen)]),
            diagnostics: nil
        ) == 1)
    }

    @Test
    func rejectsMissingOpener() {
        #expect(LeanParser.lambdaDestructuringCloseIndex(
            in: makeTokens([.eof, .symbol(.rParen)]),
            diagnostics: nil
        ) == nil)
    }

    private static func makeTokens(_ kinds: [TokenKind]) -> [Token] {
        kinds.enumerated().map { index, kind in
            let start = SourceLocation(file: FileID(rawValue: 0), offset: index)
            let end = SourceLocation(file: FileID(rawValue: 0), offset: index + 1)
            return Token(kind: kind, range: SourceRange(start: start, end: end))
        }
    }

    private func makeTokens(_ kinds: [TokenKind]) -> [Token] {
        Self.makeTokens(kinds)
    }

    @Test("Generated scan resolves directly through the typed dispatch")
    func directGeneratedScan() {
        let result = LeanParser.runScan(LambdaDestructuringCloseInput(words: [0]))
        #expect(result != nil)
        #expect(result?.output.first == 0)
    }
}
