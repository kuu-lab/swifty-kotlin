#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        ("+ value", false, true),
        ("\n+ value", false, false),
        ("\ncatch (e: E) {}", true, true),
        ("\nfinally {}", false, false),
    ])
    func postBlockContinuationContracts(source: String, sawTry: Bool, continues: Bool) {
        let lexed = lex("anchor " + source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        parser.lastConsumedToken = parser.stream.advance()
        #expect(LeanParser.continuesAfterBlock(parser, sawTry: sawTry) == continues)
        #expect(parser.stream.index == 1)
        #expect(parser.lastConsumedToken == lexed.tokens[0])
        #expect(parser.arena.tokens.isEmpty)
        #expect(parser.diagnostics.diagnostics.isEmpty)
    }
}
#endif
