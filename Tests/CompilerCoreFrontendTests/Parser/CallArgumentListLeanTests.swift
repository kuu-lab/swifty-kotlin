@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        ("", 0, nil as Int?),
        ("value,", 1, nil),
        ("value,,other", 2, 6),
        (",value", 1, 0),
        ("value, name = *", 1, 15),
    ])
    func callArgumentListStopsBeforeTheClosingParen(
        source: String, count: Int, emptyArgumentOffset: Int?
    ) throws {
        let lexed = lex("f(\(source)) tail")
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropFirst(2).dropLast(), interner: lexed.interner,
            astArena: ASTArena(), diagnostics: lexed.diagnostics
        )
        let args = parser.parseCallArguments()
        #expect(args.count == count)
        #expect(parser.current()?.kind == .symbol(.rParen))
        #expect(parser.current()?.range.start.offset == 2 + source.utf8.count)
        let expected: [ExpectedDiagnostic] = emptyArgumentOffset == nil ? [] : [.error("KSWIFTK-PARSE-0022")]
        assertExpectedDiagnostics(expected, in: lexed.diagnostics.diagnostics)
        if let emptyArgumentOffset {
            #expect(lexed.diagnostics.diagnostics.first?.primaryRange?.start.offset == 2 + emptyArgumentOffset)
        }
    }
}
