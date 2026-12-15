import Foundation

enum LeanSequenceAsSequencePlanner {
    enum Action: UInt8, Equatable {
        case notApplicable = 0
        case deferToSource = 1
        case arrayBridge = 2
        case listBridge = 3
        case preserveUnboundCall = 4
        case preserveResolvedCall = 5
        case preserveResolvedUnlinkedCall = 6
    }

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
        let flags = (input.isAsSequence ? 1 : 0)
            | (input.receiverHasTrackedClassification ? 1 << 1 : 0)
            | (input.receiverArrayTracked ? 1 << 2 : 0)
            | (input.receiverListTracked ? 1 << 3 : 0)
            | (input.sourceBackedSymbol ? 1 << 4 : 0)
            | (input.receiverRuntimeBox ? 1 << 5 : 0)
            | (input.symbolResolved ? 1 << 6 : 0)
            | (input.externalLinkNameIsEmpty ? 1 << 7 : 0)
            | (input.resultExists ? 1 << 8 : 0)
        let staticKind = staticKindTag(input.receiverStaticKind)
        guard let output = LeanParser.sequenceAsSequenceDecision(
            flags: UInt64(flags),
            argumentCount: UInt8(clamping: input.argumentCount),
            receiverStaticKind: staticKind
        ),
              let action = Action(rawValue: output.action)
        else {
            preconditionFailure("Lean did not return a valid asSequence lowering decision")
        }
        return Decision(
            action: action,
            trackReceiverStaticKind: output.trackReceiverStaticKind != 0,
            trackSequenceResult: output.trackSequenceResult != 0
        )
    }

    private static func staticKindTag(_ kind: CollectionLiteralTrackedStaticTypeKind?) -> UInt8 {
        switch kind {
        case .list: 1
        case .set: 2
        case .map: 3
        case .array: 4
        case .sequence: 5
        case .string: 6
        case nil: 0
        }
    }
}
