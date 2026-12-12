#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct BlockDispatchLeanParityTests {
    @Test(arguments: [
        ("", 0, false),
        ("} tail", 0, false),
        ("junk } tail", 1, false),
        ("junk", 1, false),
        ("junk\nval tail = 1", 1, false),
        ("; tail", 0, true),
        ("else tail", 0, true),
    ])
    func recoveryPlanPreservesBoundaries(source: String, skippedCount: Int, forceAdvance: Bool) throws {
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let plan = try #require(LeanParser.blockRecovery(parser))

        #expect(plan.skippedCount == skippedCount)
        #expect(plan.forceAdvance == forceAdvance)
        #expect(parser.stream.index == 0)
        #expect(parser.diagnostics.diagnostics.isEmpty)
    }
}
#endif
