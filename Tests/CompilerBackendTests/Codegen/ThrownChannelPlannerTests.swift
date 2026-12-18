import CompilerCore
import Testing

struct ThrownChannelPlannerTests {
    private typealias Plan = LeanThrownChannelPlanner.Plan

    @Test
    func routesEachPlanCode() {
        let table: [(hasSlot: Bool, hasResult: Bool, hasCopyTarget: Bool, expected: Plan?)] = [
            (false, true, true, nil),
            (true, false, false, .branchOnNonzero),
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
