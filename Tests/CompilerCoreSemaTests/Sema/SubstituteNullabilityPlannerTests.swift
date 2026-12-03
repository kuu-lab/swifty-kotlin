import Testing
@testable import CompilerCore

@Suite("Substitute nullability planner")
struct SubstituteNullabilityPlannerTests {
    private typealias Outcome = LeanSubstituteNullabilityPlanner.Outcome
    private typealias Nullability = LeanSubstituteNullabilityPlanner.ParamNullability

    @Test("Authoritative decision matches fallback on the full input product")
    func parityWithFallback() {
        for hasCapture in [false, true] {
            for hasEntry in [false, true] {
                for nullability in [Nullability.nullable, .platformType, .nonNull] {
                    for concreteNullable in [false, true] {
                        let lean = LeanSubstituteNullabilityPlanner.decide(
                            hasCapture: hasCapture, hasEntry: hasEntry,
                            nullability: nullability, concreteNullable: concreteNullable
                        )
                        let legacy = LeanSubstituteNullabilityPlanner.fallback(
                            hasCapture: hasCapture, hasEntry: hasEntry,
                            nullability: nullability, concreteNullable: concreteNullable
                        )
                        #expect(lean == legacy, "\(hasCapture) \(hasEntry) \(nullability) \(concreteNullable)")
                    }
                }
            }
        }
    }

    @Test("Unspecified free variables and captures are preserved; the table adjusts per nullability")
    func structuralProperties() {
        #expect(LeanSubstituteNullabilityPlanner.decide(hasCapture: false, hasEntry: false, nullability: .nonNull, concreteNullable: false) == .original)
        #expect(LeanSubstituteNullabilityPlanner.decide(hasCapture: true, hasEntry: true, nullability: .nullable, concreteNullable: false) == .original)
        #expect(LeanSubstituteNullabilityPlanner.decide(hasCapture: false, hasEntry: true, nullability: .nullable, concreteNullable: false) == .wrapNullable)
        #expect(LeanSubstituteNullabilityPlanner.decide(hasCapture: false, hasEntry: true, nullability: .platformType, concreteNullable: true) == .useConcretePlain)
        #expect(LeanSubstituteNullabilityPlanner.decide(hasCapture: false, hasEntry: true, nullability: .platformType, concreteNullable: false) == .adjustToPlatform)
        #expect(LeanSubstituteNullabilityPlanner.decide(hasCapture: false, hasEntry: true, nullability: .nonNull, concreteNullable: true) == .useConcreteNonNull)
    }
    @Test("Missing generated binding disables only this feature")
    func missingSymbolResolution() {
        var resolutions = 0
        let scalar = SubstituteNullabilityScalar { _ in
            resolutions += 1
            return nil
        }
        #expect(scalar == nil)
        #expect(resolutions == 1)
        #expect(SubstituteNullabilityScalar(resolve: LeanParser.resolveFeatureSymbol) != nil)
    }

    @Test("Generated scalar binding resolves directly")
    func directGeneratedBinding() {
        let scalar = SubstituteNullabilityScalar(resolve: LeanParser.resolveFeatureSymbol)
        #expect(scalar != nil)
        #expect(scalar?.call(SubstituteNullabilityInput(hasCapture: 0, hasEntry: 1, nullability: 0, concreteNullable: 0))?.outcome == 1)
    }

}

private extension LeanSubstituteNullabilityPlanner {
    static func fallback(
        hasCapture: Bool, hasEntry: Bool,
        nullability: ParamNullability, concreteNullable: Bool
    ) -> Outcome {
        guard !hasCapture, hasEntry else { return .original }
        switch nullability {
        case .nullable: return .wrapNullable
        case .platformType: return concreteNullable ? .useConcretePlain : .adjustToPlatform
        case .nonNull: return .useConcreteNonNull
        }
    }
}
