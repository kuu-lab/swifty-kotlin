import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct ArrayFillCompatibilityTests {
    @Test(arguments: [("IntArray", "Int"), ("LongArray", "Long"), ("Array<String?>", "String?")])
    func ordinaryLoweringRetainsTheUnresolvedRuntimeContract(arrayType: String, elementType: String) throws {
        let ctx = try kirContext(
            from: "fun fillCompat(array: \(arrayType), value: \(elementType)) { array.fill(value) }",
            includeStdlib: false
        )
        let body = try findKIRFunctionBody(named: "fillCompat", in: try #require(ctx.kir), interner: ctx.interner)
        let calls = body.filter { instruction in
            guard case let .call(_, name, _, _, _, _, _, _) = instruction else { return false }
            return ctx.interner.resolve(name) == "kk_array_fill"
        }
        try #require(calls.count == 1)
        guard case let .call(symbol, _, arguments, _, canThrow, thrown, _, _) = calls[0] else {
            Issue.record("Expected a receiver-plus-element runtime call")
            return
        }
        #expect(symbol == nil)
        #expect(arguments.count == 2)
        #expect(!canThrow)
        #expect(thrown == nil)
    }
}
