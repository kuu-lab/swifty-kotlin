import CompilerCore

extension NativeEmitter.FunctionEmissionContext {

    func storeThrownResultZero(_ thrownResult: KIRExprID?) {
        guard let thrownResult else {
            return
        }
        if let alloca = copyTargetAllocas[thrownResult.rawValue] {
            _ = bindings.buildStore(builder, value: zeroValue, pointer: alloca)
            emitGCShadowSet(thrownResult, value: zeroValue)
            storeGCRoot(for: thrownResult, value: zeroValue)
        } else {
            storeResult(thrownResult, zeroValue)
        }
    }

    @discardableResult
    func handleThrownSlot(
        _ thrownSlotPointer: LLVMCAPIBindings.LLVMValueRef?,
        thrownResult: KIRExprID?,
        instructionIndex: Int,
        namePrefix: String = ""
    ) -> Bool {
        let copyTarget = thrownResult.flatMap { copyTargetAllocas[$0.rawValue] }
        guard let plan = LeanThrownChannelPlanner.plan(
            hasSlot: thrownSlotPointer != nil,
            hasResult: thrownResult != nil,
            hasCopyTarget: copyTarget != nil
        ),
              let thrownSlotPointer,
              let thrownValue = bindings.buildLoad(
                  builder,
                  type: int64Type,
                  pointer: thrownSlotPointer,
                  name: "\(namePrefix)thrown_val_\(instructionIndex)"
              )
        else {
            return false
        }
        switch (plan, thrownResult, copyTarget) {
        case (.storeResult, let thrownResult?, nil):
            storeResult(thrownResult, thrownValue)
        case (.storeCopyTarget, let thrownResult?, let alloca?):
            _ = bindings.buildStore(builder, value: thrownValue, pointer: alloca)
            emitGCShadowSet(thrownResult, value: thrownValue)
            storeGCRoot(for: thrownResult, value: thrownValue)
        case (.branchOnNonzero, nil, _):
            emitThrownSlotBranch(
                from: thrownValue, instructionIndex: instructionIndex,
                namePrefix: namePrefix, continuationName: "\(namePrefix)call_cont_\(instructionIndex)"
            )
        default:
            preconditionFailure("Lean throw channel plan does not match the result destination")
        }
        return true
    }

    func emitThrownSlotBranch(
        from thrownValue: LLVMCAPIBindings.LLVMValueRef,
        instructionIndex: Int,
        namePrefix: String,
        continuationName: String
    ) {
        guard let hasThrown = buildThrownSlotCondition(
            from: thrownValue,
            name: "\(namePrefix)has_thrown_\(instructionIndex)"
        ),
              let thrownBlock = bindings.appendBasicBlock(
                  context: context,
                  function: llvmFunction.value,
                  name: "\(namePrefix)thrown_\(instructionIndex)"
              ),
              let continueBlock = bindings.appendBasicBlock(
                  context: context,
                  function: llvmFunction.value,
                  name: continuationName
              )
        else {
            return
        }
        _ = bindings.buildCondBr(
            builder,
            condition: hasThrown,
            thenBlock: thrownBlock,
            elseBlock: continueBlock
        )
        bindings.positionBuilder(builder, at: thrownBlock)
        emitThrowingReturn(thrownValue, suffix: "\(namePrefix)throw_\(instructionIndex)")
        currentBlock = continueBlock
        bindings.positionBuilder(builder, at: continueBlock)
    }

    /// Does NOT call kk_unbox_bool;
    /// thrown slots hold raw integers (0 = no exception, non-zero = exception).
    func buildThrownSlotCondition(
        from value: LLVMCAPIBindings.LLVMValueRef,
        name: String
    ) -> LLVMCAPIBindings.LLVMValueRef? {
        bindings.buildICmpNotEqual(builder, lhs: value, rhs: zeroValue, name: name)
    }

    func storeOutThrownIfNonNull(
        _ value: LLVMCAPIBindings.LLVMValueRef,
        suffix: String
    ) {
        guard let outThrownParameter,
              let pointerIsNonNull = bindings.buildICmpNotEqual(
                  builder,
                  lhs: outThrownParameter,
                  rhs: nullThrownPointer,
                  name: "out_nonnull_\(suffix)"
              ),
              let storeBlock = bindings.appendBasicBlock(
                  context: context,
                  function: llvmFunction.value,
                  name: "out_store_\(suffix)"
              ),
              let continueBlock = bindings.appendBasicBlock(
                  context: context,
                  function: llvmFunction.value,
                  name: "out_cont_\(suffix)"
              )
        else {
            return
        }

        _ = bindings.buildCondBr(
            builder,
            condition: pointerIsNonNull,
            thenBlock: storeBlock,
            elseBlock: continueBlock
        )

        bindings.positionBuilder(builder, at: storeBlock)
        _ = bindings.buildStore(builder, value: value, pointer: outThrownParameter)
        _ = bindings.buildBr(builder, destination: continueBlock)

        currentBlock = continueBlock
        bindings.positionBuilder(builder, at: continueBlock)
    }

    func emitStackOverflowGuard() {
        guard let checkFunction = declareExternalFunction(
            named: "kk_stack_overflow_check",
            argumentCount: 1,
            appendThrownChannel: false
        ),
              let markerSlot = stringAggregateBridge.buildEntrySlot(name: "soe_marker"),
              let markerValue = bindings.buildPtrToInt(
                  builder,
                  value: markerSlot,
                  type: int64Type,
                  name: "soe_marker"
              ),
              let throwBlock = bindings.appendBasicBlock(
                  context: context,
                  function: llvmFunction.value,
                  name: "soe_throw"
              ),
              let okBlock = bindings.appendBasicBlock(
                  context: context,
                  function: llvmFunction.value,
                  name: "soe_ok"
              ),
              let errorHandle = bindings.buildCall(
                  builder,
                  functionType: checkFunction.type,
                  callee: checkFunction.value,
                  arguments: [markerValue],
                  name: "soe_handle"
              ),
              let overflowed = buildThrownSlotCondition(from: errorHandle, name: "soe_threw")
        else {
            return
        }

        _ = bindings.buildCondBr(
            builder,
            condition: overflowed,
            thenBlock: throwBlock,
            elseBlock: okBlock
        )

        bindings.positionBuilder(builder, at: throwBlock)
        emitThrowingReturn(errorHandle, suffix: "soe")

        currentBlock = okBlock
        bindings.positionBuilder(builder, at: okBlock)
    }

}
