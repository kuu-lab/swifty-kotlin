#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CatchParameterLongTryTests {
    @Test
    func catchParameterIsParsedBeforeALongCatchBody() throws {
        let body = String(repeating: "a = a + 1\n", count: 1_000)
        let lexed = lex("try { } catch (e: Exception) {\n\(body)}")
        try #require(lexed.tokens.count > 4_096)
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: arena,
            diagnostics: lexed.diagnostics
        )

        #expect(parser.parse() != nil)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
        let clauses = arena.exprs.flatMap { expr -> [CatchClause] in
            guard case let .tryExpr(_, catchClauses, _, _) = expr else { return [] }
            return catchClauses
        }
        #expect(clauses.map { $0.paramName.map { lexed.interner.resolve($0) } } == ["e"])
        #expect(clauses.first?.paramType != nil)
    }
}
#endif
