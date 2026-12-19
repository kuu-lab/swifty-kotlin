import Foundation

enum LeanSequenceAsSequencePlanner {
    typealias Action = LeanBindings.SequenceAsSequenceAction

    struct Input {
        let isAsSequence: Bool
        let argumentCount: Int
        let receiverHasTrackedClassification: Bool
        let receiverArrayTracked: Bool
        let receiverListTracked: Bool
        let receiverStaticKind: CollectionLiteralTrackedStaticTypeKind?
        let sourceBackedSymbol: Bool
        let receiverRuntimeBox: Bool
        let symbolResolved: Bool
        let externalLinkNameIsEmpty: Bool
        let resultExists: Bool
    }

    struct Decision: Equatable {
        let action: Action
        let trackReceiverStaticKind: Bool
        let trackSequenceResult: Bool
    }

    static func authoritativeDecision(_ input: Input) -> Decision {
        guard let output = LeanParser.sequenceAsSequenceDecision(SequenceAsSequenceDecisionInput(
            isAsSequence: input.isAsSequence,
            argumentCount: UInt8(clamping: input.argumentCount),
            receiverHasTrackedClassification: input.receiverHasTrackedClassification,
            receiverArrayTracked: input.receiverArrayTracked,
            receiverListTracked: input.receiverListTracked,
            receiverStaticKind: staticKind(input.receiverStaticKind),
            sourceBackedSymbol: input.sourceBackedSymbol,
            receiverRuntimeBox: input.receiverRuntimeBox,
            symbolResolved: input.symbolResolved,
            externalLinkNameIsEmpty: input.externalLinkNameIsEmpty,
            resultExists: input.resultExists
        )) else {
            preconditionFailure("Lean did not return a valid asSequence lowering decision")
        }
        return Decision(
            action: output.action,
            trackReceiverStaticKind: output.trackReceiverStaticKind,
            trackSequenceResult: output.trackSequenceResult
        )
    }

    private static func staticKind(
        _ kind: CollectionLiteralTrackedStaticTypeKind?
    ) -> LeanBindings.SequenceAsSequenceStaticKind {
        switch kind {
        case .list: .list
        case .set: .set
        case .map: .map
        case .array: .array
        case .sequence: .sequence
        case .string: .string
        case nil: .unknown
        }
    }
}
