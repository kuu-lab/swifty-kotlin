import Foundation

extension LeanParser {
    private static let sequenceAccumulationRewriteScalarBinding: SequenceAccumulationRewritePlanScalar? = {
        SequenceAccumulationRewritePlanScalar(resolve: resolveFeatureSymbol)
    }()

    static func sequenceAccumulationRewriteDecision(
        operationCode: UInt8,
        isTrackedRuntimeSequence: Bool,
        argumentCount: UInt8
    ) -> SequenceAccumulationRewritePlanResult? {
        sequenceAccumulationRewriteScalarBinding?.call(
            SequenceAccumulationRewritePlanInput(
                operationCode: operationCode,
                isTrackedRuntimeSequence: isTrackedRuntimeSequence,
                argumentCount: argumentCount
            )
        )
    }
}
