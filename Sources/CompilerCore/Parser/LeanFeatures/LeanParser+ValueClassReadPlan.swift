import Foundation

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar binding: a
    /// missing symbol disables only this feature.
    private static let valueClassReadPlanScalarBinding: ValueClassReadPlanScalar? = {
        ValueClassReadPlanScalar(resolve: resolveFeatureSymbol)
    }()

    static func valueClassReadPlan(
        executingConstructorThis: UInt8, valueClassReceiver: UInt8, nullableUnderlyingReceiver: UInt8,
        nullableUnderlyingRepresentation: UInt8, primitivePayloadUnbox: UInt8,
        nullableReferenceBackedReceiver: UInt8, nonNullValueClassReceiver: UInt8, receiverAlreadyRawPayload: UInt8
    ) -> ValueClassReadPlanResult? {
        valueClassReadPlanScalarBinding?.call(
            ValueClassReadPlanInput(
                executingConstructorThis: executingConstructorThis, valueClassReceiver: valueClassReceiver,
                nullableUnderlyingReceiver: nullableUnderlyingReceiver,
                nullableUnderlyingRepresentation: nullableUnderlyingRepresentation,
                primitivePayloadUnbox: primitivePayloadUnbox,
                nullableReferenceBackedReceiver: nullableReferenceBackedReceiver,
                nonNullValueClassReceiver: nonNullValueClassReceiver,
                receiverAlreadyRawPayload: receiverAlreadyRawPayload
            )
        )
    }
}
