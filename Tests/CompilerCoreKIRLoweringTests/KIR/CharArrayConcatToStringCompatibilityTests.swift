import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct CharArrayConcatToStringCompatibilityTests {
    @Test(arguments: [false, true])
    func ordinaryLoweringRetainsTheReceiverOnlyRuntimeContract(_ nullable: Bool) throws {
        let source = nullable
            ? "fun concat(input: CharArray?): String? = input?.concatToString()"
            : "fun concat(input: CharArray): String = input.concatToString()"
        let ctx = try kirContext(from: source, includeStdlib: false)
        let body = try findKIRFunctionBody(named: "concat", in: try #require(ctx.kir), interner: ctx.interner)
        let calls = body.filter { instruction in
            guard case let .call(_, name, _, _, _, _, _, _) = instruction else { return false }
            return ctx.interner.resolve(name) == "__kk_chararray_concatToString"
        }
        try #require(calls.count == 1)
        guard case let .call(symbol, _, arguments, result, canThrow, thrown, _, _) = calls[0] else {
            Issue.record("Expected a receiver-only runtime call")
            return
        }
        #expect(symbol == nil)
        #expect(arguments.count == 1)
        #expect(result != nil)
        #expect(!canThrow)
        #expect(thrown == nil)
    }
}
