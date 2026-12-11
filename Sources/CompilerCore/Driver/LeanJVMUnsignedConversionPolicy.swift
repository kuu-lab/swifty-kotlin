enum LeanJVMUnsignedConversionPolicy {
    enum Use {
        case call(declaredResult: JVMValueType, isSuspend: Bool)
        case arrayLoad
        case arrayStore(arrayType: JVMValueType)
        case print
        case returnValue
    }

    private enum Temporary: UInt8 {
        case unchanged = 0
        case declaredResult = 1
        case boxedArray = 2
        case nullableObject = 3
    }

    private static let copyBinding = JVMUnsignedCopyScalar(resolve: LeanParser.resolveFeatureSymbol)
    private static let temporaryBinding = JVMUnsignedTemporaryScalar(resolve: LeanParser.resolveFeatureSymbol)

    static func needsNullCheck(from source: JVMValueType, to target: JVMValueType) -> Bool {
        let input = JVMUnsignedCopyInput(
            typesDiffer: source != target ? 1 : 0,
            targetNullable: target.isNullable ? 1 : 0,
            sourceReference: source.referenceName != nil ? 1 : 0,
            targetReference: target.referenceName != nil ? 1 : 0,
            sourceNullableUnsignedArray: isNullableUnsignedArray(source) ? 1 : 0,
            targetNullableUnsignedArray: isNullableUnsignedArray(target) ? 1 : 0
        )
        switch copyBinding?.call(input)?.nullCheck {
        case 0: return false
        case 1: return true
        default: preconditionFailure("Lean did not return a valid JVM unsigned copy decision.")
        }
    }

    static func temporaryType(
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
            nullableUnsignedArray: isNullableUnsignedArray(valueType) ? 1 : 0,
            typesDiffer: declaredResult.map { $0 != valueType } == true ? 1 : 0,
            calleeSuspend: calleeSuspend ? 1 : 0,
            inlineContinuation: hasInlineContinuation ? 1 : 0,
            arrayHasUnsignedName: arrayHasUnsignedName ? 1 : 0
        )
        guard let result = temporaryBinding?.call(input), let temporary = Temporary(rawValue: result.tag) else {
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
            return JVMClasspathIndex.boxed(valueType)
        case .nullableObject:
            return .reference("java/lang/Object", nullable: true)
        }
    }

    private static func isNullableUnsignedArray(_ type: JVMValueType) -> Bool {
        if case .unsignedArray(_, true) = type { return true }
        return false
    }
}
