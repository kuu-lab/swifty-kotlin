#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        ("foo.*", true, false, 3),
        ("foo.*", false, false, 2),
        ("as Alias", true, true, 0),
        ("foo.`as`", true, true, 3),
        ("\nprivate@ next", false, false, 1),
    ])
    func qualifiedPathLeavesBoundary(source: String, allowWildcard: Bool, stopAtAs: Bool, consumed: Int) {
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        #expect(LeanParser.qualifiedPathCount(parser, allowImportWildcard: allowWildcard, stopAtAs: stopAtAs) == consumed)
        #expect(parser.stream.index == 0)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }
}
#endif
