extension LeanParser {
    private static let sequenceFlatMapPlanScalarBinding: SequenceFlatMapPlanScalar? = {
        SequenceFlatMapPlanScalar(resolve: resolveFeatureSymbol)
    }()

    static func sequenceFlatMapPlan(
        operation: UInt8,
        callbackForm: UInt8,
        receiverIsSequence: UInt8,
        receiverIsArray: UInt8,
        isSequenceStdlibFunction: UInt8
    ) -> SequenceFlatMapPlanResult? {
        sequenceFlatMapPlanScalarBinding?.call(
            SequenceFlatMapPlanInput(
                operation: operation,
                callbackForm: callbackForm,
                receiverIsSequence: receiverIsSequence,
                receiverIsArray: receiverIsArray,
                isSequenceStdlibFunction: isSequenceStdlibFunction
            )
        )
    }
}
