import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite("When branch merge Lean planner")
struct WhenBranchMergeLeanTests {

    @Test("Production when merges exclude terminal branches and preserve fallthrough")
    func productionMergeSemantics() throws {
        _ = try semaContext(
            from: """
            fun readAfterTerminal(flag: Boolean): Int {
                val value: Int
                when (flag) {
                    true -> value = 1
                    false -> return 0
                }
                return value
            }
            fun readAfterEveryBranch(flag: Boolean): Int {
                val value: Int
                when (flag) {
                    true -> value = 1
                    false -> value = 2
                }
                return value
            }
            fun rejectUninitializedCompletion(flag: Boolean): Int {
                val value: Int
                when (flag) {
                    true -> value = 1
                    false -> {}
                }
                return value
            }
            fun rejectNonExhaustiveFallthrough(value: Int): Int {
                val result: Int
                when (value) {
                    1 -> result = 1
                }
                return result
            }
            """,
            expecting: [.error("KSWIFTK-SEMA-0031", count: 2)],
            includeStdlib: false
        )
    }
}
