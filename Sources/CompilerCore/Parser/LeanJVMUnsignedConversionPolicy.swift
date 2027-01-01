import CompilerJVMABI

package enum LeanJVMUnsignedConversionPolicy {
    package enum Use {
        case call(declaredResult: JVMValueType, isSuspend: Bool)
        case arrayLoad
        case arrayStore(arrayType: JVMValueType)
        case print
        case returnValue
    }

    private static let copyBinding = JVMUnsignedCopyScalar(resolve: LeanParser.resolveFeatureSymbol)
    private static let temporaryBinding = JVMUnsignedTemporaryScalar(resolve: LeanParser.resolveFeatureSymbol)

    package static func needsNullCheck(from source: JVMValueType, to target: JVMValueType) -> Bool {
        let input = JVMUnsignedCopyInput(
            typesDiffer: source != target,
            targetNullable: target.isNullable,
            sourceReference: source.referenceName != nil,
            targetReference: target.referenceName != nil,
            sourceNullableUnsignedArray: isNullableUnsignedArray(source),
            targetNullableUnsignedArray: isNullableUnsignedArray(target)
        )
        guard let result = copyBinding?.call(input) else {
            preconditionFailure("Lean did not return a valid JVM unsigned copy decision.")
        }
        return result.nullCheck
    }

    package static func temporaryType(
        for use: Use, valueType: JVMValueType, hasInlineContinuation: Bool
    ) -> JVMValueType? {
        let operation: UInt8
        var declaredResult: JVMValueType?
        var calleeSuspend = false
        var arrayHasUnsignedName = false
        switch use {
        case let .call(result, isSuspend):
            operation = 0
            declaredResult = result
            calleeSuspend = isSuspend
        case .arrayLoad:
            operation = 1
        case let .arrayStore(arrayType):
            operation = 2
            arrayHasUnsignedName = arrayType.unsignedName != nil
        case .print:
            operation = 3
        case .returnValue:
            operation = 4
        }

        let input = JVMUnsignedTemporaryInput(
            use: operation,
            nullableUnsignedArray: isNullableUnsignedArray(valueType),
            typesDiffer: declaredResult.map { $0 != valueType } == true,
            calleeSuspend: calleeSuspend,
            inlineContinuation: hasInlineContinuation,
            arrayHasUnsignedName: arrayHasUnsignedName
        )
        guard let temporary = temporaryBinding?.call(input)?.temporary else {
            preconditionFailure("Lean did not return a valid JVM unsigned temporary decision.")
        }
        switch temporary {
        case .unchanged:
            return nil
        case .declaredResult:
            guard let declaredResult else {
                preconditionFailure("Lean requested a JVM call result for an instruction without a callee.")
            }
            return declaredResult
        case .boxedArray:
            return valueType.boxedCarrier
        case .nullableObject:
            return .reference("java/lang/Object", nullable: true)
        }
    }

    private static func isNullableUnsignedArray(_ type: JVMValueType) -> Bool {
        if case .unsignedArray(_, true) = type { return true }
        return false
    }
}
