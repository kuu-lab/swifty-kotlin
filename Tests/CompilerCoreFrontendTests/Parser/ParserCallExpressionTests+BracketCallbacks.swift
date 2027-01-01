@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension ParserCallExpressionTests {
    @Test(arguments: [false, true])
    func nestedBracketCallbacksKeepIndependentArgumentsAndOffsets(annotationArray: Bool) throws {
        let input = lex("prefix [[1, 2], [3,],] tail")
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: input.tokens, interner: input.interner, astArena: arena, diagnostics: input.diagnostics
        )
        parser.allowAnnotationArrayLiterals = annotationArray
        parser.index = 2
        let result = try #require(LeanParser.scanBracketLiteral(parser))
        #expect(result.accepted)
        #expect(result.arguments.count == 2)
        #expect(parser.index == input.tokens.count - 2)
        #expect(input.diagnostics.diagnostics.isEmpty)
        for (argument, count) in zip(result.arguments, [2, 1]) {
            guard case let .call(callee, _, arguments, _) = arena.expr(argument.expr),
                  case let .nameRef(name, _) = arena.expr(callee) else {
                Issue.record("Expected a nested bracket literal call")
                continue
            }
            #expect(input.interner.resolve(name) == (annotationArray ? "$annotationArrayLiteral" : "listOf"))
            #expect(arguments.count == count)
        }
    }

    @Test(arguments: [
        ("prefix []", true, 3, 0),
        ("prefix [1,]", true, 5, 1),
        ("prefix [1,,]", false, 4, 1),
        ("prefix [1 2]", false, 3, 1),
        ("prefix [1, 2", false, 5, 2),
    ])
    func bracketScanAppliesRelativeOffsetOnce(
        source: String, accepted: Bool, endIndex: Int, count: Int
    ) throws {
        let input = lex(source)
        let parser = BuildASTPhase.ExpressionParser(
            tokens: input.tokens, interner: input.interner, astArena: ASTArena(), diagnostics: input.diagnostics
        )
        parser.index = 2
        let result = try #require(LeanParser.scanBracketLiteral(parser))
        #expect(result.accepted == accepted)
        #expect(parser.index == endIndex)
        #expect(result.arguments.count == count)
    }
}
