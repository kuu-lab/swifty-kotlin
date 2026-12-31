@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct WhenBranchMergeCapacityTests {
    @Test(arguments: [66, 67, 256])
    func handlesLargeExpressionsAndStatements(branchCount: Int) throws {
        let branches = (0..<(branchCount - 1)).map { "\($0) -> \($0)" }.joined(separator: "\n")
        _ = try semaContext(from: """
        fun expression(x: Int): Int = when (x) {
            \(branches)
            else -> 0
        }

        fun statement(x: Int) {
            when (x) {
                \(branches)
                else -> 0
            }
        }
        """, includeStdlib: false)
    }

    @Test
    func preservesBothMasksWithNoLocalEvidence() {
        var terminal = Array(repeating: false, count: 512)
        terminal[66] = true
        let plan = LeanWhenBranchMergePlanner.plan(
            isExhaustive: true, isStatementContext: false,
            branchIsNothing: terminal, localInitializationEvidence: []
        )
        let completing = terminal.indices.filter { $0 != 66 }
        #expect(plan.completingBranchIndices == completing)
        #expect(plan.initializationBranchIndices == completing)
        #expect(plan.initializedLocalCandidates.isEmpty)
    }

    @Test
    func reservesLocalResultsWhenThereAreNoBranches() {
        let plan = LeanWhenBranchMergePlanner.plan(
            isExhaustive: false, isStatementContext: true,
            branchIsNothing: [], localInitializationEvidence: Array(repeating: [], count: 128)
        )
        #expect(plan.includesIncomingState)
        #expect(plan.resultIsUnit)
        #expect(plan.initializedLocalCandidates == Array(repeating: false, count: 128))
    }
}
