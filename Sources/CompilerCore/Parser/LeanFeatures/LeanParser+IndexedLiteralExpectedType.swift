import Foundation

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar binding: the
    /// symbol is resolved once, and a missing symbol disables only this
    /// feature without affecting others.
    private static let uncheckedArrayViewLiteralScalarBinding: UncheckedArrayViewLiteralScalar? = {
        UncheckedArrayViewLiteralScalar(resolve: resolveFeatureSymbol)
    }()

    static func contextualIndexLiteralDecision(rows: [UInt64], parameterIndex: UInt64, isLiteral: Bool) -> UInt8? {
        runScan(ContextualIndexLiteralInput(rows: rows, parameterIndex: parameterIndex, isLiteral: isLiteral))?.expected
    }

    static func uncheckedArrayViewLiteralDecision(
        valueIsLiteral: UInt8,
        receiverIsUnsafeCast: UInt8,
        castOperandHasType: UInt8,
        sourceIsKotlinArray: UInt8,
        sourcePrimitiveTag: UInt8,
        viewIsKotlinArray: UInt8,
        viewElementIsNonNullAny: UInt8
    ) -> UInt8? {
        uncheckedArrayViewLiteralScalarBinding?.call(
            UncheckedArrayViewLiteralInput(
                valueIsLiteral: valueIsLiteral,
                receiverIsUnsafeCast: receiverIsUnsafeCast,
                castOperandHasType: castOperandHasType,
                sourceIsKotlinArray: sourceIsKotlinArray,
                sourcePrimitiveTag: sourcePrimitiveTag,
                viewIsKotlinArray: viewIsKotlinArray,
                viewElementIsNonNullAny: viewElementIsNonNullAny
            )
        )?.expected
    }
}
