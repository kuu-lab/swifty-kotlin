extension JVMFunctionBuilder {
    func numericFloorDiv(_ receiver: ExprID, args: [CallArgument], id: ExprID) throws -> JVMIntrinsicResult? {
        guard let rawType = evaluatedOperands[receiver]?.type ?? (try? program.expressionType(receiver))
        else { return nil }
        let sourceType = rawType.numericCarrier ?? rawType
        guard let selection = scalarDivisionPlan(.floorDiv, sourceType: sourceType, args: args, id: id),
              selection.plan == .jdk
        else { return nil }

        let type = try numericType(sourceType, selection.argumentType)
        let left = try convert(requireValue(receiver), to: type)
        let right = try convert(requireValue(selection.argument.expr), to: type)
        return JVMIntrinsicResult(value: try jdkCall(
            "java/lang/Math", "floorDiv", [type, type], type, arguments: [left, right]
        ))
    }
}
