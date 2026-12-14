import Foundation

extension LeanParser {
    private static let sequenceAsSequenceDecisionScalarBinding: SequenceAsSequenceDecisionScalar? = {
        SequenceAsSequenceDecisionScalar(resolve: resolveFeatureSymbol)
    }()

    static func sequenceAsSequenceDecision(
        flags: UInt64,
        argumentCount: UInt8,
        receiverStaticKind: UInt8
    ) -> SequenceAsSequenceDecisionResult? {
        sequenceAsSequenceDecisionScalarBinding?.call(
            SequenceAsSequenceDecisionInput(
                flags: flags,
                argumentCount: argumentCount,
                receiverStaticKind: receiverStaticKind
            )
        )
    }
}
