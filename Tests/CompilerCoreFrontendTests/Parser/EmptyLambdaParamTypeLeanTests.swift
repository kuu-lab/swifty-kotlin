@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite struct EmptyLambdaParamTypeLeanTests {
    @Test
    func scannerSkipsNestedArrowAndReturnsFirstTopLevelCandidate() throws {
        let source = "outer(x: -> y): -> z; q: -> r"
        let lexed = lex(source)
        let tokens = Array(lexed.tokens.dropLast())
        let arrows = tokens.indices.filter { tokens[$0].kind == .symbol(.arrow) }

        #expect(arrows.count == 3)
        #expect(LeanParser.emptyLambdaParamTypeArrowIndex(in: tokens, diagnostics: lexed.diagnostics) == arrows[1])
    }

    @Test(arguments: ["outer(x: -> y)", "x: Int -> y"])
    func scannerRejectsNestedAndNonAdjacentCandidates(source: String) throws {
        let lexed = lex(source)
        let tokens = Array(lexed.tokens.dropLast())

        #expect(LeanParser.emptyLambdaParamTypeArrowIndex(in: tokens, diagnostics: lexed.diagnostics) == nil)
        assertExpectedDiagnostics([], in: lexed.diagnostics.diagnostics)
    }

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
