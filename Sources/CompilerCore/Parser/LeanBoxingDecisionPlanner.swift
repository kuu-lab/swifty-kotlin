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

    static func functionValueBoxSatisfiesExpectedABI(
        _ box: FunctionType,
        expected: FunctionType,
        isErasedParameter: (TypeID) -> Bool,
        isNonNullValueReturn: (TypeID) -> Bool,
        boxedReturnType: (TypeID, TypeID) -> TypeID?
    ) -> Bool {
        let shapeInput = FunctionValueBoxShapeInput(
            boxIsSuspend: box.isSuspend ? 1 : 0,
            expectedIsSuspend: expected.isSuspend ? 1 : 0,
            boxContextCount: UInt64(box.contextReceivers.count),
            expectedContextCount: UInt64(expected.contextReceivers.count),
            boxHasReceiver: box.receiver == nil ? 0 : 1,
            expectedHasReceiver: expected.receiver == nil ? 0 : 1,
            boxParameterCount: UInt64(box.params.count),
            expectedParameterCount: UInt64(expected.params.count)
        )
        guard let scalars = LeanParser.bindings?.scalars,
              let shape = scalars.functionValueBoxShape.call(shapeInput)
        else {
            preconditionFailure("Lean function value box ABI shape decision failed")
        }
        guard shape.compatible != 0 else { return false }

        let boxParameters = box.contextReceivers + (box.receiver.map { [$0] } ?? []) + box.params
        let expectedParameters = expected.contextReceivers + (expected.receiver.map { [$0] } ?? []) + expected.params
        for (boxParameter, expectedParameter) in zip(boxParameters, expectedParameters) {
            let input = FunctionValueBoxParameterInput(
                expectedIsErased: isErasedParameter(expectedParameter) ? 1 : 0,
                boxTypeID: UInt32(bitPattern: boxParameter.rawValue),
                expectedTypeID: UInt32(bitPattern: expectedParameter.rawValue)
            )
            guard let parameter = scalars.functionValueBoxParameter.call(input) else {
                preconditionFailure("Lean function value box ABI parameter decision failed")
            }
            guard parameter.compatible != 0 else { return false }
        }

        let input = FunctionValueBoxReturnInput(boxIsNonNullValue: isNonNullValueReturn(box.returnType) ? 1 : 0)
        guard let result = scalars.functionValueBoxReturn.call(input) else {
            preconditionFailure("Lean function value box ABI return decision failed")
        }
        let compatibleWithoutBox = result.compatibleWithoutBox != 0
        let compatibleWithBox = result.compatibleWithBox != 0
        guard compatibleWithoutBox != compatibleWithBox else { return compatibleWithoutBox }
        return boxedReturnType(box.returnType, expected.returnType) == nil ? compatibleWithoutBox : compatibleWithBox
    }
}
