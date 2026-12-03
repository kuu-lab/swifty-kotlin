import Testing
@testable import CompilerCore

@Suite("Nullability subtype planner")
struct NullabilitySubtypePlannerTests {
    private typealias Tag = LeanNullabilitySubtypePlanner.Tag

    @Test("Authoritative decision matches fallback on the full 3x3 lattice")
    func parityWithFallback() {
        for lhs in [Tag.nonNull, .nullable, .platformType] {
            for rhs in [Tag.nonNull, .nullable, .platformType] {
                let lean = LeanNullabilitySubtypePlanner.accepted(lhs: lhs, rhs: rhs)
                let legacy = LeanNullabilitySubtypePlanner.fallback(lhs: lhs, rhs: rhs)
                #expect(lean == legacy, "\(lhs) \(rhs)")
            }
        }
    }

    @Test("Nullable-to-nonNull is the unique rejected pair")
    func latticeProperties() {
        #expect(!LeanNullabilitySubtypePlanner.accepted(lhs: .nullable, rhs: .nonNull))
        #expect(LeanNullabilitySubtypePlanner.accepted(lhs: .nonNull, rhs: .nullable))
        #expect(LeanNullabilitySubtypePlanner.accepted(lhs: .platformType, rhs: .nonNull))
        #expect(LeanNullabilitySubtypePlanner.accepted(lhs: .nonNull, rhs: .platformType))
        #expect(LeanNullabilitySubtypePlanner.accepted(lhs: .nullable, rhs: .nullable))
    }
    @Test("Missing generated binding disables only this feature")
    func missingSymbolResolution() {
        var resolutions = 0
        let scalar = NullabilitySubtypeScalar { _ in
            resolutions += 1
            return nil
        }
        #expect(scalar == nil)
        #expect(resolutions == 1)
        #expect(NullabilitySubtypeScalar(resolve: LeanParser.resolveFeatureSymbol) != nil)
    }

    @Test("Generated scalar binding resolves directly")
    func directGeneratedBinding() {
        let scalar = NullabilitySubtypeScalar(resolve: LeanParser.resolveFeatureSymbol)
        #expect(scalar != nil)
        #expect(scalar?.call(NullabilitySubtypeInput(lhs: 0, rhs: 1))?.tag == 1)
        #expect(scalar?.call(NullabilitySubtypeInput(lhs: 1, rhs: 0))?.tag == 0)
    }

}

private extension LeanNullabilitySubtypePlanner {
    static func fallback(lhs: Tag, rhs: Tag) -> Bool {
        if lhs == rhs { return true }
        if lhs == .nonNull, rhs == .nullable { return true }
        if lhs == .platformType { return true }
        if rhs == .platformType { return true }
        return false
    }
}
