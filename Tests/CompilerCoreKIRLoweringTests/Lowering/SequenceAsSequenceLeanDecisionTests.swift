#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct SequenceAsSequenceLeanDecisionTests {
    private func decide(
        isAsSequence: Bool = true,
        argumentCount: Int = 1,
        receiverHasTrackedClassification: Bool = false,
        receiverArrayTracked: Bool = false,
        receiverListTracked: Bool = false,
        receiverStaticKind: CollectionLiteralTrackedStaticTypeKind? = nil,
        sourceBackedSymbol: Bool = false,
        receiverRuntimeBox: Bool = false,
        symbolResolved: Bool = false,
        externalLinkNameIsEmpty: Bool = false,
        resultExists: Bool = true
    ) -> LeanSequenceAsSequencePlanner.Decision {
        LeanSequenceAsSequencePlanner.authoritativeDecision(.init(
            isAsSequence: isAsSequence,
            argumentCount: argumentCount,
            receiverHasTrackedClassification: receiverHasTrackedClassification,
            receiverArrayTracked: receiverArrayTracked,
            receiverListTracked: receiverListTracked,
            receiverStaticKind: receiverStaticKind,
            sourceBackedSymbol: sourceBackedSymbol,
            receiverRuntimeBox: receiverRuntimeBox,
            symbolResolved: symbolResolved,
            externalLinkNameIsEmpty: externalLinkNameIsEmpty,
            resultExists: resultExists
        ))
    }

    @Test
    func unresolvedPrimitiveArrayUsesArrayBridgeAndTracksSequenceResult() {
        let decision = decide(receiverStaticKind: .array)

        #expect(decision.action == .arrayBridge)
        #expect(decision.trackReceiverStaticKind)
        #expect(decision.trackSequenceResult)
    }

    @Test
    func trackedListHandleUsesListBridgeAndTracksSequenceResult() {
        let decision = decide(
            receiverHasTrackedClassification: true,
            receiverListTracked: true
        )

        #expect(decision.action == .listBridge)
        #expect(!decision.trackReceiverStaticKind)
        #expect(decision.trackSequenceResult)
    }

    @Test
    func sourceBackedIterableAndSequenceCallsStayOnKotlinImplementation() {
        let staticKinds: [CollectionLiteralTrackedStaticTypeKind?] = [nil, .sequence]
        for staticKind in staticKinds {
            let decision = decide(
                receiverStaticKind: staticKind,
                sourceBackedSymbol: true,
                symbolResolved: true,
                externalLinkNameIsEmpty: true
            )

            #expect(decision.action == .deferToSource)
            #expect(!decision.trackSequenceResult)
        }
    }

    @Test
    func sourceBackedSameNamedArrayMethodIsNotRewrittenToBridge() {
        let decision = decide(
            receiverStaticKind: .array,
            sourceBackedSymbol: true,
            symbolResolved: true,
            externalLinkNameIsEmpty: true
        )

        #expect(decision.action == .deferToSource)
        #expect(!decision.trackReceiverStaticKind)
        #expect(!decision.trackSequenceResult)
    }

    @Test
    func unresolvedSameNameWithoutCollectionTypeRemainsUnboundCall() {
        let decision = decide()

        #expect(decision.action == .preserveUnboundCall)
        #expect(!decision.trackSequenceResult)
    }

    @Test
    func resolvedCallWithEmptyExternalNameRemainsUnlinkedCall() {
        let decision = decide(
            symbolResolved: true,
            externalLinkNameIsEmpty: true
        )

        #expect(decision.action == .preserveResolvedUnlinkedCall)
        #expect(!decision.trackSequenceResult)
    }

    @Test
    func callWithoutResultDoesNotCreateSequenceTrackingSlot() {
        let decision = decide(
            receiverStaticKind: .array,
            resultExists: false
        )

        #expect(decision.action == .arrayBridge)
        #expect(!decision.trackSequenceResult)
    }

    @Test
    func unrelatedNameOrArityIsNotHandledAsSequenceConversion() {
        #expect(decide(isAsSequence: false).action == .notApplicable)
        #expect(decide(argumentCount: 2).action == .notApplicable)
    }
}
#endif
