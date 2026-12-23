import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct ArrayGetCompatibilityTests {
    @Test(arguments: [
        ("IntArray", "array.get(index)"),
        ("LongArray", "array.get(index)"),
        ("DoubleArray", "array.get(index)"),
        ("Array<String?>", "array.get(index)"),
        ("LongArray?", "array?.get(index)"),
    ])
    func ordinaryLoweringRetainsUnboundRuntimeRead(arrayType: String, expression: String) throws {
        let ctx = try loweringContext(
            from: "fun readArray(array: \(arrayType), index: Int) = \(expression)",
            includeStdlib: false
        )
        let body = try findKIRFunctionBody(named: "readArray", in: try #require(ctx.kir), interner: ctx.interner)
        let calls = body.filter { instruction in
            guard case let .call(_, name, _, _, _, _, _, _) = instruction else { return false }
            return ctx.interner.resolve(name) == "kk_array_get"
        }
        try #require(calls.count == 1)
        guard case let .call(symbol, _, arguments, _, canThrow, _, _, _) = calls[0] else {
            Issue.record("Expected the runtime receiver-and-index read")
            return
        }
        #expect(symbol == nil)
        #expect(arguments.count == 2)
        #expect(canThrow)
    }
}
