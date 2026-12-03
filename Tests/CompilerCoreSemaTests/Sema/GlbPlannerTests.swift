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
    @Test("Missing generated binding disables only this feature")
    func missingSymbolResolution() {
        var resolutions = 0
        let scalar = GlbDecisionScalar { _ in
            resolutions += 1
            return nil
        }
        #expect(scalar == nil)
        #expect(resolutions == 1)
        #expect(GlbDecisionScalar(resolve: LeanParser.resolveFeatureSymbol) != nil)
    }

    @Test("Generated scalar binding resolves directly")
    func directGeneratedBinding() {
        let scalar = GlbDecisionScalar(resolve: LeanParser.resolveFeatureSymbol)
        #expect(scalar != nil)
        let input = GlbDecisionInput(isEmpty: 0, allEqual: 0, containsNothing: 0, containsNullableNothing: 0, nullableNothingSubsumesAll: 0)
        #expect(scalar?.call(input)?.tag == 4)
        let single = GlbDecisionInput(isEmpty: 0, allEqual: 1, containsNothing: 0, containsNullableNothing: 0, nullableNothingSubsumesAll: 0)
        #expect(scalar?.call(single)?.tag == 1)
    }

}
