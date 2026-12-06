import Foundation

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar binding: a
    /// missing symbol disables only this feature.
    private static let callableInvokeABIScalarBinding: CallableInvokeABIScalar? = {
        CallableInvokeABIScalar(resolve: resolveFeatureSymbol)
    }()

    static func callableInvokeABISelection(
        contextReceiverCount: UInt64,
        valueParameterCount: UInt64,
        hasExtensionReceiver: UInt8,
        isSuspend: UInt8
    ) -> CallableInvokeABIResult? {
        callableInvokeABIScalarBinding?.call(
            CallableInvokeABIInput(
                contextReceiverCount: contextReceiverCount,
                valueParameterCount: valueParameterCount,
                hasExtensionReceiver: hasExtensionReceiver,
                isSuspend: isSuspend
            )
        )
    }
}
