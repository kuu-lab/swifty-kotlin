extension LeanParser {
    private static let sequencePlusMinusRewriteScalarBinding: SequencePlusMinusPlanScalar? = {
        SequencePlusMinusPlanScalar(resolve: resolveFeatureSymbol)
    }()

    static func sequencePlusMinusRewriteDecision(
        operation: UInt8,
        receiverIsTracked: UInt8,
        argument: UInt8,
        hasResult: UInt8
    ) -> SequencePlusMinusPlanResult? {
        sequencePlusMinusRewriteScalarBinding?.call(
            SequencePlusMinusPlanInput(
                operation: operation,
                receiverIsTracked: receiverIsTracked,
                argument: argument,
                hasResult: hasResult
            )
        )
    }
}
