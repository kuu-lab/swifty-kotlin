@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        ("))", false, 1, false),
        (") next", false, 1, false),
        ("", false, 0, true),
        ("", true, 0, false),
        ("} next", false, 0, false),
        (", next", false, 0, false),
    ])
    func closesCallArgumentsOrLeavesTheCursor(
        suffix: String, includesEOF: Bool, consumed: Int, diagnosesOpening: Bool
    ) {
        let lexed = lex("f(\(suffix)")
        let tokens = includesEOF ? lexed.tokens[...] : lexed.tokens.dropLast()
        let opening = tokens[1]
        let parser = BuildASTPhase.ExpressionParser(
            tokens: tokens.dropFirst(2), interner: lexed.interner, astArena: ASTArena(), diagnostics: lexed.diagnostics
        )
        let start = parser.index
        let close = parser.consumeCallArgumentsClose(open: opening)
        #expect(close == (consumed == 1 ? tokens[start] : nil))
        #expect(parser.index == start + consumed)
        let expected: [ExpectedDiagnostic] = diagnosesOpening ? [
            .error("KSWIFTK-PARSE-0015", containing: "Expected ',' or ')' after call argument."),
        ] : []
        assertExpectedDiagnostics(expected, in: lexed.diagnostics.diagnostics)
        if diagnosesOpening {
            #expect(lexed.diagnostics.diagnostics.first?.primaryRange == opening.range)
        }
    }
}
