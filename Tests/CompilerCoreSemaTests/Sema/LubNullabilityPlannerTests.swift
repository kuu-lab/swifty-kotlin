import Testing
@testable import CompilerCore

@Suite("Lub nullability planner")
struct LubNullabilityPlannerTests {
    @Test("Authoritative decision matches fallback on every input combination")
    func parityWithFallback() {
        for anyMarked in [false, true] {
            for anyCapable in [false, true] {
                for baseCapable in [false, true] {
                    let lean = LeanLubNullabilityPlanner.shouldWrap(anyMarked: anyMarked, anyCapable: anyCapable, baseCapable: baseCapable)
                    let legacy = LeanLubNullabilityPlanner.fallback(anyMarked: anyMarked, anyCapable: anyCapable, baseCapable: baseCapable)
                    #expect(lean == legacy, "\(anyMarked) \(anyCapable) \(baseCapable)")
                }
            }
        }
    }

    @Test("Marked inputs always wrap; capability-only inputs defer to the base")
    func structuralProperties() {
        #expect(!LeanLubNullabilityPlanner.shouldWrap(anyMarked: false, anyCapable: false, baseCapable: false))
        #expect(LeanLubNullabilityPlanner.shouldWrap(anyMarked: true, anyCapable: false, baseCapable: true))
        #expect(!LeanLubNullabilityPlanner.shouldWrap(anyMarked: false, anyCapable: true, baseCapable: true))
        #expect(LeanLubNullabilityPlanner.shouldWrap(anyMarked: false, anyCapable: true, baseCapable: false))
    }
}

private extension LeanLubNullabilityPlanner {
    static func fallback(anyMarked: Bool, anyCapable: Bool, baseCapable: Bool) -> Bool {
        if !anyMarked && !anyCapable { return false }
        if !anyMarked && baseCapable { return false }
        return true
    }
}
