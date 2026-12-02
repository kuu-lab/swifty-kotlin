import CompilerCore
import Testing

struct ThrownChannelPlannerTests {
    @Test
    func matchesLegacyRoutingForEveryFlagCombination() {
        for hasSlot in [false, true] {
            for hasResult in [false, true] {
                for hasCopyTarget in [false, true] {
                    let actual = LeanThrownChannelPlanner.plan(
                        hasSlot: hasSlot,
                        hasResult: hasResult,
                        hasCopyTarget: hasCopyTarget
                    )
                    #expect(actual == legacyPlan(
                        hasSlot: hasSlot,
                        hasResult: hasResult,
                        hasCopyTarget: hasCopyTarget
                    ))
                }
            }
        }
    }

    private func legacyPlan(hasSlot: Bool, hasResult: Bool, hasCopyTarget: Bool) -> LeanThrownChannelPlanner.Plan? {
        guard hasSlot else { return nil }
        if hasResult {
            return hasCopyTarget ? .storeCopyTarget : .storeResult
        }
        return .branchOnNonzero
    }
}
