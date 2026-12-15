#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        ("Named", true), ("get", true), ("private", true), ("import", true), ("fun", false), ("", false),
    ])
    func companionObjectNamePreservesContextualKeywords(source: String, expected: Bool) {
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)

        #expect(LeanParser.isCompanionObjectName(parser, kind: parser.stream.peek().kind) == expected)
        #expect(!LeanParser.isCompanionObjectName(parser, kind: .softKeyword(.when)))
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }
}
#endif
