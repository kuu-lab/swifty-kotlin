#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension TypeArgumentsLeanParityTests {

    @Test
    func overBudgetGenuineDeclarationIsABoundaryAndCachesItsPrefixes() {
        let limit = KotlinParser.declarationLookaheadWorkLimit
        let lexed = lex(String(repeating: "private ", count: limit) + "fun next()")
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        #expect(LeanParser.isGenuineDeclarationBoundary(parser))
        #expect(parser.genuineDeclarationLookahead.count == limit)
        #expect(parser.genuineDeclarationLookahead[0] == true)
        #expect(parser.genuineDeclarationLookahead[limit] == nil)
        #expect(LeanParser.isGenuineDeclarationBoundary(parser))
        #expect(parser.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0007"])
        #expect(parser.diagnostics.diagnostics.first?.primaryRange == lexed.tokens[limit].range)
        #expect(parser.stream.index == 0)
    }
}
#endif
