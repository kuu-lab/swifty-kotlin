@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension TypeArgumentsLeanParityTests {
    @Test
    func topLevelSemicolonFilteringMatchesLegacyBraceDepthAndOrder() {
        let sources = [
            "",
            ";",
            "a; b;; c",
            "a { b; c } ; d",
            "a { b; { c; d }; e }; f",
            "a ( b; c ) [ d; e ] < f; g >",
            "a } ; b",
            "a }}; b",
            "a { b; c",
            "a { b }",
        ]

        for source in sources {
            let lexed = lex(source)
            let variants: [ArraySlice<Token>] = [
                lexed.tokens[...],
                lexed.tokens.dropLast(),
                lexed.tokens.dropFirst(),
                lexed.tokens.dropFirst().dropLast(),
            ]
            for tokens in variants {
                let expected = legacyFilterTopLevelSemicolons(tokens)
                let actual = LeanParser.filterTopLevelSemicolons(tokens, diagnostics: lexed.diagnostics)
                #expect(actual == expected)
            }
            assertExpectedDiagnostics([], in: lexed.diagnostics.diagnostics)
        }
    }

    @Test
    func topLevelSemicolonFilteringPreservesExpressionASTAndDiagnostics() throws {
        let source = "if (true) { 1; 2 };"
        let legacyLexed = lex(source)
        let legacyTokens = legacyFilterTopLevelSemicolons(legacyLexed.tokens[...])
        let legacyArena = ASTArena()
        let legacyParser = BuildASTPhase.ExpressionParser(
            tokens: legacyTokens,
            interner: legacyLexed.interner,
            astArena: legacyArena,
            diagnostics: legacyLexed.diagnostics
        )
        _ = legacyParser.parse()

        let leanLexed = lex(source)
        let leanTokens = try #require(LeanParser.filterTopLevelSemicolons(leanLexed.tokens[...], diagnostics: leanLexed.diagnostics))
        let leanArena = ASTArena()
        let leanParser = BuildASTPhase.ExpressionParser(
            tokens: leanTokens,
            interner: leanLexed.interner,
            astArena: leanArena,
            diagnostics: leanLexed.diagnostics
        )
        _ = leanParser.parse()

        #expect(leanTokens == legacyTokens)
        #expect(leanArena.exprs == legacyArena.exprs)
        #expect(leanParser.index == legacyParser.index)
        #expect(leanLexed.diagnostics.diagnostics.map(\.code) == legacyLexed.diagnostics.diagnostics.map(\.code))
        #expect(leanLexed.diagnostics.diagnostics.map(\.primaryRange) == legacyLexed.diagnostics.diagnostics.map(\.primaryRange))
    }

    @Test
    func delegateSemicolonFilteringKeepsSemicolonsInsideGroups() throws {
        let lexed = lex("a ( b; c ) { d; e }; f")
        let semicolons = lexed.tokens.filter { $0.kind == .symbol(.semicolon) }
        let topLevelSemicolon = try #require(semicolons.last)
        let topLevelIndex = try #require(lexed.tokens.firstIndex(of: topLevelSemicolon))
        var expected = lexed.tokens
        expected.remove(at: topLevelIndex)

        let actual = LeanParser.filterDelegateExpressionSemicolons(
            lexed.tokens[...], diagnostics: lexed.diagnostics
        )

        #expect(actual == expected)
        assertExpectedDiagnostics([], in: lexed.diagnostics.diagnostics)
    }

    private func legacyFilterTopLevelSemicolons(_ tokens: ArraySlice<Token>) -> [Token] {
        var result: [Token] = []
        result.reserveCapacity(tokens.count)
        var braceDepth = 0
        for token in tokens {
            switch token.kind {
            case .symbol(.lBrace): braceDepth += 1
            case .symbol(.rBrace): braceDepth = max(0, braceDepth - 1)
            default: break
            }
            if token.kind == .symbol(.semicolon), braceDepth == 0 {
                continue
            }
            result.append(token)
        }
        return result
    }
}
