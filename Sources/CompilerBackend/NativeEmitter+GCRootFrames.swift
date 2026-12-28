import CompilerCore

extension NativeEmitter.FunctionEmissionContext {
    func prepareGCRootFrame(allocaBuilder: LLVMCAPIBindings.LLVMBuilderRef?) throws {
        let parameterIndices = function.params.indices.filter {
            usesRuntimeCallbackRawABI || isGCRootReferenceType(function.params[$0].type)
        }
        var instructionWords: [UInt64] = [0]
        var referenceEligibilityByExpressionID: [Int32: Bool] = [:]
        for instruction in function.body {
            let entry: (kind: LeanGCRootFramePlanner.InstructionKind, expressions: [KIRExprID])? = switch instruction {
            case .nop, .beginBlock, .endBlock, .label(_), .jump(_), .returnUnit,
                 .endNonLocalReturnScope, .beginFinallyCleanup(_), .endFinallyCleanup,
                 .beginFinallyGuard, .endFinallyGuard:
                nil
            case let .jumpIfEqual(lhs, rhs, _):
                (.jumpIfEqual, [lhs, rhs])
            case let .constValue(result, _):
                (.constValue, [result])
            case let .binary(_, lhs, rhs, result):
                (.binary, [lhs, rhs, result])
            case let .unary(_, operand, result):
                (.unary, [operand, result])
            case let .nullAssert(operand, result):
                (.nullAssert, [operand, result])
            case let .call(_, _, arguments, result, _, thrownResult, _, _):
                (.call, arguments + [result, thrownResult].compactMap { $0 })
            case let .virtualCall(_, _, receiver, arguments, result, _, thrownResult, _):
                (.virtualCall, [receiver] + arguments + [result, thrownResult].compactMap { $0 })
            case let .jumpIfNotNull(value, _):
                (.jumpIfNotNull, [value])
            case let .copy(from, to):
                (.copy, [from, to])
            case let .storeGlobal(value, _):
                (.storeGlobal, [value])
            case let .loadGlobal(result, _):
                (.loadGlobal, [result])
            case let .rethrow(value):
                (.rethrow, [value])
            case let .returnValue(value):
                (.returnValue, [value])
            case let .resumeNonLocalReturn(value):
                (.resumeNonLocalReturn, [value])
            case let .returnIfEqual(lhs, rhs):
                (.returnIfEqual, [lhs, rhs])
            case let .nonLocalReturn(value, _):
                (.nonLocalReturn, value.map { [$0] } ?? [])
            case let .beginNonLocalReturnScope(value, _, _):
                (.beginNonLocalReturnScope, [value])
            }

            guard let entry else { continue }
            try appendGCRootFrameInstruction(
                entry.kind, expressions: entry.expressions,
                eligibilityByExpressionID: &referenceEligibilityByExpressionID, words: &instructionWords
            )
        }
        guard !parameterIndices.isEmpty || referenceEligibilityByExpressionID.values.contains(true) else { return }
        guard let rootPlan = LeanGCRootFramePlanner.plan(
            parameterIndices: parameterIndices,
            instructionWords: instructionWords
        ) else {
            throw LLVMBackendError.nativeEmissionFailed("Lean GC root frame planner unavailable")
        }
        let expressionIDs = rootPlan.expressionIDs.map(KIRExprID.init(rawValue:))
        let rootCount = parameterIndices.count + expressionIDs.count
        guard rootCount > 0 else { return }
        guard bindings.typeOfFn != nil, bindings.getTypeKindFn != nil,
              let pointerType = typeLowering?.dataPointerType,
              let arrayType = bindings.arrayType(element: int64Type, count: rootCount),
              let arrayPointer = bindings.buildEntryAlloca(
                  type: arrayType,
                  name: "gc_root_slots",
                  entryBlock: builderState.entryBlock,
                  allocaBuilder: allocaBuilder,
                  fallbackBuilder: builder
              )
        else {
            throw LLVMBackendError.nativeEmissionFailed("failed to prepare GC root frame")
        }

        gcRootFrameActive = true
        gcRootFrameSlotCount = rootCount

        for (ordinal, parameterIndex) in parameterIndices.enumerated() {
            guard let slot = bindings.buildArrayElementPointer(
                builder,
                context: context,
                arrayType: arrayType,
                arrayPointer: arrayPointer,
                index: rootPlan.parameterSlots[ordinal],
                name: "gc_param_root_\(parameterIndex)"
            ) else {
                throw LLVMBackendError.nativeEmissionFailed("failed to prepare GC parameter root")
            }
            gcRootSlotsByParameter[parameterIndex] = slot
        }
        for (ordinal, expressionID) in expressionIDs.enumerated() {
            guard let slot = bindings.buildArrayElementPointer(
                builder,
                context: context,
                arrayType: arrayType,
                arrayPointer: arrayPointer,
                index: rootPlan.expressionSlots[ordinal],
                name: "gc_expr_root_\(expressionID.rawValue)"
            ) else {
                throw LLVMBackendError.nativeEmissionFailed("failed to prepare GC expression root")
            }
            gcRootSlotsByExpression[expressionID.rawValue] = slot
            gcRootFrameSlotOrdinalByExpression[expressionID.rawValue] = rootPlan.expressionSlots[ordinal]
        }

        let parameterRoots = parameterIndices.compactMap { index in
            gcRootSlotsByParameter[index].map { (index, $0) }
        }
        let expressionRoots = expressionIDs.compactMap { gcRootSlotsByExpression[$0.rawValue] }
        for slot in parameterRoots.map(\.1) + expressionRoots {
            guard bindings.buildStore(builder, value: zeroValue, pointer: slot) != nil else {
                throw LLVMBackendError.nativeEmissionFailed("failed to initialize GC root slot")
            }
        }
        // kk_gc_frame_enter publishes the slots, so the raw reference
        // parameters must be in place before it runs.
        for (parameterIndex, slot) in parameterRoots {
            guard let value = parameterValues[function.params[parameterIndex].symbol] else {
                throw LLVMBackendError.nativeEmissionFailed("missing GC root parameter")
            }
            guard bindings.typeOfFn?(value) != nil, !bindings.isAggregateStructValue(value) else {
                throw LLVMBackendError.nativeEmissionFailed("invalid GC root parameter type")
            }
            guard bindings.buildStore(builder, value: value, pointer: slot) != nil else {
                throw LLVMBackendError.nativeEmissionFailed("failed to initialize GC parameter root")
            }
        }
        guard let rootFramePointer = bindings.buildPointerCast(
            builder,
            value: arrayPointer,
            type: pointerType,
            name: nameCounter.nextName("gc_root_frame_")
        ) else {
            gcRootFrameActive = false
            throw LLVMBackendError.nativeEmissionFailed("failed to cast GC root frame pointer")
        }
        gcRootFramePointer = rootFramePointer
    }

    func emitGCFrameEnter() throws {
        guard let pointerType = typeLowering?.dataPointerType,
              let enterFunction = declareExternalFunction(
                  named: "kk_gc_frame_enter_traced",
                  parameterTypes: [pointerType, int64Type, int64Type, int64Type, int64Type, int64Type],
                  returnType: int64Type
              ),
              let rootSlots = gcRootFramePointer ?? bindings.constPointerNull(pointerType),
              let rootCount = bindings.constInt(int64Type, value: UInt64(gcRootFrameActive ? gcRootFrameSlotCount : 0))
        else {
            throw LLVMBackendError.nativeEmissionFailed("failed to enter GC frame")
        }
        _ = bindings.buildCall(
            builder,
            functionType: enterFunction.type,
            callee: enterFunction.value,
            arguments: [rootSlots, rootCount]
                + (gcFrameStackTraceArguments ?? Array(repeating: zeroValue!, count: 4)),
            name: nameCounter.nextName("gc_frame_enter_")
        )
    }

    func emitGCRootStore(
        slot: LLVMCAPIBindings.LLVMValueRef,
        value: LLVMCAPIBindings.LLVMValueRef
    ) {
        guard !bindings.isAggregateStructValue(value) else { return }
        // The collector reads these slots only after the mutator parks at a
        // safepoint, so the write itself does not need to enter the runtime or
        // take the GC lock. Keeping the object in the caller-visible pending
        // handoff set until that safepoint is conservative and correct.
        _ = bindings.buildStore(builder, value: value, pointer: slot)
    }

    func storeGCRoot(for expressionID: KIRExprID, value: LLVMCAPIBindings.LLVMValueRef) {
        guard let slot = gcRootSlotsByExpression[expressionID.rawValue] else {
            return
        }
        emitGCRootStore(slot: slot, value: value)
    }

    func hasGCRootSlot(for expressionID: KIRExprID?) -> Bool {
        guard let expressionID, expressionID.rawValue >= 0 else { return false }
        return gcRootSlotsByExpression[expressionID.rawValue] != nil
            || gcShadowSlot(for: expressionID) != nil
    }

    func registerGCRootForGlobal(_ symbol: SymbolID, slot: LLVMCAPIBindings.LLVMValueRef) {
        guard isGCRootGlobal(symbol),
              let slotAddress = bindings.buildPtrToInt(
                  builder,
                  value: slot,
                  type: int64Type,
                  name: nameCounter.nextName("gc_global_slot_")
              ),
              let registerFunction = declareExternalFunction(
                  named: "kk_register_global_root",
                  argumentCount: 1,
                  appendThrownChannel: false
              )
        else {
            return
        }
        _ = bindings.buildCall(
            builder,
            functionType: registerFunction.type,
            callee: registerFunction.value,
            arguments: [slotAddress],
            name: nameCounter.nextName("gc_register_global_")
        )
    }

    private func emitGCFrameExitCall(
        result: LLVMCAPIBindings.LLVMValueRef?,
        thrown: LLVMCAPIBindings.LLVMValueRef?
    ) {
        guard let exitFunction = declareExternalFunction(
            named: "kk_gc_frame_exit",
            parameterTypes: [int64Type, int64Type],
            returnType: int64Type
        ) else { return }
        let returned = result.flatMap { bindings.isAggregateStructValue($0) ? nil : $0 } ?? zeroValue!
        let exception = thrown.flatMap { bindings.isAggregateStructValue($0) ? nil : $0 } ?? zeroValue!
        _ = bindings.buildCall(
            builder,
            functionType: exitFunction.type,
            callee: exitFunction.value,
            arguments: [returned, exception],
            name: nameCounter.nextName("gc_frame_exit_")
        )
    }

    func emitGCFrameExit(
        result: LLVMCAPIBindings.LLVMValueRef? = nil,
        thrown: LLVMCAPIBindings.LLVMValueRef? = nil,
        returnValue: LLVMCAPIBindings.LLVMValueRef
    ) {
        let hasHandoff = (thrown ?? result).map { !bindings.isAggregateStructValue($0) } ?? false
        let plan = requireLeanResult(LeanGCFrameExitPlanner.plan(
            rootFrameInstalled: gcRootFrameActive,
            handoffReturn: hasHandoff,
            exceptional: thrown != nil
        ))
        precondition(plan.rootFrameExitCount == (gcRootFrameActive ? 1 : 0) && plan.handoffPendingRoot == hasHandoff)
        for event in plan.events {
            switch event {
            case .frameExit:
                emitGCFrameExitCall(result: result, thrown: thrown)
            case .returnValue:
                _ = bindings.buildRet(builder, value: returnValue)
            }
        }
    }

    func emitThrowingReturn(_ thrown: LLVMCAPIBindings.LLVMValueRef, suffix: String) {
        storeOutThrownIfNonNull(thrown, suffix: suffix)
        emitGCFrameExit(thrown: thrown, returnValue: zeroReturnValue)
    }

    private func isGCRootReferenceType(_ type: TypeID?) -> Bool {
        if let cached = gcTypeRootEligibility[type] { return cached }
        let isRoot = LeanGCRootFramePlanner.isReferenceType(type.flatMap { typeSystem?.kind(of: $0) })
        gcTypeRootEligibility[type] = isRoot
        return isRoot
    }

    private func isGCRootGlobal(_ symbol: SymbolID) -> Bool {
        if let cached = gcGlobalRootEligibility[symbol] { return cached }
        let isRoot = LeanGCRootFramePlanner.isGlobalRoot(
            declaredGlobal: emitter.declaredGlobalsBySymbol[symbol],
            typeSystem: typeSystem,
            importedThreadLocal: {
                symbols?.annotations(for: symbol).contains {
                    KnownCompilerAnnotation.nativeThreadLocal.matches($0.annotationFQName)
                } == true
            },
            importedKind: { symbols?.symbol(symbol)?.kind }
        )
        gcGlobalRootEligibility[symbol] = isRoot
        return isRoot
    }

    private func appendGCRootFrameInstruction(
        _ kind: LeanGCRootFramePlanner.InstructionKind,
        expressions: [KIRExprID],
        eligibilityByExpressionID: inout [Int32: Bool],
        words: inout [UInt64]
    ) throws {
        guard !expressions.isEmpty else { return }
        let rootEligible = expressions.map { expressionID in
            if let cached = eligibilityByExpressionID[expressionID.rawValue] { return cached }
            let eligible = isGCRootReferenceType(module.arena.exprType(expressionID))
            eligibilityByExpressionID[expressionID.rawValue] = eligible
            return eligible
        }
        guard LeanGCRootFramePlanner.appendInstruction(
            kind,
            expressionIDs: expressions.map(\.rawValue),
            rootEligible: rootEligible,
            to: &words
        ) else {
            throw LLVMBackendError.nativeEmissionFailed("failed to encode Lean GC root frame input")
        }
    }

}
