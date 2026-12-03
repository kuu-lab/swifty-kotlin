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
