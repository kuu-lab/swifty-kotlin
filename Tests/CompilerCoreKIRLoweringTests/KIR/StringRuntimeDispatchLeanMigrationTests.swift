@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct StringRuntimeDispatchLeanMigrationTests {
    @Test
    func stringMemberCallsUseSelectedRuntimeTargets() throws {
        let context = try kirContext(from: """
        fun dispatchStringToDouble(text: String): Double = text.toDouble()
        fun dispatchStringToDoubleOrNull(text: String): Double? = text.toDoubleOrNull()
        fun dispatchStringMatchesRegex(text: String, pattern: Regex): Boolean = text.matches(pattern)
        """, includeStdlib: true)
        let module = try #require(context.kir)

        let cases: [(function: String, linkName: String, argumentCount: Int, canThrow: Bool)] = [
            ("dispatchStringToDouble", "__kk_string_toDouble_flat", 1, true),
            ("dispatchStringToDoubleOrNull", "__kk_string_toDoubleOrNull_flat", 1, false),
            ("dispatchStringMatchesRegex", "__kk_string_matches_regex_flat", 2, false),
        ]
        for testCase in cases {
            let function = try findKIRFunction(named: testCase.function, in: module, interner: context.interner)
            let calls = function.body.compactMap { instruction -> (arguments: [KIRExprID], canThrow: Bool)? in
                guard case let .call(_, callee, arguments, _, canThrow, _, _, _) = instruction,
                      context.interner.resolve(callee) == testCase.linkName
                else { return nil }
                return (arguments, canThrow)
            }
            #expect(calls.count == 1, "Expected one call to \(testCase.linkName) in \(testCase.function)")
            #expect(calls.first?.arguments.count == testCase.argumentCount)
            #expect(calls.first?.canThrow == testCase.canThrow)
        }
    }
}
