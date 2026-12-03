@testable import CompilerCore
import Testing

@Suite
struct LabeledLambdaBindingLeanTests {
    @Test(arguments: [
        ([TokenKind.symbol(.lBrace), .symbol(.rBrace), .symbol(.lParen)], true),
        ([.symbol(.lBrace), .symbol(.lBrace), .symbol(.rBrace), .symbol(.rBrace), .symbol(.plusPlus)], true),
        ([.symbol(.lBrace), .symbol(.rBrace), .symbol(.lBrace)], true),
        ([.symbol(.lBrace), .symbol(.rBrace), .eof], false),
        ([.symbol(.lBrace), .symbol(.lBrace), .symbol(.rBrace)], false),
        ([.eof, .symbol(.rBrace), .symbol(.lParen)], false),
    ])
    func matchesBraceAndSuffixOutcomes(kinds: [TokenKind], expected: Bool) {
        #expect(LeanParser.labeledLambdaBindsToPostfixExpression(
            tokens: makeTokens(kinds), diagnostics: nil
        ) == expected)
    }

    private func makeTokens(_ kinds: [TokenKind]) -> [Token] {
        kinds.enumerated().map { index, kind in
            let start = SourceLocation(file: FileID(rawValue: 0), offset: index)
            return Token(kind: kind, range: SourceRange(start: start, end: SourceLocation(file: FileID(rawValue: 0), offset: index + 1)))
        }
    }
    @Test("Generated scan resolves directly through the typed dispatch")
    func directGeneratedScan() {
        // close-brace only token stream yields a verdict without crashing
        let result = LeanParser.runScan(LabeledLambdaBindingInput(words: [1, 11]))
        #expect(result != nil)
        #expect(result?.valid == 1)
        // malformed word count -> invalid
        let malformed = LeanParser.runScan(LabeledLambdaBindingInput(words: [3, 10]))
        #expect(malformed?.valid == 0)
    }

}
