import CompilerCore

extension NativeEmitter {
    func lowerElvisBuiltin(
        lhs: LLVMCAPIBindings.LLVMValueRef,
        rhs: LLVMCAPIBindings.LLVMValueRef,
        resultIsAggregate: Bool,
        bridge: StringAggregateBridgeContext,
        instructionIndex: Int
    ) -> LLVMCAPIBindings.LLVMValueRef? {
        let plan = NativeElvisPlan.authoritative(
            lhsAggregate: bindings.isAggregateStructValue(lhs),
            rhsAggregate: bindings.isAggregateStructValue(rhs),
            resultAggregate: resultIsAggregate
        )
        let state = bridge.state
        let suffix = "elvis_\(instructionIndex)"

        func convert(
            _ value: LLVMCAPIBindings.LLVMValueRef,
            using conversion: NativeElvisPlan.Conversion,
            operand: String
        ) -> LLVMCAPIBindings.LLVMValueRef? {
            switch conversion {
            case .identity:
                return value
            case .rawToAggregate:
                return bridge.bridgeRuntimeRawToStringAggregate(value, suffix: "\(suffix)_\(operand)")
            case .aggregateToRaw:
                return bridge.bridgeStringAggregateToRuntimeRaw(value, suffix: "\(suffix)_\(operand)")
            }
        }

        guard let lhsValue = convert(lhs, using: plan.lhsConversion, operand: "lhs") else { return nil }
        let isNull: LLVMCAPIBindings.LLVMValueRef?
        if plan.selectAggregate {
            guard let typeLowering = state.typeLowering,
                  let lhsData = bindings.buildExtractValue(
                      state.builder,
                      aggregate: lhsValue,
                      index: UInt32(LeanPhysicalTypeLowering.authoritativeFieldIndex(.data)),
                      name: "elvis_str_data_\(instructionIndex)"
                  ),
                  let nullData = bindings.constPointerNull(typeLowering.dataPointerType)
            else {
                return nil
            }
            isNull = bindings.buildICmpEqual(
                state.builder, lhs: lhsData, rhs: nullData, name: "elvis_string_isnull_\(instructionIndex)"
            )
        } else {
            let sentinel = bindings.constInt(
                state.int64Type, value: UInt64(bitPattern: Int64.min), signExtend: true
            ) ?? state.zeroValue
            isNull = bindings.buildICmpEqual(
                state.builder, lhs: lhsValue, rhs: sentinel, name: "elvis_isnull_\(instructionIndex)"
            )
        }

        guard let isNull,
              let rhsValue = convert(rhs, using: plan.rhsConversion, operand: "rhs")
        else {
            return nil
        }
        return bindings.buildSelect(
            state.builder, condition: isNull, thenValue: rhsValue, elseValue: lhsValue, name: suffix
        )
    }
}
