#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct PostfixDispatchLeanTests {
    private func action(
        _ current: TokenKind?,
        next: TokenKind? = nil,
        third: TokenKind? = nil
    ) -> LeanParser.PostfixSuffixAction {
        LeanParser.postfixSuffixAction(
            current: current,
            next: next,
            third: third,
            diagnostics: nil,
            range: nil
        )
    }

    @Test
    func bridgeDispatchesRequiredSuffixHeads() {
        #expect(action(.symbol(.lParen)) == .call)
        #expect(action(.symbol(.lBracket)) == .indexedAccess)
        #expect(action(.symbol(.dot)) == .memberAccess)
        #expect(action(.symbol(.questionDot)) == .safeMemberAccess)
        #expect(action(.symbol(.lessThan)) == .typeArguments)
        #expect(action(.symbol(.question)) == .nullableReference)
        #expect(action(.symbol(.lBrace)) == .trailingLambda)
        #expect(action(.symbol(.plusPlus)) == .incrementDecrement)
        #expect(action(.symbol(.minusMinus)) == .incrementDecrement)
        #expect(action(.symbol(.bangBang)) == .nullAssert)
        #expect(action(.symbol(.doubleColon)) == .callableReference)
    }

    @Test
    func bridgeRecognizesOnlyExactLabeledTrailingLambdaLookahead() {
        let label = TokenKind.identifier(InternedString(rawValue: 1))
        #expect(action(label, next: .symbol(.at), third: .symbol(.lBrace)) == .labeledTrailingLambda)
        #expect(action(label) == .stop)
        #expect(action(label, next: .symbol(.at)) == .stop)
        #expect(action(label, next: .symbol(.at), third: .symbol(.lParen)) == .stop)
    }

    @Test
    func bridgeStopsForNonSuffixTokens() {
        #expect(action(nil) == .stop)
        #expect(action(.eof) == .stop)
        #expect(action(.symbol(.semicolon)) == .stop)
        #expect(action(.symbol(.plus)) == .stop)
        #expect(action(.symbol(.comma)) == .stop)
    }

    @Test
    func legacyStartPredicateKeepsItsOriginalTokenSet() {
        let lexed = lex("x")
        let parser = BuildASTPhase.ExpressionParser(
            tokens: [], interner: lexed.interner,
            astArena: ASTArena(), diagnostics: lexed.diagnostics
        )
        #expect(parser.isPostfixSuffixStart(.symbol(.lParen)))
        #expect(parser.isPostfixSuffixStart(.symbol(.lBrace)))
        #expect(parser.isPostfixSuffixStart(.symbol(.lBracket)))
        #expect(parser.isPostfixSuffixStart(.symbol(.plusPlus)))
        #expect(parser.isPostfixSuffixStart(.symbol(.minusMinus)))
        #expect(parser.isPostfixSuffixStart(.symbol(.bangBang)))
        #expect(parser.isPostfixSuffixStart(.symbol(.doubleColon)))
        #expect(parser.isPostfixSuffixStart(.symbol(.dot)))
        #expect(parser.isPostfixSuffixStart(.symbol(.questionDot)))
        #expect(parser.isPostfixSuffixStart(.symbol(.lessThan)))
        #expect(!parser.isPostfixSuffixStart(.symbol(.question)))
        #expect(!parser.isPostfixSuffixStart(.symbol(.semicolon)))
    }

    private func parseExpression(_ source: String) throws -> (arena: ASTArena, expr: ExprID, diagnosticsCount: Int) {
        let lexed = lex(source)
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(), interner: lexed.interner,
            astArena: arena, diagnostics: lexed.diagnostics
        )
        let expr = try #require(parser.parse())
        #expect(parser.current() == nil)
        return (arena, expr, lexed.diagnostics.diagnostics.count)
    }

    @Test
    func invocationDispatchBuildsCallAST() throws {
        let (arena, expr, diagnosticsCount) = try parseExpression("foo(1)")
        guard case let .call(_, typeArgs, args, _) = arena.expr(expr) else {
            Issue.record("Expected a call expression")
            return
        }
        #expect(typeArgs.isEmpty)
        #expect(args.count == 1)
        #expect(diagnosticsCount == 0)
    }

    @Test
    func indexedDispatchBuildsIndexedAccessAST() throws {
        let (arena, expr, diagnosticsCount) = try parseExpression("foo[1]")
        guard case let .indexedAccess(_, indices, _) = arena.expr(expr) else {
            Issue.record("Expected an indexed access")
            return
        }
        #expect(indices.count == 1)
        #expect(diagnosticsCount == 0)
    }

    @Test
    func memberAndSafeMemberDispatchBuildMemberASTs() throws {
        let (memberArena, memberExpr, memberDiagnostics) = try parseExpression("foo.bar")
        guard case .memberCall = memberArena.expr(memberExpr) else {
            Issue.record("Expected a member access")
            return
        }
        #expect(memberDiagnostics == 0)

        let (safeArena, safeExpr, safeDiagnostics) = try parseExpression("foo?.bar")
        guard case .safeMemberCall = safeArena.expr(safeExpr) else {
            Issue.record("Expected a safe member access")
            return
        }
        #expect(safeDiagnostics == 0)
    }

    @Test
    func typeArgumentCandidateStillBuildsExplicitCallAST() throws {
        let (arena, expr, diagnosticsCount) = try parseExpression("foo<Int>(1)")
        guard case let .call(_, typeArgs, args, _) = arena.expr(expr) else {
            Issue.record("Expected an explicitly typed call")
            return
        }
        #expect(typeArgs.count == 1)
        #expect(args.count == 1)
        #expect(diagnosticsCount == 0)
    }

    @Test
    func trailingAndLabeledTrailingLambdaDispatchBuildCallASTs() throws {
        let (arena, expr, diagnosticsCount) = try parseExpression("foo { 1 }")
        guard case let .call(_, _, args, _) = arena.expr(expr) else {
            Issue.record("Expected a trailing-lambda call")
            return
        }
        #expect(args.count == 1)
        #expect(args.first?.isTrailingLambda == true)
        #expect(diagnosticsCount == 0)

        let (labeledArena, labeledExpr, labeledDiagnostics) = try parseExpression("foo label@ { 1 }")
        guard case let .call(_, _, labeledArgs, _) = labeledArena.expr(labeledExpr) else {
            Issue.record("Expected a labeled trailing-lambda call")
            return
        }
        #expect(labeledArgs.count == 1)
        #expect(labeledArgs.first?.isTrailingLambda == true)
        #expect(labeledDiagnostics == 0)
    }

    @Test
    func nullableTypeReceiverAndCallableReferenceStillParse() throws {
        let (arena, expr, diagnosticsCount) = try parseExpression("Array<Int>?::class")
        guard case .callableRef = arena.expr(expr) else {
            Issue.record("Expected a nullable type callable reference")
            return
        }
        #expect(diagnosticsCount == 0)
    }
}
#endif
