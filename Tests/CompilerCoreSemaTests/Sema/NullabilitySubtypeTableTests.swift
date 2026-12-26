#if canImport(Testing)
import Dispatch
@testable import CompilerCore
import Testing

@Suite
struct NullabilitySubtypeTableTests {
    @Test
    func immutableTableMatchesLinkedLeanForAllPairsConcurrently() {
        let tags: [Nullability] = [.nonNull, .nullable, .platformType]
        // Include the first table access in concurrent callers.
        DispatchQueue.concurrentPerform(iterations: 90) { index in
            let i = (index / 3) % 3
            let j = index % 3
            #expect(LeanNullabilitySubtypePlanner.accepted(lhs: tags[i], rhs: tags[j])
                == (i != 1 || j != 0))
        }
        // Query the underlying linked Lean scalar, not the cached planner.
        let leanTags: [LeanBindings.Nullability] = [.nonNull, .nullable, .platformType]
        for i in tags.indices {
            for j in tags.indices {
                let expected = LeanParser.nullabilitySubtypeDecision(lhs: leanTags[i], rhs: leanTags[j])
                #expect(expected != nil)
                #expect(LeanNullabilitySubtypePlanner.accepted(lhs: tags[i], rhs: tags[j]) == expected)
            }
        }

    }

    @Test
    func ordinaryStructuralPrimitiveSubtypingKeepsNullabilityRelation() {
        let types = TypeSystem()
        let tags: [Nullability] = [.nonNull, .nullable, .platformType]
        for lhs in tags {
            for rhs in tags {
                let left = types.withNullability(lhs, for: types.intType)
                let right = types.withNullability(rhs, for: types.intType)
                #expect(types.isSubtype(left, right) == (lhs != .nullable || rhs != .nonNull))
            }
        }
    }
}
#endif
