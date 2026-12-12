@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension TypeArgumentsLeanParityTests {
    @Test
    func topLevelSemicolonFilteringPreservesExpressionASTAndDiagnostics() throws {
        let lexed = lex("if (true) { 1; 2 };")
        var expected = lexed.tokens
        let topLevelIndex = try #require(expected.lastIndex { $0.kind == .symbol(.semicolon) })
        expected.remove(at: topLevelIndex)

        let tokens = try #require(LeanParser.filterTopLevelSemicolons(lexed.tokens[...], diagnostics: lexed.diagnostics))
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: tokens, interner: lexed.interner, astArena: arena, diagnostics: lexed.diagnostics
        )
        let expression = try #require(parser.parse())

        #expect(Array(tokens) == expected)
        guard case let .ifExpr(condition, thenExpr, elseExpr, _) = arena.expr(expression),
              case .boolLiteral(true, _) = arena.expr(condition),
              case let .blockExpr(statements, trailing, _) = arena.expr(thenExpr) else {
            Issue.record("Expected an if expression with a block")
            return
        }
        let children = statements + [trailing].compactMap { $0 }
        let literals = children.compactMap { child -> Int64? in
            guard case let .intLiteral(value, _) = arena.expr(child) else { return nil }
            return value
        }
        #expect(elseExpr == nil)
        #expect(children.count == 2)
        #expect(literals == [1, 2])
        assertExpectedDiagnostics([], in: lexed.diagnostics.diagnostics)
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
}
