@testable import CompilerCore
import Testing

@Suite
struct LambdaDestructuringCloseLeanTests {
    @Test(arguments: [
        ([TokenKind.symbol(.lParen), .symbol(.rParen)], 1),
        ([TokenKind.symbol(.lParen), .symbol(.lParen), .symbol(.rParen), .symbol(.rParen)], 3),
        ([TokenKind.symbol(.lBracket), .symbol(.lBracket), .symbol(.rBracket), .symbol(.rBracket)], 3),
        // The legacy scan matches only the opening delimiter's own kind; other
        // bracket kinds do not nest or block the outer close.
        ([TokenKind.symbol(.lParen), .symbol(.lBracket), .symbol(.rParen)], 2),
        ([TokenKind.symbol(.lBracket), .symbol(.lParen), .symbol(.rBracket)], 2),
    ])
    func findsOuterClose(kinds: [TokenKind], expected: Int) {
        #expect(LeanParser.lambdaDestructuringCloseIndex(
            in: makeTokens(kinds),
            diagnostics: nil
        ) == expected)
    }

    @Test(arguments: [
        [TokenKind.eof, .symbol(.rParen)],
        [.symbol(.lParen)],
        [.symbol(.lParen), .symbol(.lParen), .symbol(.rParen)],
        [.symbol(.lBracket), .symbol(.lBracket), .symbol(.rBracket)],
    ])
    func rejectsMissingOrUnclosedInput(kinds: [TokenKind]) {
        #expect(LeanParser.lambdaDestructuringCloseIndex(
            in: makeTokens(kinds),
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
