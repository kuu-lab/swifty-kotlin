@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension TypeArgumentsLeanParityTests {
    @Test
    func callCutOffAfterOpeningParenMarksTheExpressionIncomplete() {
        let lexed = lex("f(")
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(), interner: lexed.interner,
            astArena: ASTArena(), diagnostics: lexed.diagnostics
        )
        _ = parser.parse()
        #expect(parser.hasIncompleteExpression)
        #expect(parser.index == lexed.tokens.endIndex - 1)
        assertExpectedDiagnostics([.error("KSWIFTK-PARSE-0015")], in: lexed.diagnostics.diagnostics)
    }
}
