@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct BraceLambdaLookaheadTests {
    @Test
    func lookaheadFindsLambdaBeforeOuterCloseWithoutConsumingTokens() throws {
        let source = "{ value -> { nested } }"
        let lexed = lex(source)
        let tokens = lexed.tokens.dropLast()
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: tokens, interner: lexed.interner, astArena: arena, diagnostics: lexed.diagnostics
        )
        let opening = try #require(parser.current())

        #expect(parser.braceGroupStartsLambdaLiteral())
        #expect(parser.index == tokens.startIndex)
        #expect(parser.current() == opening)
        assertExpectedDiagnostics([], in: lexed.diagnostics.diagnostics)
    }

    @Test
    func controlFlowLambdaBodyStopsAtItsOuterClose() throws {
        let source = "if (true) { value -> { nested } } -> tail"
        let lexed = lex(source)
        let tokens = lexed.tokens.dropLast()
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: tokens, interner: lexed.interner, astArena: arena, diagnostics: lexed.diagnostics
        )

        let expression = try #require(parser.parseIfExpression())
        guard case let .ifExpr(_, thenExpr, elseExpr, _) = arena.expr(expression) else {
            Issue.record("Expected an if expression")
            return
        }
        #expect(elseExpr == nil)
        guard case .lambdaLiteral = arena.expr(thenExpr) else {
            Issue.record("Expected an arrow-bearing brace group to parse as a lambda")
            return
        }
        let closingIndex = try #require(tokens.lastIndex { $0.kind == .symbol(.rBrace) })
        #expect(parser.index == closingIndex + 1)
        #expect(parser.current()?.kind == .symbol(.arrow))
        assertExpectedDiagnostics([], in: lexed.diagnostics.diagnostics)
    }

    @Test
    func arrowAfterOuterCloseDoesNotTurnBlockIntoLambda() throws {
        let source = "if (true) { value } -> tail"
        let lexed = lex(source)
        let tokens = lexed.tokens.dropLast()
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: tokens, interner: lexed.interner, astArena: arena, diagnostics: lexed.diagnostics
        )

        let expression = try #require(parser.parseIfExpression())
        guard case let .ifExpr(_, thenExpr, elseExpr, _) = arena.expr(expression) else {
            Issue.record("Expected an if expression")
            return
        }
        #expect(elseExpr == nil)
        guard case .blockExpr = arena.expr(thenExpr) else {
            Issue.record("An arrow after the outer brace must remain outside the body")
            return
        }
        let closingIndex = try #require(tokens.firstIndex { $0.kind == .symbol(.rBrace) })
        #expect(parser.index == closingIndex + 1)
        #expect(parser.current()?.kind == .symbol(.arrow))
        assertExpectedDiagnostics([], in: lexed.diagnostics.diagnostics)
    }

    @Test(arguments: [false, true])
    func unclosedBraceIsRejectedWithoutMovingLookaheadCursor(includesEOF: Bool) throws {
        let lexed = lex("{ value -> value")
        let tokens = includesEOF ? lexed.tokens[...] : lexed.tokens.dropLast()
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: tokens, interner: lexed.interner, astArena: arena, diagnostics: lexed.diagnostics
        )

        #expect(!parser.braceGroupStartsLambdaLiteral())
        #expect(parser.index == tokens.startIndex)
        #expect(parser.current()?.kind == .symbol(.lBrace))
        assertExpectedDiagnostics([], in: lexed.diagnostics.diagnostics)
    }
}
