#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct InheritedNestedClassifiersLeanMigrationTests {
    private let kindClass: UInt64 = 1
    private let visibilityPublic: UInt64 = 0
    private let visibilityPrivate: UInt64 = 1
    private let visibilityProtected: UInt64 = 3

    private func candidate(
        _ symbol: UInt64,
        parent: UInt64?,
        visibility: UInt64,
        externallyAccessible: Bool,
        isExpect: Bool = false,
        hasActual: Bool = false
    ) -> InheritedNestedClassifierCandidateFacts {
        InheritedNestedClassifierCandidateFacts(
            symbol: symbol,
            kind: kindClass,
            parent: parent,
            isExpect: isExpect,
            hasActual: hasActual,
            visibility: visibility,
            externallyAccessible: externallyAccessible
        )
    }

    @Test
    func leanBridgeReportsFirstTierMatchAndVisited() throws {
        let outcome = LeanParser.inheritedNestedClassifierTier(
            visited: [],
            owners: [InheritedNestedClassifierOwnerFacts(
                symbol: 200,
                supers: [],
                candidates: [candidate(300, parent: 200, visibility: visibilityPublic, externallyAccessible: true)]
            )]
        )
        #expect(outcome.found == [300])
        #expect(outcome.nextOwners == [])
        #expect(Set(outcome.visited) == [200])
    }

    @Test
    func leanBridgeExpandsInaccessibleOnlyOwnerAndSkipsVisited() throws {
        let first = LeanParser.inheritedNestedClassifierTier(
            visited: [],
            owners: [InheritedNestedClassifierOwnerFacts(
                symbol: 200,
                supers: [(symbol: 400, kind: kindClass)],
                candidates: [candidate(300, parent: 200, visibility: visibilityPrivate, externallyAccessible: false)]
            )]
        )
        #expect(first.found == [])
        #expect(first.nextOwners == [400])

        let skipped = LeanParser.inheritedNestedClassifierTier(
            visited: first.visited,
            owners: [InheritedNestedClassifierOwnerFacts(
                symbol: 200,
                supers: [(symbol: 400, kind: kindClass)],
                candidates: [candidate(300, parent: 200, visibility: visibilityPublic, externallyAccessible: true)]
            )]
        )
        #expect(skipped.found == [])
        #expect(skipped.nextOwners == [])
    }

    @Test
    func leanBridgeFiltersExpectWithActualAndTreatsProtectedAsAccessible() throws {
        let outcome = LeanParser.inheritedNestedClassifierTier(
            visited: [],
            owners: [InheritedNestedClassifierOwnerFacts(
                symbol: 200,
                supers: [],
                candidates: [
                    candidate(300, parent: 200, visibility: visibilityPublic, externallyAccessible: true, isExpect: true, hasActual: true),
                    candidate(301, parent: 200, visibility: visibilityProtected, externallyAccessible: false),
                ]
            )]
        )
        #expect(outcome.found == [301])
    }

    @Test
    func leanBridgeKeepsSameTierPendingThenLookupOrder() throws {
        let outcome = LeanParser.inheritedNestedClassifierTier(
            visited: [],
            owners: [
                InheritedNestedClassifierOwnerFacts(
                    symbol: 200,
                    supers: [],
                    candidates: [
                        candidate(300, parent: 200, visibility: visibilityPublic, externallyAccessible: true),
                        candidate(301, parent: 200, visibility: visibilityPublic, externallyAccessible: true),
                    ]
                ),
                InheritedNestedClassifierOwnerFacts(
                    symbol: 400,
                    supers: [],
                    candidates: [candidate(500, parent: 400, visibility: visibilityPublic, externallyAccessible: true)]
                ),
            ]
        )
        #expect(outcome.found == [300, 301, 500])
    }

    @Test
    func leanBridgeRoundTripsNegativeSymbolWords() throws {
        // Synthetic symbols carry negative raw values; sign-extended into
        // the word transport they must survive the round trip bit-exactly
        // and still compare equal inside the selection rule.
        let ownerWord = UInt64(bitPattern: Int64(Int32(-5)))
        let candidateWord = UInt64(bitPattern: Int64(Int32(-7)))
        let outcome = LeanParser.inheritedNestedClassifierTier(
            visited: [],
            owners: [InheritedNestedClassifierOwnerFacts(
                symbol: ownerWord,
                supers: [],
                candidates: [candidate(candidateWord, parent: ownerWord, visibility: visibilityPublic, externallyAccessible: true)]
            )]
        )
        #expect(outcome.found == [candidateWord])
        #expect(Set(outcome.visited) == [ownerWord])
    }

    @Test
    func leanBridgeTreatsMissingParentAsNoMatchEvenWithCollidingWord() throws {
        let outcome = LeanParser.inheritedNestedClassifierTier(
            visited: [],
            owners: [InheritedNestedClassifierOwnerFacts(
                symbol: 200,
                supers: [],
                candidates: [candidate(300, parent: nil, visibility: visibilityPublic, externallyAccessible: true)]
            )]
        )
        #expect(outcome.found == [])
    }

    @Test
    func firstTierInheritedNestedConstructorResolves() throws {
        let ctx = try semaContext(from: """
        open class Base { class Entry(val inner: Int) }
        class Child : Base() {
            fun construct(): Int = Entry(1).inner
        }
        """, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func grandparentTierIsReachedWhenParentDeclaresNoNestedClassifier() throws {
        let ctx = try semaContext(from: """
        open class GrandBase { class Entry(val inner: Int) }
        open class Base : GrandBase()
        class Child : Base() {
            fun construct(): Int = Entry(1).inner
        }
        """, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func nearerTierShadowsDeeperTierForSameNestedName() throws {
        let ctx = try semaContext(from: """
        open class GrandBase { class Entry(val deep: String) }
        open class Base : GrandBase() { class Entry(val inner: Int) }
        class Child : Base() {
            fun construct(): Int = Entry(1).inner
        }
        """, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func privateOnlyTierContinuesIntoGrandparent() throws {
        let ctx = try semaContext(from: """
        open class GrandBase { class Entry(val inner: Int) }
        open class Base : GrandBase() { private class Entry(val secret: String) }
        class Child : Base() {
            fun construct(): Int = Entry(1).inner
        }
        """, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func protectedNestedClassifierIsAccessibleFromSubclass() throws {
        let ctx = try semaContext(from: """
        open class Base { protected class Entry(val inner: Int) }
        class Child : Base() {
            fun construct(): Int = Entry(1).inner
        }
        """, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.diagnostics.diagnostics)")
    }
}
#endif
