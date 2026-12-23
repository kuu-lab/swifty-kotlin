import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct ArrayToListCompatibilityTests {
    @Test(arguments: [
        ("IntArray", "array.toList()"),
        ("LongArray", "array.toList()"),
        ("Array<String?>", "array.toList()"),
        ("LongArray?", "array?.toList()"),
    ])
    func ordinaryLoweringRetainsReceiverOnlyFallback(arrayType: String, expression: String) throws {
        let ctx = try kirContext(
            from: "fun copyArrayAsList(array: \(arrayType)) = \(expression)",
            includeStdlib: false
        )
        let body = try findKIRFunctionBody(named: "copyArrayAsList", in: try #require(ctx.kir), interner: ctx.interner)
        let calls = body.filter { instruction in
            guard case let .call(_, name, _, _, _, _, _, _) = instruction else { return false }
            return ctx.interner.resolve(name) == "__kk_array_toList"
        }
        try #require(calls.count == 1)
        guard case let .call(symbol, _, arguments, _, canThrow, thrown, _, _) = calls[0] else {
            Issue.record("Expected a receiver-only array toList runtime call")
            return
        }
        #expect(symbol == nil)
        #expect(arguments.count == 1)
        #expect(!canThrow)
        #expect(thrown == nil)
    }
}
