@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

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
