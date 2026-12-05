import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite("When branch merge Lean planner")
struct WhenBranchMergeLeanTests {
    @Test("Lean plan matches the previous branch merge decisions")
    func parityWithPreviousDecisions() {
        for branchCount in 0 ... 4 {
            for branchMask in 0 ..< (1 << branchCount) {
                let branchIsNothing = (0 ..< branchCount).map { branchMask & (1 << $0) != 0 }
                for evidenceMask in 0 ..< (1 << branchCount) {
                    let evidence = (0 ..< branchCount).map { evidenceMask & (1 << $0) != 0 }
                    for isExhaustive in [false, true] {
                        for isStatementContext in [false, true] {
                            let plan = LeanWhenBranchMergePlanner.plan(
                                isExhaustive: isExhaustive,
                                isStatementContext: isStatementContext,
                                branchIsNothing: branchIsNothing,
                                localInitializationEvidence: [evidence]
                            )
                            let completing = branchIsNothing.indices.filter { !branchIsNothing[$0] }
                            let initialized = isExhaustive && !completing.isEmpty
                                && completing.allSatisfy { evidence[$0] }

                            #expect(plan.completingBranchIndices == completing)
                            #expect(plan.initializationBranchIndices == (isExhaustive ? completing : []))
                            #expect(plan.includesIncomingState == !isExhaustive)
                            #expect(plan.resultIsUnit == (!isExhaustive && isStatementContext))
                            #expect(plan.initializedLocalCandidates == [initialized])
                        }
                    }
                }
            }
        }
    }

    @Test("Each local uses same-symbol initialized evidence from every completing branch")
    func localEvidenceRowsRemainIndependent() {
        let plan = LeanWhenBranchMergePlanner.plan(
            isExhaustive: true,
            isStatementContext: false,
            branchIsNothing: [false, true, false],
            localInitializationEvidence: [
                [true, false, true],
                [true, true, false],
                [false, false, false]
            ]
        )

        #expect(plan.completingBranchIndices == [0, 2])
        #expect(plan.initializationBranchIndices == [0, 2])
        #expect(plan.initializedLocalCandidates == [true, false, false])
    }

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
