import Foundation

/// Planner for the ABI boxing/unboxing necessity decision (KUU-4859).
public enum LeanBoxingDecisionPlanner {
    public static let catAnyOrNullableAny = 0
    public static let catNonValueClassReference = 1
    public static let catTypeParam = 2
    public static let catPrimitiveNullable = 3
    public static let catPrimitiveNonNull = 4
    public static let catOther = 5

    public static func primitiveEncoding(_ primitive: PrimitiveType) -> Int {
        switch primitive {
        case .boolean: return 0
        case .char: return 1
        case .int: return 2
        case .long: return 3
        case .float: return 4
        case .double: return 5
        case .uint: return 6
        case .ulong: return 7
        case .ubyte: return 8
        case .ushort: return 9
        case .byte: return 10
        case .short: return 11
        }
    }

    public static func decisions(
        sourceCategory: Int,
        sourcePrimitive: Int,
        targetIsPrimitiveNonNull: Bool,
        targetPrimitive: Int,
        targetIsPrimitiveNullable: Bool,
        targetIsNonNullStringStruct: Bool
    ) -> (unbox: Bool, boxForCopy: Bool) {
        let input: [UInt64] = [
            UInt64(sourceCategory), UInt64(sourcePrimitive),
            targetIsPrimitiveNonNull ? 1 : 0, UInt64(targetPrimitive),
            targetIsPrimitiveNullable ? 1 : 0,
            targetIsNonNullStringStruct ? 1 : 0,
        ]
        let verdicts = requireLeanResult(LeanParser.boxingDecision(input: input))
        return (verdicts.unbox == 1, verdicts.boxForCopy == 1)
    }
}
