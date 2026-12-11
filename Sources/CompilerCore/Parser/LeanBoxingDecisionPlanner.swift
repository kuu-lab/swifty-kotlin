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
        Int(primitive.transportOrdinal)
    }

    public static func decisions(
        sourceCategory: Int,
        sourcePrimitive: Int,
        targetIsPrimitiveNonNull: Bool,
        targetPrimitive: Int,
        targetIsPrimitiveNullable: Bool,
        targetIsNonNullStringStruct: Bool
    ) -> (unbox: Bool, boxForCopy: Bool) {
        let input = BoxingDecisionInput(
            sourceCategory: UInt64(sourceCategory), sourcePrimitive: UInt64(sourcePrimitive),
            targetIsPrimitiveNonNull: targetIsPrimitiveNonNull, targetPrimitive: UInt64(targetPrimitive),
            targetIsPrimitiveNullable: targetIsPrimitiveNullable, targetIsNonNullStringStruct: targetIsNonNullStringStruct
        )
        guard let verdicts = try? LeanParser.wordTransport?.call(input) else {
            preconditionFailure("LeanBoxingDecisionPlanner did not return a valid result")
        }
        return (verdicts.unbox, verdicts.boxForCopy)
    }

}
