import CompilerCore

extension NativeEmitter.FunctionEmissionContext {
    func prepareGCRootFrame(allocaBuilder: LLVMCAPIBindings.LLVMBuilderRef?) throws {
        let parameterIndices = function.params.indices.filter {
            usesRuntimeCallbackRawABI || isGCRootReferenceType(function.params[$0].type)
        }
        let expressionIDs = Set(function.body.flatMap(gcExpressionIDs(in:)))
            .filter { isGCRootReferenceType(module.arena.exprType($0)) }
            .sorted { $0.rawValue < $1.rawValue }
        let rootCount = parameterIndices.count + expressionIDs.count
        guard rootCount > 0 else { return }
        guard let rootPlan = LeanGCRootFramePlanner.slots(
            parameterIndices: parameterIndices,
            expressionIDs: expressionIDs.map(\.rawValue)
        ) else {
            throw LLVMBackendError.nativeEmissionFailed("Lean GC root frame planner unavailable")
        }
        guard bindings.typeOfFn != nil, bindings.getTypeKindFn != nil,
              let pointerType = typeLowering?.dataPointerType,
              let arrayType = bindings.arrayType(element: int64Type, count: rootCount),
              let arrayPointer = bindings.buildEntryAlloca(
                  type: arrayType,
                  name: "gc_root_slots",
                  entryBlock: builderState.entryBlock,
                  allocaBuilder: allocaBuilder,
                  fallbackBuilder: builder
              ),
              let pushFunction = declareExternalFunction(
                  named: "kk_gc_push_root_frame",
                  parameterTypes: [pointerType, int64Type],
                  returnType: int64Type
              ),
              let leaveFunction = declareExternalFunction(
                  named: "kk_gc_frame_leave",
                  parameterTypes: [int64Type, int64Type],
                  returnType: int64Type
              )
        else {
            throw LLVMBackendError.nativeEmissionFailed("failed to prepare GC root frame")
        }

        gcRootFrameActive = true
        gcRootFrameSlotCount = rootCount
        gcFrameLeaveFunction = leaveFunction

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

        for slot in Array(gcRootSlotsByParameter.values) + Array(gcRootSlotsByExpression.values) {
            guard bindings.buildStore(builder, value: zeroValue, pointer: slot) != nil else {
                throw LLVMBackendError.nativeEmissionFailed("failed to initialize GC root slot")
            }
        }
        // Register the frame with its raw reference parameters already in
        // place, so a collector never observes a partially published frame.
        for (parameterIndex, slot) in gcRootSlotsByParameter {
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
        guard let countValue = bindings.constInt(int64Type, value: UInt64(rootCount)) else {
            gcRootFrameActive = false
            throw LLVMBackendError.nativeEmissionFailed("failed to create GC root count")
        }
        guard let rootFramePointer = bindings.buildPointerCast(
            builder,
            value: arrayPointer,
            type: pointerType,
            name: nameCounter.nextName("gc_root_frame_")
        ) else {
            throw LLVMBackendError.nativeEmissionFailed("failed to cast GC root frame pointer")
        }
        guard bindings.buildCall(
            builder,
            functionType: pushFunction.type,
            callee: pushFunction.value,
            arguments: [rootFramePointer, countValue],
            name: nameCounter.nextName("gc_push_frame_")
        ) != nil else {
            throw LLVMBackendError.nativeEmissionFailed("failed to register GC root frame")
        }

        for (parameterIndex, slot) in gcRootSlotsByParameter {
            guard let value = parameterValues[function.params[parameterIndex].symbol] else {
                continue
            }
            emitGCRootStore(slot: slot, value: value, name: "gc_param_store_\(parameterIndex)")
        }
    }

    func emitGCRootStore(
        slot: LLVMCAPIBindings.LLVMValueRef,
        value: LLVMCAPIBindings.LLVMValueRef,
        name: String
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
        emitGCRootStore(slot: slot, value: value, name: "gc_expr_store_\(expressionID.rawValue)")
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

    func emitGCFrameLeave(returning value: LLVMCAPIBindings.LLVMValueRef?) {
        guard let leaveFunction = gcFrameLeaveFunction else {
            return
        }
        let rawValue = value.flatMap { bindings.isAggregateStructValue($0) ? nil : $0 } ?? zeroValue
        let hasRootFrame = bindings.constInt(int64Type, value: gcRootFrameActive ? 1 : 0) ?? zeroValue
        _ = bindings.buildCall(
            builder,
            functionType: leaveFunction.type,
            callee: leaveFunction.value,
            arguments: [rawValue, hasRootFrame],
            name: nameCounter.nextName("gc_leave_frame_")
        )
    }

    private func isValidGCFrameExitEventOrder(
        _ events: [LeanGCFrameExitPlanner.Event],
        rootFrameInstalled: Bool
    ) -> Bool {
        let expectedFrameLeaveCount = rootFrameInstalled ? 1 : 0
        guard events.count == expectedFrameLeaveCount + 3,
              events.filter({ $0 == .frameLeave }).count == expectedFrameLeaveCount,
              events.filter({ $0 == .shadowPop }).count == 1,
              events.filter({ $0 == .stackTraceExit }).count == 1,
              events.filter({ $0 == .returnValue }).count == 1,
              let shadowPop = events.firstIndex(of: .shadowPop),
              let stackTraceExit = events.firstIndex(of: .stackTraceExit),
              let returnValue = events.firstIndex(of: .returnValue)
        else { return false }
        return events.indices.allSatisfy { index in
            events[index] != .frameLeave || index < shadowPop
        } && shadowPop < stackTraceExit && stackTraceExit < returnValue
    }

    func emitGCFrameExit(
        handoff: LLVMCAPIBindings.LLVMValueRef?,
        result: LLVMCAPIBindings.LLVMValueRef? = nil,
        thrown: LLVMCAPIBindings.LLVMValueRef? = nil,
        returnValue: LLVMCAPIBindings.LLVMValueRef
    ) {
        let fallbackEvents: [LeanGCFrameExitPlanner.Event] = gcRootFrameActive
            ? [.frameLeave, .shadowPop, .stackTraceExit, .returnValue]
            : [.shadowPop, .stackTraceExit, .returnValue]
        let expectedRootFrameExitCount = gcRootFrameActive ? 1 : 0
        let hasHandoff = handoff.map { !bindings.isAggregateStructValue($0) } ?? false
        var events = fallbackEvents
        if let plan = LeanGCFrameExitPlanner.plan(
            rootFrameInstalled: gcRootFrameActive,
            handoffReturn: hasHandoff,
            exceptional: thrown != nil
        ), plan.rootFrameExitCount == expectedRootFrameExitCount,
           plan.handoffPendingRoot == hasHandoff,
           isValidGCFrameExitEventOrder(plan.events, rootFrameInstalled: gcRootFrameActive) {
            events = plan.events
        }
        for event in events {
            switch event {
            case .frameLeave:
                emitGCFrameLeave(returning: handoff)
            case .shadowPop:
                emitGCShadowPop(result: result, thrown: thrown)
            case .stackTraceExit:
                emitRuntimeStackTraceExit()
            case .returnValue:
                _ = bindings.buildRet(builder, value: returnValue)
            }
        }
    }

    private func isGCRootReferenceType(_ type: TypeID?) -> Bool {
        guard let type, let typeSystem else { return true }
        switch typeSystem.kind(of: type) {
        case .any, .classType, .typeParam, .functionType, .intersection, .kClassType,
             .primitive(_, .nullable), .primitive(_, .platformType):
            return true
        case .error, .unit, .nullableUnit, .platformUnit, .nothing, .stringStruct, .primitive(_, .nonNull):
            return false
        }
    }

    private func isGCRootGlobal(_ symbol: SymbolID) -> Bool {
        let declaredGlobal = module.arena.declarations.compactMap { declaration -> KIRGlobal? in
            guard case let .global(global) = declaration, global.symbol == symbol else {
                return nil
            }
            return global
        }.first
        if let declaredGlobal {
            return !declaredGlobal.isThreadLocal && isGCRootReferenceType(declaredGlobal.type)
        }
        if symbols?.annotations(for: symbol).contains(where: {
            KnownCompilerAnnotation.nativeThreadLocal.matches($0.annotationFQName)
        }) == true {
            return false
        }
        switch symbols?.symbol(symbol)?.kind {
        case .object, .property, .field, .backingField:
            // Some imported globals have a linker slot but no KIRGlobal entry.
            // Their serialized type is unavailable here, so retain their slot
            // conservatively; non-reference integer values are ignored by the
            // collector unless their bits match a registered object handle.
            return true
        default:
            return false
        }
    }

    private func gcExpressionIDs(in instruction: KIRInstruction) -> [KIRExprID] {
        switch instruction {
        case let .constValue(result, _):
            return [result]
        case let .binary(_, lhs, rhs, result):
            return [lhs, rhs, result]
        case let .jumpIfEqual(lhs, rhs, _), let .returnIfEqual(lhs, rhs):
            return [lhs, rhs]
        case let .unary(_, operand, result), let .nullAssert(operand, result):
            return [operand, result]
        case let .call(_, _, arguments, result, _, thrownResult, _, _):
            return arguments + [result, thrownResult].compactMap { $0 }
        case let .virtualCall(_, _, receiver, arguments, result, _, thrownResult, _):
            return [receiver] + arguments + [result, thrownResult].compactMap { $0 }
        case let .jumpIfNotNull(value, _), let .rethrow(value), let .returnValue(value), let .resumeNonLocalReturn(value):
            return [value]
        case let .copy(from, to):
            return [from, to]
        case let .storeGlobal(value, _):
            return [value]
        case let .loadGlobal(result, _):
            return [result]
        case let .nonLocalReturn(value, _):
            return value.map { [$0] } ?? []
        case let .beginNonLocalReturnScope(value, _, _):
            return [value]
        case .nop, .beginBlock, .endBlock, .label, .jump, .returnUnit,
             .endNonLocalReturnScope, .beginFinallyGuard, .endFinallyGuard,
             .beginFinallyCleanup, .endFinallyCleanup:
            return []
        }
    }

}
