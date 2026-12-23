import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct ArrayToMutableListCompatibilityTests {
    @Test(arguments: [
        ("IntArray", "array.toMutableList()"),
        ("LongArray", "array.toMutableList()"),
        ("Array<String?>", "array.toMutableList()"),
        ("LongArray?", "array?.toMutableList()"),
    ])
    func ordinaryLoweringRetainsReceiverOnlyFallback(arrayType: String, expression: String) throws {
        let ctx = try kirContext(
            from: "fun copyArrayAsMutableList(array: \(arrayType)) = \(expression)",
            includeStdlib: false
        )
        let body = try findKIRFunctionBody(named: "copyArrayAsMutableList", in: try #require(ctx.kir), interner: ctx.interner)
        let calls = body.filter { instruction in
            guard case let .call(_, name, _, _, _, _, _, _) = instruction else { return false }
            return ctx.interner.resolve(name) == "kk_array_toMutableList"
        }
        try #require(calls.count == 1)
        guard case let .call(symbol, _, arguments, _, canThrow, thrown, _, _) = calls[0] else {
            Issue.record("Expected a receiver-only array toMutableList runtime call")
            return
        }
        #expect(symbol == nil)
        #expect(arguments.count == 1)
        #expect(!canThrow)
        #expect(thrown == nil)
    }
}
