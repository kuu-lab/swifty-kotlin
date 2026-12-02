import Testing
@testable import CompilerCore

@Suite("GLB decision planner")
struct GlbPlannerTests {
    private typealias Result = LeanGlbPlanner.Result

    private func fallback(
        isEmpty: Bool, allEqual: Bool, containsNothing: Bool,
        containsNullableNothing: Bool, nullableNothingSubsumesAll: Bool
    ) -> Result {
        if isEmpty { return .errorType }
        if allEqual { return .singleType }
        if containsNothing {
            if containsNullableNothing && nullableNothingSubsumesAll { return .nullableNothing }
            return .nothing
        }
        return .intersection
    }

    @Test("Authoritative decision matches fallback on every input combination")
    func parityWithFallback() {
        for isEmpty in [false, true] {
            for allEqual in [false, true] {
                for containsNothing in [false, true] {
                    for containsNullableNothing in [false, true] {
                        for subsumes in [false, true] {
                            let lean = LeanGlbPlanner.decide(
                                isEmpty: isEmpty, allEqual: allEqual, containsNothing: containsNothing,
                                containsNullableNothing: containsNullableNothing,
                                nullableNothingSubsumesAll: subsumes
                            )
                            let legacy = fallback(
                                isEmpty: isEmpty, allEqual: allEqual, containsNothing: containsNothing,
                                containsNullableNothing: containsNullableNothing,
                                nullableNothingSubsumesAll: subsumes
                            )
                            #expect(lean == legacy, "\(isEmpty) \(allEqual) \(containsNothing) \(containsNullableNothing) \(subsumes)")
                        }
                    }
                }
            }
        }
    }

    @Test("Empty yields error, homogeneous dominates, intersection is the fallthrough")
    func structuralProperties() {
        #expect(LeanGlbPlanner.decide(
            isEmpty: true, allEqual: false, containsNothing: false,
            containsNullableNothing: false, nullableNothingSubsumesAll: false
        ) == .errorType)
        #expect(LeanGlbPlanner.decide(
            isEmpty: false, allEqual: true, containsNothing: true,
            containsNullableNothing: true, nullableNothingSubsumesAll: true
        ) == .singleType)
        #expect(LeanGlbPlanner.decide(
            isEmpty: false, allEqual: false, containsNothing: true,
            containsNullableNothing: true, nullableNothingSubsumesAll: true
        ) == .nullableNothing)
        #expect(LeanGlbPlanner.decide(
            isEmpty: false, allEqual: false, containsNothing: false,
            containsNullableNothing: true, nullableNothingSubsumesAll: true
        ) == .intersection)
    }
}
