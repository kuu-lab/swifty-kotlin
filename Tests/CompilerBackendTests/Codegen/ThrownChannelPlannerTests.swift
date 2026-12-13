import CompilerCore
import Testing

struct ThrownChannelPlannerTests {
    private typealias Plan = LeanThrownChannelPlanner.Plan

    @Test
    func routesEveryFlagCombination() {
        let table: [(hasSlot: Bool, hasResult: Bool, hasCopyTarget: Bool, expected: Plan?)] = [
            (false, false, false, nil),
            (false, false, true, nil),
            (false, true, false, nil),
            (false, true, true, nil),
            (true, false, false, .branchOnNonzero),
            (true, false, true, .branchOnNonzero),
            (true, true, false, .storeResult),
            (true, true, true, .storeCopyTarget),
        ]
        for row in table {
            let actual = LeanThrownChannelPlanner.plan(
                hasSlot: row.hasSlot,
                hasResult: row.hasResult,
                hasCopyTarget: row.hasCopyTarget
            )
            #expect(actual == row.expected, "\(row)")
        }
    }
}
