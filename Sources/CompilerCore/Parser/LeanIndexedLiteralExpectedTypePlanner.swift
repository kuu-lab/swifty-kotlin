import Foundation

/// Swift-facing facade for the integer literal expected-type selection rules
/// proved in ParserProofs.IndexedLiteralExpectedType: the contextual
/// adaptation of a literal index to the sole eligible get()/set() candidate's
/// non-Int integer primitive parameter, and the source-element adaptation of
/// a literal written through a direct unchecked Array<Any> view.
public enum LeanIndexedLiteralExpectedTypePlanner {
    /// One-based wire tags in the declaration order of PrimitiveType; zero is
    /// reserved for the absent or non-primitive fact.
    public static func tag(of primitive: PrimitiveType) -> UInt8 {
        switch primitive {
        case .boolean: 1
        case .char: 2
        case .int: 3
        case .long: 4
        case .float: 5
        case .double: 6
        case .uint: 7
        case .ulong: 8
        case .ubyte: 9
        case .ushort: 10
        case .byte: 11
        case .short: 12
        }
    }

    /// Candidate row word layout: bits 0-7 the primitive tag of the
    /// non-nullable parameter type at the indexed position, bit 8 the
    /// signature presence flag, bits 16-63 the declared parameter count.
    public static func packCandidateRow(primitiveTag: UInt8, hasSignature: Bool, parameterCount: Int) -> UInt64 {
        UInt64(primitiveTag)
            | (hasSignature ? UInt64(1) << 8 : 0)
            | (UInt64(parameterCount) << 16)
    }

    /// Returns the wire tag of the primitive the literal index adapts to, or
    /// zero when the literal keeps its default type.
    public static func contextualExpectedTag(isLiteral: Bool, parameterIndex: Int, rows: [UInt64]) -> UInt8 {
        guard let expected = LeanParser.contextualIndexLiteralDecision(
            rows: rows, parameterIndex: UInt64(parameterIndex), isLiteral: isLiteral
        ) else {
            preconditionFailure("LeanIndexedLiteralExpectedTypePlanner did not return a valid result")
        }
        return expected
    }

    /// Returns the wire tag of the source element primitive the written
    /// literal adapts to, or zero when no view adaptation applies.
    public static func uncheckedViewExpectedTag(
        valueIsLiteral: Bool,
        receiverIsUnsafeCast: Bool,
        castOperandHasType: Bool,
        sourceIsKotlinArray: Bool,
        sourcePrimitiveTag: UInt8,
        viewIsKotlinArray: Bool,
        viewElementIsNonNullAny: Bool
    ) -> UInt8 {
        func flag(_ value: Bool) -> UInt8 { value ? 1 : 0 }
        guard let expected = LeanParser.uncheckedArrayViewLiteralDecision(
            valueIsLiteral: flag(valueIsLiteral),
            receiverIsUnsafeCast: flag(receiverIsUnsafeCast),
            castOperandHasType: flag(castOperandHasType),
            sourceIsKotlinArray: flag(sourceIsKotlinArray),
            sourcePrimitiveTag: sourcePrimitiveTag,
            viewIsKotlinArray: flag(viewIsKotlinArray),
            viewElementIsNonNullAny: flag(viewElementIsNonNullAny)
        ) else {
            preconditionFailure("LeanIndexedLiteralExpectedTypePlanner did not return a valid result")
        }
        return expected
    }
}
