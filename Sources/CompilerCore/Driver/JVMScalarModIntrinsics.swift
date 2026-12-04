extension JVMFunctionBuilder {
    func numericMod(
        _ receiver: ExprID,
        sourceType: JVMValueType,
        args: [CallArgument],
        id: ExprID
    ) throws -> JVMValue? {
        guard let selection = scalarDivisionPlan(.mod, sourceType: sourceType, args: args, id: id)
        else { return nil }

        let resultType: JVMValueType
        if case .safeMemberCall = arena.expr(id), let semantic = program.sema.bindings.exprType(for: id) {
            resultType = try program.type(program.sema.types.makeNonNullable(semantic))
        } else {
            resultType = try program.expressionType(id)
        }
        let calculationType = try numericType(sourceType, selection.argumentType)
        let left = try convert(requireValue(receiver), to: calculationType)
        let right = try convert(requireValue(selection.argument.expr), to: calculationType)
        if selection.plan == .jdk {
            let value = try jdkCall(
                "java/lang/Math", "floorMod", [calculationType, calculationType], calculationType,
                arguments: [left, right]
            )!
            return try convert(value, to: resultType)
        }

        let remainder = try value(calculationType)
        instructions.append(.binary(.modulo, left, right, remainder))
        let zero = try constant(calculationType == .float ? .float(0) : .double(0), calculationType)
        let isZero = try value(.boolean)
        instructions.append(.binary(.equal, remainder, zero, isZero))
        let checkSign = label(), adjust = label(), end = label()
        let result = try value(calculationType)
        instructions.append(.jumpIfFalse(isZero, checkSign))
        instructions.append(.copy(remainder, result))
        jump(end)
        mark(checkSign)
        let remainderSign = try jdkCall("java/lang/Math", "signum", [calculationType], calculationType, arguments: [remainder])!
        let divisorSign = try jdkCall("java/lang/Math", "signum", [calculationType], calculationType, arguments: [right])!
        let sameSign = try value(.boolean)
        instructions.append(.binary(.equal, remainderSign, divisorSign, sameSign))
        instructions.append(.jumpIfFalse(sameSign, adjust))
        instructions.append(.copy(remainder, result))
        jump(end)
        mark(adjust)
        instructions.append(.binary(.add, remainder, right, result))
        mark(end)
        return try convert(result, to: resultType)
    }
}
