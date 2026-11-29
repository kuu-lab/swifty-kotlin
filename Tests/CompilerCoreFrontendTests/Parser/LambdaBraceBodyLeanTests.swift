@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension TypeArgumentsLeanParityTests {
    @Test
    func lambdaBodyClosesAfterNestedBracesAndLeavesTheFollower() throws {
        let source = "{ { 1 }(); 2 }"
        let lexed = lex("\(source), next")
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(), interner: lexed.interner, astArena: arena, diagnostics: lexed.diagnostics
        )
        let lambda = try #require(parser.parseLambdaLiteral())
        #expect(arena.exprRange(lambda)?.end.offset == source.utf8.count)
        #expect(parser.current()?.kind == .symbol(.comma))
        assertExpectedDiagnostics([], in: lexed.diagnostics.diagnostics)
    }

    @Test(arguments: [false, true])
    func unclosedLambdaBodyRewindsToOpeningBrace(includesEOF: Bool) throws {
        let lexed = lex("prefix { { 1 }")
        let tokens = (includesEOF ? lexed.tokens[...] : lexed.tokens.dropLast()).dropFirst()
        let scanned = try #require(LeanParser.scanBraceBody(tokens, rewindIfUnclosed: true,
                                                           diagnostics: lexed.diagnostics))
        #expect(scanned.bodyEnd == tokens.endIndex - (includesEOF ? 1 : 0))
        #expect(scanned.cursor == tokens.startIndex)
        #expect(!scanned.balanced)

        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: tokens, interner: lexed.interner, astArena: arena, diagnostics: lexed.diagnostics
        )
        #expect(parser.parseLambdaLiteral() == nil)
        #expect(parser.index == tokens.startIndex)
        #expect(arena.exprs.isEmpty)
        assertExpectedDiagnostics([], in: lexed.diagnostics.diagnostics)
    }

    @Test
    func unclosedObjectLiteralKeepsItsMembersAndConsumesTheBody() throws {
        let source = "object { fun member() = 1"
        let lexed = lex(source)
        let tokens = lexed.tokens.dropLast()
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: tokens, interner: lexed.interner, astArena: arena, diagnostics: lexed.diagnostics
        )
        let expression = try #require(parser.parseObjectLiteral())
        guard case let .objectLiteral(_, decl?, _) = arena.expr(expression),
              case let .objectDecl(object) = arena.decl(decl)
        else {
            Issue.record("Expected an object literal with a recovered body")
            return
        }
        #expect(object.memberFunctions.count == 1)
        #expect(arena.exprRange(expression)?.end.offset == source.utf8.count)
        #expect(parser.index == tokens.endIndex)
        assertExpectedDiagnostics([], in: lexed.diagnostics.diagnostics)
    }
}
