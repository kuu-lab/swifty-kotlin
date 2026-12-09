@testable import CompilerCore
import Testing

@Suite
struct LeanDiamondOverrideTests {
    @Test func superclassConflictKeepsDeeperAndRepeatedUncoveredProviders() {
        let covered = provider(implementation: 3, branch: 10, owner: 20, concrete: true)
        let abstract = provider(implementation: 4, branch: 10, owner: 21)
        let deeper = provider(implementation: 5, branch: 11, owner: 22, depth: 2, concrete: true)
        let repeated = provider(implementation: 5, branch: 12, owner: 22, depth: 2, concrete: true)
        let bucket = LeanDiamondOverride.Bucket(
            superclassMembers: [id(2), id(1)],
            coveredInterfaces: [id(20)],
            providers: [covered, abstract, deeper, repeated]
        )

        let decisions = LeanDiamondOverride.decide(buckets: [bucket], inheritedInterfaces: [:])

        #expect(decisions == [.init(kind: .superclass, providerIDs: [id(2), id(1), id(4), id(5), id(5)])])
    }

    @Test func interfaceConflictsRequireDistinctNearestImplementationsAndBranches() {
        let defaultProvider = provider(implementation: 1, branch: 11, owner: 20, concrete: true)
        let sharedAcrossBranches = provider(implementation: 1, branch: -1, owner: 20, concrete: true)
        let otherOnSameBranch = provider(implementation: 2, branch: 11, owner: 21)
        let otherOnDifferentBranch = provider(implementation: 2, branch: -1, owner: 21)
        let deeper = provider(implementation: 3, branch: 12, owner: 22, depth: 1, concrete: true)
        let buckets = [
            [defaultProvider, sharedAcrossBranches, deeper],
            [defaultProvider, otherOnSameBranch, deeper],
            [defaultProvider, otherOnDifferentBranch, deeper],
            [otherOnSameBranch, otherOnDifferentBranch, deeper],
        ].map {
            LeanDiamondOverride.Bucket(superclassMembers: [], coveredInterfaces: [], providers: $0)
        }

        let decisions = LeanDiamondOverride.decide(buckets: buckets, inheritedInterfaces: [:])

        #expect(decisions == [nil, nil, .init(kind: .interfaces, providerIDs: [id(-1), id(11)]), nil])
    }

    @Test func coveredAbstractOverrideStillShadowsItsAncestor() {
        let ancestor = provider(implementation: 1, branch: 10, owner: 20, concrete: true)
        let overriding = provider(implementation: 2, branch: 11, owner: 21, override: true)
        let bucket = LeanDiamondOverride.Bucket(
            superclassMembers: [id(3)],
            coveredInterfaces: [id(21)],
            providers: [ancestor, overriding]
        )

        let decisions = LeanDiamondOverride.decide(
            buckets: [bucket], inheritedInterfaces: [id(21): [id(20)]]
        )

        #expect(decisions == [nil])
    }

    private func id(_ value: Int32) -> SymbolID {
        SymbolID(rawValue: value)
    }

    private func provider(
        implementation: Int32, branch: Int32, owner: Int32, depth: Int = 0,
        concrete: Bool = false, override: Bool = false
    ) -> LeanDiamondOverride.InterfaceProvider {
        .init(
            implementationID: id(implementation),
            directInterfaceID: id(branch),
            ownerInterfaceID: id(owner),
            inheritanceDepth: depth,
            isConcrete: concrete,
            isOverride: override
        )
    }
}
