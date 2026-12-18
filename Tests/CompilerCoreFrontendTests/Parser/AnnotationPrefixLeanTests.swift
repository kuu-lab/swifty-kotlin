#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension TypeArgumentsLeanParityTests {

    @Test
    func annotationPrefixBudgetReportsFirstUnchargedToken() {
        let limit = KotlinParser.declarationLookaheadWorkLimit
        for count in [limit - 2, limit - 1] {
            let lexed = lex("@A(" + String(repeating: "1 ", count: count) + ") tail")
            let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
            let closing = 3 + count
            if count == limit - 2 {
                #expect(LeanParser.annotationPrefixEnd(parser, from: 0) == .complete(closing + 1))
                #expect(parser.diagnostics.diagnostics.isEmpty)
            } else {
                #expect(LeanParser.annotationPrefixEnd(parser, from: 0) == .overBudget(closing))
                #expect(parser.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0007"])
                #expect(parser.diagnostics.diagnostics.first?.primaryRange == lexed.tokens[closing].range)
            }
            #expect(parser.stream.index == 0)
        }
    }
}
#endif
