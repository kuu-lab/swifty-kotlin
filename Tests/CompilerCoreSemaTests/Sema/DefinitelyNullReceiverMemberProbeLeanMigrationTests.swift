#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct DefinitelyNullReceiverMemberProbeLeanMigrationTests {
    @Test
    func nullnessGateRequiresUnsafeNullableNothingReceiverBeforeDeclaredLookup() {
        #expect(
            LeanParser.definitelyNullReceiverNullnessAction(
                safeCall: false,
                lookupReceiverIsNullableNothing: false
            ) == .none
        )
        #expect(
            LeanParser.definitelyNullReceiverNullnessAction(
                safeCall: true,
                lookupReceiverIsNullableNothing: true
            ) == .none
        )
        #expect(
            LeanParser.definitelyNullReceiverNullnessAction(
                safeCall: false,
                lookupReceiverIsNullableNothing: true
            ) == .queryDeclaredType
        )
    }

    @Test
    func preLookupGateRequiresTheDeclaredTypeReturnedByTheLazyLookup() {
        #expect(LeanParser.definitelyNullReceiverPreLookupAction(hasDeclaredType: false) == .none)
        #expect(LeanParser.definitelyNullReceiverPreLookupAction(hasDeclaredType: true) == .lookupDeclaredMembers)
    }

    @Test
    func candidateSelectionPrefersAccessibleCandidatesAndPreservesTheirOrder() {
        let facts = [
            DefinitelyNullReceiverCandidateFact(hasSymbol: false, accessible: false, isPrivate: false),
            DefinitelyNullReceiverCandidateFact(hasSymbol: true, accessible: false, isPrivate: true),
            DefinitelyNullReceiverCandidateFact(hasSymbol: true, accessible: true, isPrivate: false),
            DefinitelyNullReceiverCandidateFact(hasSymbol: true, accessible: false, isPrivate: false),
            DefinitelyNullReceiverCandidateFact(hasSymbol: true, accessible: true, isPrivate: true),
        ]
        let selection = LeanParser.definitelyNullReceiverCandidateSelection(facts: facts)
        #expect(selection.action == .resolveAccessible)
        #expect(selection.accessibleIndexes == [2, 4])
        #expect(selection.inaccessiblePrivateIndex == nil)
    }

    @Test
    func candidateSelectionUsesFirstInaccessiblePrivateOnlyWhenNoCandidateIsAccessible() {
        let facts = [
            DefinitelyNullReceiverCandidateFact(hasSymbol: true, accessible: false, isPrivate: false),
            DefinitelyNullReceiverCandidateFact(hasSymbol: true, accessible: false, isPrivate: true),
            DefinitelyNullReceiverCandidateFact(hasSymbol: true, accessible: false, isPrivate: true),
        ]
        let selection = LeanParser.definitelyNullReceiverCandidateSelection(facts: facts)
        #expect(selection.action == .inaccessiblePrivate)
        #expect(selection.inaccessiblePrivateIndex == 1)
        #expect(selection.accessibleIndexes.isEmpty)
    }

    @Test
    func candidateSelectionFallsThroughWithoutAccessibleOrInaccessiblePrivateCandidates() {
        let facts = [
            DefinitelyNullReceiverCandidateFact(hasSymbol: false, accessible: false, isPrivate: false),
            DefinitelyNullReceiverCandidateFact(hasSymbol: true, accessible: false, isPrivate: false),
        ]
        let selection = LeanParser.definitelyNullReceiverCandidateSelection(facts: facts)
        #expect(selection.action == .none)
        #expect(selection.inaccessiblePrivateIndex == nil)
        #expect(selection.accessibleIndexes.isEmpty)

        let emptySelection = LeanParser.definitelyNullReceiverCandidateSelection(facts: [])
        #expect(emptySelection.action == .none)
        #expect(emptySelection.inaccessiblePrivateIndex == nil)
        #expect(emptySelection.accessibleIndexes.isEmpty)
    }

    @Test
    func candidateSelectionRejectsMalformedRowEncoding() throws {
        let result = try #require(
            LeanParser.runScan(DefinitelyNullReceiverCandidateSelectionInput(words: [2, 1, 0, 0]))
        )
        #expect(!result.valid)
    }

    @Test
    func resolverOutcomeTreatsChosenOrAmbiguousResolutionAsUnsafeCall() {
        #expect(
            LeanParser.definitelyNullReceiverResolverOutcome(
                chosenCallee: false,
                ambiguousOverloadDiagnostic: false
            ) == .none
        )
        #expect(
            LeanParser.definitelyNullReceiverResolverOutcome(
                chosenCallee: true,
                ambiguousOverloadDiagnostic: false
            ) == .unsafeCall
        )
        #expect(
            LeanParser.definitelyNullReceiverResolverOutcome(
                chosenCallee: false,
                ambiguousOverloadDiagnostic: true
            ) == .unsafeCall
        )
        #expect(
            LeanParser.definitelyNullReceiverResolverOutcome(
                chosenCallee: true,
                ambiguousOverloadDiagnostic: true
            ) == .unsafeCall
        )
    }
}
#endif
