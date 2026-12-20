@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct StringRuntimeDispatchLeanMigrationTests {
    @Test
    func stringMemberCallsForwardArgumentsAndPreserveThrowingBehavior() throws {
        let context = try kirContext(from: """
        fun dispatchStringToDouble(text: String): Double = text.toDouble()
        fun dispatchStringToDoubleOrNull(text: String): Double? = text.toDoubleOrNull()
        fun dispatchStringMatchesRegex(text: String, pattern: Regex): Boolean = text.matches(pattern)
        """, includeStdlib: true)
        let module = try #require(context.kir)

        let cases: [(function: String, canThrow: Bool)] = [
            ("dispatchStringToDouble", true),
            ("dispatchStringToDoubleOrNull", false),
            ("dispatchStringMatchesRegex", false),
        ]
        for testCase in cases {
            let function = try findKIRFunction(named: testCase.function, in: module, interner: context.interner)
            let parameters = function.params.map { KIRExprKind.symbolRef($0.symbol) }
            let forwardingCalls = kirCalls(in: function.body).filter { call in
                call.arguments.compactMap(module.arena.expr) == parameters
            }
            let call = try #require(forwardingCalls.first, "Expected forwarding of the receiver and arguments")
            #expect(forwardingCalls.count == 1)
            #expect(call.canThrow == testCase.canThrow)
            let result = try #require(call.result)
            #expect(function.body.contains(.returnValue(result)))
        }
    }
}
