#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct ExplicitImportTierLeanMigrationTests {
    private func importFact(
        _ path: [UInt64],
        alias: UInt64? = nil,
        wildcard: Bool = false
    ) -> LeanExplicitImportTierImportFact {
        LeanExplicitImportTierImportFact(path: path, aliasName: alias, isWildcard: wildcard)
    }

    private func candidate(
        _ fqName: [UInt64],
        topLevel: Bool = true,
        functionalFit: Bool = false,
        probeViable: Bool = false
    ) -> LeanExplicitImportTierCandidateFact {
        LeanExplicitImportTierCandidateFact(
            fqName: fqName,
            isTopLevelNonExtensionFunction: topLevel,
            functionalLiteralFit: functionalFit,
            probeViable: probeViable
        )
    }

    private func facts(
        imports: [LeanExplicitImportTierImportFact],
        candidates: [LeanExplicitImportTierCandidateFact],
        implicitMembers: Bool = false,
        functionalLiteral: Bool = false
    ) -> LeanExplicitImportTierFacts {
        LeanExplicitImportTierFacts(
            packagePath: [1],
            calleeName: 2,
            hasApplicableImplicitMembers: implicitMembers,
            hasFunctionalLiteralArgs: functionalLiteral,
            imports: imports,
            candidates: candidates
        )
    }

    @Test
    func typedBridgePrefersViableExplicitImportOverSamePackage() throws {
        var input = facts(
            imports: [importFact([3, 2])],
            candidates: [candidate([1, 2], probeViable: true), candidate([3, 2], probeViable: true)]
        )
        #expect(try #require(LeanParser.explicitImportTierSelection(facts: input, phase: .structural)) == .candidates([1]))
        input.candidates[1].probeViable = true
        #expect(try #require(LeanParser.explicitImportTierSelection(facts: input, phase: .finalSelection)) == .candidates([1]))
    }

    @Test
    func typedBridgeMatchesAliasButNotWildcard() throws {
        let aliased = facts(
            imports: [importFact([3, 9], alias: 2)],
            candidates: [candidate([1, 2]), candidate([3, 9], probeViable: true)]
        )
        #expect(try #require(LeanParser.explicitImportTierSelection(facts: aliased, phase: .structural)) == .candidates([1]))

        let wildcard = facts(
            imports: [importFact([3], wildcard: true)],
            candidates: [candidate([1, 2]), candidate([3, 2], probeViable: true)]
        )
        #expect(try #require(LeanParser.explicitImportTierSelection(facts: wildcard, phase: .structural)) == .fallback)
    }

    @Test
    func typedBridgeKeepsImplicitMemberAndMixedCandidateFallbacks() throws {
        let implicit = facts(
            imports: [importFact([3, 2])],
            candidates: [candidate([1, 2]), candidate([3, 2], probeViable: true)],
            implicitMembers: true
        )
        #expect(try #require(LeanParser.explicitImportTierSelection(facts: implicit, phase: .structural)) == .fallback)

        let mixed = facts(
            imports: [importFact([3, 2])],
            candidates: [
                candidate([1, 2]),
                candidate([3, 2], probeViable: true),
                candidate([4, 2], topLevel: false, probeViable: true),
            ]
        )
        #expect(try #require(LeanParser.explicitImportTierSelection(facts: mixed, phase: .structural)) == .fallback)
    }

    @Test
    func typedBridgeFoldsFunctionalLiteralAndOverloadProbeFacts() throws {
        var input = facts(
            imports: [importFact([3, 2])],
            candidates: [
                candidate([3, 2]),
                candidate([1, 2], probeViable: true),
                candidate([3, 2], functionalFit: true, probeViable: true),
            ],
            functionalLiteral: true
        )
        #expect(try #require(LeanParser.explicitImportTierSelection(facts: input, phase: .applicability)) == .candidates([2]))
        #expect(try #require(LeanParser.explicitImportTierSelection(facts: input, phase: .finalSelection)) == .candidates([2]))

        input.candidates[2].probeViable = false
        #expect(try #require(LeanParser.explicitImportTierSelection(facts: input, phase: .finalSelection)) == .fallback)
    }

    @Test
    func typedBridgePreservesDuplicateCandidateOrder() throws {
        let input = facts(
            imports: [importFact([3, 2]), importFact([3, 2])],
            candidates: [
                candidate([3, 2], probeViable: true),
                candidate([1, 2], probeViable: true),
                candidate([3, 2]),
            ]
        )
        #expect(try #require(LeanParser.explicitImportTierSelection(facts: input, phase: .finalSelection)) == .candidates([0, 2]))
    }
}
#endif
