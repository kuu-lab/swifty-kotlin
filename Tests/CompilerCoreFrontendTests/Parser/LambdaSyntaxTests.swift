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

@Suite struct EmptyLambdaParamTypeLeanTests {

    @Test
    func emptyLambdaParamTypeKeepsDiagnosticAndParsePosition() throws {
        let source = "{ x: -> x }"
        let lexed = lex(source)
        let tokens = lexed.tokens.dropLast()
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: tokens, interner: lexed.interner, astArena: arena, diagnostics: lexed.diagnostics
        )

        let expression = try #require(parser.parseLambdaLiteral())
        let arrow = try #require(lexed.tokens.first { $0.kind == .symbol(.arrow) })
        let diagnostics = lexed.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-PARSE-0020" }

        #expect(diagnostics.count == 1)
        #expect(diagnostics.first?.primaryRange == arrow.range)
        #expect(parser.index == tokens.endIndex)
        guard case let .lambdaLiteral(params, _, _, range) = arena.expr(expression) else {
            Issue.record("Expected a lambda literal")
            return
        }
        #expect(params.isEmpty)
        #expect(range.start.offset == 0)
        #expect(range.end.offset == source.utf8.count)
    }
}

@Suite
struct LambdaBodyRangesCapacityTests {
    private static func oneTokenStatementsBody(_ count: Int) -> String {
        "{\n" + (1 ... count).map(String.init).joined(separator: "\n") + "\n}"
    }

    private static func statementCount(_ body: ExprID, in arena: ASTArena) -> Int? {
        guard case let .blockExpr(statements, trailingExpr, _) = arena.expr(body) else { return nil }
        return statements.count + (trailingExpr == nil ? 0 : 1)
    }

    @Test(arguments: [66, 500])
    func scanReturnsOneRangePerNewlineSeparatedToken(tokenCount: Int) throws {
        let input = [UInt64(tokenCount)] + Array(repeating: UInt64(256), count: tokenCount)
        let ranges = try #require(LeanParser.lambdaBodyRangesScan(input))
        #expect(ranges.map(\.0) == Array(0 ..< tokenCount))
        #expect(ranges.map(\.1) == Array(1 ... tokenCount))
    }

    @Test(arguments: [66, 500])
    func lambdaKeepsEveryOneTokenStatement(statementCount: Int) throws {
        let lexed = lex(Self.oneTokenStatementsBody(statementCount))
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(), interner: lexed.interner, astArena: arena, diagnostics: lexed.diagnostics
        )
        let lambda = try #require(parser.parseLambdaLiteral())
        guard case let .lambdaLiteral(_, body, _, _) = arena.expr(lambda) else {
            Issue.record("Expected a lambda literal")
            return
        }
        #expect(Self.statementCount(body, in: arena) == statementCount)
        assertExpectedDiagnostics([], in: lexed.diagnostics.diagnostics)
    }

    @Test(arguments: [66, 500])
    func blockKeepsEveryOneTokenStatement(statementCount: Int) throws {
        let lexed = lex(Self.oneTokenStatementsBody(statementCount))
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(), interner: lexed.interner, astArena: arena, diagnostics: lexed.diagnostics
        )
        let block = try #require(parser.parseBlockExpression())
        #expect(Self.statementCount(block, in: arena) == statementCount)
        assertExpectedDiagnostics([], in: lexed.diagnostics.diagnostics)
    }
}
