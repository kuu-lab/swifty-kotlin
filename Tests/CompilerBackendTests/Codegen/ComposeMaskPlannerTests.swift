import Foundation
@testable import CompilerCore
import Testing

@Suite("Compose mask planner")
struct ComposeMaskPlannerTests {
    @Test("lean and legacy plans agree across the input space")
    func exhaustivePlanParity() {
        var checked = 0
        for paramCount in 0 ... 40 {
            for hasDefault in [false, true] {
                for maskCount in 0 ... 5 {
                    let lean = LeanComposeMaskPlanner.plan(paramCount: paramCount, hasDefault: hasDefault, maskCount: maskCount)
                    let legacy = LeanComposeMaskPlanner.fallbackPlan(paramCount: paramCount, hasDefault: hasDefault, maskCount: maskCount)
                    switch (lean, legacy) {
                    case let (.some(.some(l)), .some(g)):
                        #expect(l.changes == g.changes && l.defaults == g.defaults)
                        if l.changes == g.changes && l.defaults == g.defaults { checked += 1 }
                    case (.some(.none), .none):
                        checked += 1
                    case (.none, _):
                        Issue.record("lean planner unavailable")
                    default:
                        Issue.record("lean/legacy mismatch at paramCount=\(paramCount) hasDefault=\(hasDefault) maskCount=\(maskCount)")
                    }
                }
            }
        }
        #expect(checked > 200)
    }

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

private extension LeanComposeMaskPlanner {
    static func fallbackPlan(paramCount: Int, hasDefault: Bool, maskCount: Int) -> (changes: Int, defaults: Int)? {
        let defaults = hasDefault ? (paramCount + 30) / 31 : 0
        guard maskCount > defaults else { return nil }
        return (changes: maskCount - defaults, defaults: defaults)
    }
}
