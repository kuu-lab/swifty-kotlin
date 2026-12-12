import Foundation
@testable import CompilerCore
import Testing

@Suite("Compose mask planner")
struct ComposeMaskPlannerTests {
    @Test("no default parameters yields zero default masks")
    func noDefaults() {
        let plan = LeanComposeMaskPlanner.authoritativePlan(paramCount: 4, hasDefault: false, maskCount: 1)
        #expect(plan?.changes == 1 && plan?.defaults == 0)
    }

    @Test("default parameters reserve trailing masks in blocks of 31")
    func defaultBlocks() {
        let small = LeanComposeMaskPlanner.authoritativePlan(paramCount: 4, hasDefault: true, maskCount: 2)
        #expect(small?.changes == 1 && small?.defaults == 1)
        let large = LeanComposeMaskPlanner.authoritativePlan(paramCount: 40, hasDefault: true, maskCount: 3)
        #expect(large?.changes == 1 && large?.defaults == 2)
    }

    @Test("mask count not exceeding defaults is rejected")
    func insufficientMasks() {
        #expect(LeanComposeMaskPlanner.authoritativePlan(paramCount: 4, hasDefault: true, maskCount: 1) == nil)
        #expect(LeanComposeMaskPlanner.authoritativePlan(paramCount: 4, hasDefault: false, maskCount: 0) == nil)
    }

    @Test("Generated word op resolves directly through the typed dispatch")
    func directGeneratedWordOp() {
        let result = LeanParser.runWordBatch([ComposeMaskPlanInput(paramCount: 3, hasDefault: 1, maskCount: 2)])?.first
        #expect(result != nil)
        #expect(result?.valid == 1)
    }
}
