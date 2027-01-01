// swiftlint:disable file_length
import Foundation
import CompilerCore

/// SourceManager is read-only during emission. Consecutive lowered
/// instructions often carry exactly the same source position, so retain
/// just the last resolved location for this function.
struct NativeStackTraceLocationCache {
    struct Location: Equatable {
        let fileName: String
        let line: Int
    }

    let sourceManager: SourceManager
    private var lastSource: SourceLocation?
    private var lastResult: Location?

    init(sourceManager: SourceManager) {
        self.sourceManager = sourceManager
    }

    mutating func lookup(_ source: SourceLocation) -> Location? {
        if lastSource == source { return lastResult }
        let location = sourceManager.lineColumn(of: source)
        let result: Location?
        if location.line > 0 {
            let path = sourceManager.path(of: source.file)
            result = Location(fileName: URL(fileURLWithPath: path).lastPathComponent, line: location.line)
        } else {
            result = nil
        }
        lastSource = source
        lastResult = result
        return result
    }
}

extension NativeEmitter.FunctionEmissionContext {

    func prepareRuntimeStackTraceEntry() {
        guard let className = stackTraceStringPointer(stackTraceMetadata.className, suffix: "class"),
              let methodName = stackTraceStringPointer(stackTraceMetadata.methodName, suffix: "method"),
              let fileName = stackTraceStringPointer(stackTraceMetadata.initialFileName, suffix: "file"),
              let line = bindings.constInt(int64Type, value: UInt64(max(0, stackTraceMetadata.initialLine)))
        else {
            return
        }
        gcFrameStackTraceArguments = [className, methodName, fileName, line]
        stackTraceFrameEntered = true
    }

    func emitRuntimeStackTraceLocation(fileName: String, line: Int, suffix: String) {
        guard stackTraceFrameEntered,
              line > 0,
              stackTraceLastFileName != fileName || stackTraceLastLine != line,
              let updateFunction = declareExternalFunction(
                  named: "kk_runtime_stack_trace_set_location",
                  argumentCount: 2,
                  appendThrownChannel: false
              ),
              let fileNameValue = stackTraceStringPointer(fileName, suffix: "location_\(suffix)"),
              let lineValue = bindings.constInt(int64Type, value: UInt64(line))
        else {
            return
        }
        _ = bindings.buildCall(
            builder,
            functionType: updateFunction.type,
            callee: updateFunction.value,
            arguments: [fileNameValue, lineValue],
            name: nameCounter.nextName("stack_trace_location_")
        )
        stackTraceLastFileName = fileName
        stackTraceLastLine = line
    }

    private func stackTraceStringPointer(
        _ value: String,
        suffix: String
    ) -> LLVMCAPIBindings.LLVMValueRef? {
        guard let stringPointer = bindings.buildGlobalStringPtr(
            builder,
            value: value,
            name: nameCounter.nextName("stack_trace_\(suffix)_")
        ) else {
            return nil
        }
        return bindings.buildPtrToInt(
            builder,
            value: stringPointer,
            type: int64Type,
            name: nameCounter.nextName("stack_trace_\(suffix)_raw_")
        )
    }

    private func debugSourceCoordinates(
        for choice: LeanNativeSourceLocationPlanner.PositionChoice,
        instructionIndex: Int? = nil
    ) -> (line: Int, column: Int)? {
        guard let range = sourceRange(for: choice, instructionIndex: instructionIndex),
              let sourceManager else { return nil }
        let position = sourceManager.lineColumn(of: range.start)
        return (position.line, position.column)
    }

    private func debugSourceFile(
        for choice: LeanNativeSourceLocationPlanner.FileChoice,
        instructionIndex: Int? = nil,
        in diContext: NativeEmitter.DebugInfoContext
    ) -> LLVMCAPIBindings.LLVMMetadataRef {
        switch choice {
        case .defaultFile:
            return diContext.file
        case .function:
            return function.sourceRange.flatMap { diContext.diFiles[$0.start.file] } ?? diContext.file
        case .instruction:
            guard let instructionIndex else { return diContext.file }
            return sourceRange(for: .instruction, instructionIndex: instructionIndex)
                .flatMap { diContext.diFiles[$0.start.file] } ?? diContext.file
        }
    }

    private func unusedCallResults(iteratorNext: InternedString) -> (
        iteratorResults: Set<KIRExprID>, intConversions: Set<Int>
    ) {
        let boxInt = interner.intern("kk_box_int")
        let unboxInt = interner.intern("kk_unbox_int")
        var iteratorResults: Set<KIRExprID> = []
        var pairs: [(index: Int, box: KIRExprID, value: KIRExprID)] = []
        var reads: [KIRExprID: Int] = [:]
        for (index, instruction) in function.body.enumerated() {
            if case let .call(_, callee, arguments, result?, true, _, false, _) = instruction,
               callee == iteratorNext, arguments.count == 1
            {
                iteratorResults.insert(result)
            }
            // Inlining an erased lambda can leave a box immediately consumed by
            // an unused parameter conversion. Neither call may bind to user code.
            guard case let .call(nil, unbox, arguments, value?, false, nil, false, nil) = instruction,
                  unbox == unboxInt, arguments.count == 1, index > 0,
                  case let .call(nil, box, inputs, boxed?, false, nil, false, nil) = function.body[index - 1],
                  box == boxInt, inputs.count == 1, arguments[0] == boxed,
                  internalFunctionsByLookupKey[.init(name: interner.resolve(box), parameterCount: 1)] == nil,
                  internalFunctionsByLookupKey[.init(name: interner.resolve(unbox), parameterCount: 1)] == nil
            else { continue }
            pairs.append((index, boxed, value))
            reads[boxed] = 0
            reads[value] = 0
        }
        // Ignore the emitter's root bookkeeping, but count application reads
        // anywhere in the original body, including dead tails.
        for instruction in function.body {
            if iteratorResults.isEmpty, pairs.isEmpty { break }
            forEachUseExpression(for: instruction) { use in
                iteratorResults.remove(use)
                if !pairs.isEmpty {
                    reads[use]? += 1
                }
            }
        }

        var intConversions: Set<Int> = []
        for pair in pairs where reads[pair.box] == 1 && reads[pair.value] == 0 {
            intConversions.insert(pair.index - 1)
            intConversions.insert(pair.index)
        }
        return (iteratorResults, intConversions)
    }

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    func emitBody() throws {
        guard let builder = bindings.createBuilder(context: context) else {
            throw LLVMBackendError.nativeEmissionFailed("LLVMCreateBuilderInContext returned null")
        }
        self.builder = builder
        defer {
            if diContext != nil {
                bindings.clearCurrentDebugLocation(builder)
            }
            bindings.disposeBuilder(builder)
        }

        if let diContext,
           let subprogram = diContext.subprograms[function.symbol],
           bindings.debugLocationAvailable
        {
            let position = debugSourceCoordinates(for: sourceLocationPlan.functionPosition)
            let funcLine = UInt32(position?.line ?? 0)
            let funcCol = UInt32(position?.column ?? 0)
            if let loc = bindings.createDebugLocation(
                context: context,
                line: funcLine,
                column: funcCol,
                scope: subprogram
            ) {
                bindings.setCurrentDebugLocation(builder, location: loc)
            }
        }

        guard let entryBlock = bindings.appendBasicBlock(context: context, function: llvmFunction.value, name: "entry") else {
            throw LLVMBackendError.nativeEmissionFailed("failed to create entry block")
        }

        // Dedicated builder for stack slots. Slots requested while a loop body is
        // being emitted must be allocated in the entry block, otherwise every
        // iteration allocates a fresh slot and long loops overflow the stack.
        let allocaBuilder = bindings.createBuilder(context: context)
        defer {
            if let allocaBuilder {
                bindings.disposeBuilder(allocaBuilder)
            }
        }

        for case let .label(id) in function.body {
            _ = blockForLabel(id)
        }

        for (index, parameter) in function.params.enumerated() {
            guard let value = bindings.getParam(function: llvmFunction.value, index: UInt32(index)) else {
                continue
            }
            parameterValues[parameter.symbol] = value
        }

        bindings.positionBuilder(builder, at: entryBlock)

        if let diContext,
           let subprogram = diContext.subprograms[function.symbol],
           let int64DIType = diContext.int64DIType,
           bindings.localVariableAvailable,
           bindings.debugLocationAvailable
        {
            let funcLine = UInt32(debugSourceCoordinates(for: sourceLocationPlan.functionPosition)?.line ?? 0)
            let funcDIFile = debugSourceFile(for: sourceLocationPlan.functionFile, in: diContext)
            let emptyExpr = bindings.diBuilderCreateExpression(diContext.diBuilder)
            for (index, parameter) in function.params.enumerated() {
                guard let paramValue = parameterValues[parameter.symbol] else {
                    continue
                }
                let paramName = "arg\(index)"
                guard let diVar = bindings.diBuilderCreateParameterVariable(
                    diContext.diBuilder,
                    scope: subprogram,
                    name: paramName,
                    argNo: UInt32(index + 1),
                    file: funcDIFile,
                    lineNo: funcLine,
                    type: int64DIType
                ) else {
                    continue
                }
                let parameterType = usesRuntimeCallbackRawABI
                    ? int64Type
                    : loweredLLVMType(for: parameter.type)
                let paramAlloca = bindings.buildAlloca(builder, type: parameterType, name: "dbg_\(paramName)")
                if let paramAlloca {
                    _ = bindings.buildStore(builder, value: paramValue, pointer: paramAlloca)
                    if let debugLoc = bindings.createDebugLocation(
                        context: context, line: funcLine, column: 0, scope: subprogram
                    ) {
                        _ = bindings.diBuilderInsertDeclareAtEnd(
                            diContext.diBuilder,
                            storage: paramAlloca,
                            varInfo: diVar,
                            expr: emptyExpr,
                            debugLoc: debugLoc,
                            block: entryBlock
                        )
                    }
                }
            }
        }
        outThrownParameter = bindings.getParam(
            function: llvmFunction.value,
            index: UInt32(function.params.count)
        )

        guard let zeroValue = bindings.constInt(int64Type, value: 0) else {
            throw LLVMBackendError.nativeEmissionFailed("LLVMConstInt returned null")
        }
        self.zeroValue = zeroValue
        zeroReturnValue = if returnsRawStringRuntimeCallback {
            zeroValue
        } else {
            zeroLLVMValue(for: function.returnType) ?? zeroValue
        }
        guard let undefThrownPointer = bindings.getUndef(type: outThrownPointerType) else {
            throw LLVMBackendError.nativeEmissionFailed("LLVMGetUndef for outThrown pointer returned null")
        }
        nullThrownPointer = bindings.constPointerNull(outThrownPointerType) ?? undefThrownPointer

        bindings.positionBuilder(builder, at: entryBlock)
        currentBlock = entryBlock
        builderState = NativeEmitter.EmissionBuilderState(
            builder: builder,
            int64Type: int64Type,
            zeroValue: zeroValue,
            context: context,
            module: llvmModule,
            typeLowering: typeLowering,
            entryBlock: entryBlock,
            allocaBuilder: allocaBuilder,
            internalFunctions: internalFunctions
        )


        // KIR temporaries are not strict SSA values: inline expansion and
        // throw-aware control flow can route multiple predecessor blocks to a
        // later use even when the temporary has only one syntactic assignment.
        // Keeping such a result as an LLVM SSA value produces invalid IR when
        // its defining block does not dominate the merge block. Materialize
        // assignment targets in entry-block slots; optimized pipelines promote
        // the safe cases back to SSA with mem2reg.
        for target in assignmentTargetPlan.firstSeenTargets {
            if copyTargetAllocas[target.rawValue] == nil,
               let alloca = bindings.buildAlloca(
                   builder,
                   type: loweredLLVMType(for: module.arena.exprType(target)),
                   name: nameCounter.nextName("copy_slot_")
               )
            {
                let initialValue = zeroLLVMValue(for: module.arena.exprType(target)) ?? zeroValue
                _ = bindings.buildStore(builder, value: initialValue, pointer: alloca)
                copyTargetAllocas[target.rawValue] = alloca
            }
        }

        stringAggregateBridge = NativeEmitter.StringAggregateBridgeContext(
            emitter: emitter,
            state: builderState,
            typeSystem: typeSystem,
            outParameterPointerType: outThrownPointerType,
            declareTypedExternalFunction: { [weak self] name, parameterTypes, returnType in
                self?.declareExternalFunction(
                    named: name,
                    parameterTypes: parameterTypes,
                    returnType: returnType
                )
            }
        )

        storeOutThrownIfNonNull(zeroValue, suffix: "entry")
        prepareRuntimeStackTraceEntry()
        try prepareGCSafepoints()
        // Root slots are only stack memory until kk_gc_frame_enter enrols the
        // mutator and publishes them together. The frame (and its stack-trace
        // entry) is entered before the overflow check so a StackOverflowError
        // still records the overflowing frame.
        try prepareGCRootFrame()
        try emitGCFrameEnter()
        emitStackOverflowGuard()
        emitGCShadowParameterRoots()

        if usesRuntimeCallbackRawABI {
            for (index, parameter) in function.params.enumerated() where stringAggregateBridge.isStringAggregateType(parameter.type) {
                guard let rawValue = parameterValues[parameter.symbol] else {
                    continue
                }
                parameterValues[parameter.symbol] = stringAggregateBridge.bridgeRuntimeRawToStringAggregate(
                    rawValue,
                    suffix: "runtime_callback_param_\(index)"
                ) ?? rawValue
            }
        }

        coroutineRegisterRootFunction = declareExternalFunction(
            named: "kk_register_coroutine_root",
            argumentCount: 1,
            appendThrownChannel: false
        )
        coroutineUnregisterRootFunction = declareExternalFunction(
            named: "kk_unregister_coroutine_root",
            argumentCount: 1,
            appendThrownChannel: false
        )
        let liveness = withSubPhaseTiming("gcRootLiveness", timer: emitter.phaseTimer, accumulating: true) {
            computeFunctionLivenessAnalysis()
        }

        let functionPointer = interner.intern("kk_function_value_fn_ptr")
        let functionEnvironment = interner.intern("kk_function_value_closure_raw")
        var pendingEnvironment: (result: KIRExprID, value: LLVMCAPIBindings.LLVMValueRef)?
        let iteratorNext = interner.intern("kk_iterator_next")
        let iteratorNextDiscard = interner.intern("__kk_iterator_next_discard")
        let unused = unusedCallResults(iteratorNext: iteratorNext)

        for (instructionIndex, instruction) in function.body.enumerated() {
            // Lowering may leave dead expression tails after an unconditional
            // terminator (for example, a synthesized Unit return after rethrow).
            // Only a label can start a new reachable insertion block; emitting any
            // other instruction here would place LLVM instructions after the
            // current block's terminator.
            let entryTerminated = bindings.hasTerminator(currentBlock)
            if entryTerminated {
                guard case .label = instruction else {
                    continue
                }
            }

            let instructionPlan = sourceLocationPlan.instructions[instructionIndex]
            var deferredLabelLocation: NativeStackTraceLocationCache.Location?
            if let instructionRange = sourceRange(
                for: instructionPlan.runtimeStackTracePosition,
                instructionIndex: instructionIndex
            ), let location = stackTraceLocationCache?.lookup(instructionRange.start)
            {
                if entryTerminated {
                    deferredLabelLocation = location
                } else {
                    emitRuntimeStackTraceLocation(
                        fileName: location.fileName,
                        line: location.line,
                        suffix: "\(instructionIndex)"
                    )
                }
            }

            if let diContext,
               let subprogram = diContext.subprograms[function.symbol],
               bindings.debugLocationAvailable
            {
                let position = debugSourceCoordinates(
                    for: instructionPlan.debugPosition,
                    instructionIndex: instructionIndex
                )
                let instrLine = UInt32(position?.line ?? 0)
                let instrCol = UInt32(position?.column ?? 0)
                if instrLine > 0,
                   let loc = bindings.createDebugLocation(
                       context: context,
                       line: instrLine,
                       column: instrCol,
                       scope: subprogram
                   )
                {
                    bindings.setCurrentDebugLocation(builder, location: loc)
                }
            }

            // The location bookkeeping above cannot terminate or change the
            // insertion block. Non-label instructions passed the entry guard.
            switch instruction {
            case .nop, .beginBlock, .endBlock, .beginFinallyGuard, .endFinallyGuard,
                 .beginNonLocalReturnScope, .endNonLocalReturnScope, .beginFinallyCleanup, .endFinallyCleanup:
                continue

            case let .label(id):
                guard let destination = blockForLabel(id) else {
                    continue
                }
                if !bindings.hasTerminator(currentBlock) {
                    _ = bindings.buildBr(builder, destination: destination)
                }
                currentBlock = destination
                bindings.positionBuilder(builder, at: destination)
                // A label following a terminator has no insertion point in
                // its preceding block. Emit its location in the destination.
                if let location = deferredLabelLocation,
                   !bindings.hasTerminator(currentBlock)
                {
                    emitRuntimeStackTraceLocation(
                        fileName: location.fileName,
                        line: location.line,
                        suffix: "\(instructionIndex)"
                    )
                }
                if instructionIndex < liveness.deadOnLabelEntry.count {
                    clearDeadGCRoots(liveness.deadOnLabelEntry[instructionIndex])
                }
                emitGCSafepoint()

            case let .jump(target):
                guard let destination = blockForLabel(target)
                else {
                    continue
                }
                _ = bindings.buildBr(builder, destination: destination)

            case let .jumpIfEqual(lhs, rhs, target):
                guard let thenBlock = blockForLabel(target),
                      let continueBlock = bindings.appendBasicBlock(
                          context: context,
                          function: llvmFunction.value,
                          name: "if_cont_\(instructionIndex)"
                      )
                else {
                    continue
                }
                let (lhsValue, rhsValue) = rawComparableValues(lhs: lhs, rhs: rhs)
                let condition = bindings.buildICmpEqual(
                    builder,
                    lhs: lhsValue,
                    rhs: rhsValue,
                    name: "if_cmp_\(instructionIndex)"
                )
                _ = bindings.buildCondBr(
                    builder,
                    condition: condition,
                    thenBlock: thenBlock,
                    elseBlock: continueBlock
                )
                currentBlock = continueBlock
                bindings.positionBuilder(builder, at: continueBlock)
                if instructionIndex < liveness.deadOnFallthrough.count {
                    clearDeadGCRoots(liveness.deadOnFallthrough[instructionIndex])
                }

            case let .constValue(result, value):
                let constLLVMValue = valueForConstant(value, expressionRawID: result.rawValue)
                storeResult(result, constLLVMValue)

                if let diContext,
                   let subprogram = diContext.subprograms[function.symbol],
                   let int64DIType = diContext.int64DIType,
                   bindings.localVariableAvailable,
                   bindings.debugLocationAvailable,
                   case let .symbolRef(localSymbol) = value,
                   !parameterValues.keys.contains(localSymbol)
                {
                    let varName = nameCounter.nextName("local_")
                    let varLine = UInt32(debugSourceCoordinates(
                        for: instructionPlan.localVariablePosition,
                        instructionIndex: instructionIndex
                    )?.line ?? 0)
                    let varDIFile = debugSourceFile(
                        for: instructionPlan.localVariableFile,
                        instructionIndex: instructionIndex,
                        in: diContext
                    )
                    if let diVar = bindings.diBuilderCreateAutoVariable(
                        diContext.diBuilder,
                        scope: subprogram,
                        name: varName,
                        file: varDIFile,
                        lineNo: varLine,
                        type: int64DIType
                    ) {
                        let emptyExpr = bindings.diBuilderCreateExpression(diContext.diBuilder)
                        let debugStorageType = loweredLLVMType(for: module.arena.exprType(result))
                        let localAlloca = copyTargetAllocas[result.rawValue]
                            ?? stringAggregateBridge.buildEntrySlot(name: "dbg_\(varName)", type: debugStorageType)
                        if let localAlloca {
                            if copyTargetAllocas[result.rawValue] == nil {
                                _ = bindings.buildStore(builder, value: constLLVMValue, pointer: localAlloca)
                            }
                            if let debugLoc = bindings.createDebugLocation(
                                context: context, line: varLine, column: 0, scope: subprogram
                            ) {
                                _ = bindings.diBuilderInsertDeclareAtEnd(
                                    diContext.diBuilder,
                                    storage: localAlloca,
                                    varInfo: diVar,
                                    expr: emptyExpr,
                                    debugLoc: debugLoc,
                                    block: currentBlock
                                )
                            }
                        }
                    }
                }

            case let .binary(op, lhs, rhs, result):
                let lhsValue = resolveValue(lhs)
                let rhsValue = resolveValue(rhs)
                let lowered: LLVMCAPIBindings.LLVMValueRef? = switch op {
                case .add:
                    bindings.buildAdd(builder, lhs: lhsValue, rhs: rhsValue, name: "bin_add_\(instructionIndex)")
                case .subtract:
                    bindings.buildSub(builder, lhs: lhsValue, rhs: rhsValue, name: "bin_sub_\(instructionIndex)")
                case .multiply:
                    bindings.buildMul(builder, lhs: lhsValue, rhs: rhsValue, name: "bin_mul_\(instructionIndex)")
                case .divide:
                    bindings.buildSDiv(builder, lhs: lhsValue, rhs: rhsValue, name: "bin_div_\(instructionIndex)")
                case .modulo:
                    if let quotient = bindings.buildSDiv(builder, lhs: lhsValue, rhs: rhsValue, name: "bin_mod_q_\(instructionIndex)"),
                       let product = bindings.buildMul(builder, lhs: quotient, rhs: rhsValue, name: "bin_mod_p_\(instructionIndex)")
                    {
                        bindings.buildSub(builder, lhs: lhsValue, rhs: product, name: "bin_mod_\(instructionIndex)")
                    } else {
                        nil
                    }
                case .equal:
                    if let compared = bindings.buildICmpEqual(
                        builder,
                        lhs: lhsValue,
                        rhs: rhsValue,
                        name: "bin_eq_\(instructionIndex)"
                    ) {
                        bindings.buildZExt(builder, value: compared, type: int64Type, name: "bin_eq64_\(instructionIndex)")
                    } else {
                        nil
                    }
                case .notEqual, .lessThan, .lessOrEqual, .greaterThan, .greaterOrEqual:
                    nil
                case .logicalAnd, .logicalOr:
                    nil
                }
                storeResult(result, lowered)

            case let .unary(_, operand, result):
                storeResult(result, resolveValue(operand))

            case let .nullAssert(operand, result):
                let operandValue = resolveValue(operand)
                // A `.nullAssert` materialized after OperatorLoweringPass (an
                // imported inline body, e.g. `implicitNotNull`) reaches codegen
                // unlowered. On an operand whose non-null unboxed representation
                // cannot encode a null value — a raw primitive slot, or the
                // flat payload of an unboxed value class — the sentinel bit
                // pattern is a legitimate value (`Long.MIN_VALUE`/`-0.0`, or
                // `V(null)`), never a null reference, so the probe would throw
                // on valid values; store the operand verbatim like the lowering
                // passes do (KUU-3899).
                let operandProbeCannotBeNull = if let operandType = module.arena.exprType(operand),
                                                  let typeSystem
                {
                    nullAssertProbeCannotBeNull(
                        typeSystem.kind(of: operandType),
                        types: typeSystem,
                        symbols: symbols
                    )
                } else {
                    false
                }
                if operandProbeCannotBeNull {
                    storeResult(result, operandValue)
                    // Still run the per-instruction dead-root clearance.
                    break
                }
                if let notNullFunc = declareExternalFunction(
                    named: "kk_op_notnull",
                    argumentCount: 1,
                    appendThrownChannel: true
                ),
                   let thrownSlot = allocateI64Slot(name: "notnull_thrown_\(instructionIndex)")
                {
                    let callValue = bindings.buildCall(
                        builder,
                        functionType: notNullFunc.type,
                        callee: notNullFunc.value,
                        arguments: [operandValue, thrownSlot],
                        name: "notnull_\(instructionIndex)"
                    )
                    storeResult(result, callValue)
                    if let thrownValue = bindings.buildLoad(
                        builder,
                        type: int64Type,
                        pointer: thrownSlot,
                        name: "notnull_thrown_val_\(instructionIndex)"
                    ) {
                        emitThrownSlotBranch(
                            from: thrownValue, instructionIndex: instructionIndex,
                            namePrefix: "notnull_", continuationName: "notnull_cont_\(instructionIndex)"
                        )
                    }
                } else {
                    storeResult(result, operandValue)
                }

            case let .call(symbol, callee, arguments, result, usesThrownChannel, thrownResult, isSuperCall, qualifiedSuperType):
                if unused.intConversions.contains(instructionIndex) { break }
                if let pending = pendingEnvironment, pending.result == result {
                    pendingEnvironment = nil
                    rawResultValues[pending.result.rawValue] = pending.value
                    storeResult(pending.result, pending.value)
                    break
                }
                if callee == functionPointer, symbol == nil, !usesThrownChannel, thrownResult == nil,
                   !isSuperCall, qualifiedSuperType == nil, arguments.count == 1,
                   let result, result != arguments[0], instructionIndex + 1 < function.body.count,
                   case let .call(nil, next, inputs, environment?, false, nil, false, nil) = function.body[instructionIndex + 1],
                   next == functionEnvironment, arguments == inputs, result != environment, environment != arguments[0],
                   internalFunctionsByLookupKey[.init(name: interner.resolve(callee), parameterCount: 1)] == nil,
                   internalFunctionsByLookupKey[.init(name: interner.resolve(next), parameterCount: 1)] == nil,
                   let pair = emitFunctionValuePair(resolveValue(arguments[0]), at: instructionIndex) {
                    rawResultValues[result.rawValue] = pair.pointer
                    storeResult(result, pair.pointer)
                    pendingEnvironment = (environment, pair.environment)
                    break
                }
                let discardIteratorValue = callee == iteratorNext && usesThrownChannel
                    && !isSuperCall && arguments.count == 1
                    && (result.map { unused.iteratorResults.contains($0) } ?? true)
                emitDirectCall(
                    symbol: discardIteratorValue ? nil : symbol,
                    callee: discardIteratorValue ? iteratorNextDiscard : callee,
                    arguments: arguments,
                    result: discardIteratorValue ? nil : result,
                    usesThrownChannel: usesThrownChannel,
                    thrownResult: thrownResult,
                    instructionIndex: instructionIndex
                )

            case let .virtualCall(symbol, callee, receiver, arguments, result, usesThrownChannel, thrownResult, dispatch):
                emitVirtualCall(
                    symbol: symbol,
                    callee: callee,
                    receiver: receiver,
                    arguments: arguments,
                    result: result,
                    usesThrownChannel: usesThrownChannel,
                    thrownResult: thrownResult,
                    dispatch: dispatch,
                    instructionIndex: instructionIndex
                )

            case let .jumpIfNotNull(value, target):
                let resolved = resolveValue(value)
                let valueType = module.arena.exprType(value)
                func emitBranch(_ condition: LLVMCAPIBindings.LLVMValueRef) -> Bool {
                    guard let targetBlock = blockForLabel(target),
                          let fallthroughBlock = bindings.appendBasicBlock(
                              context: context,
                              function: llvmFunction.value,
                              name: "jnn_cont_\(instructionIndex)"
                          )
                    else { return false }
                    _ = bindings.buildCondBr(builder, condition: condition, thenBlock: targetBlock, elseBlock: fallthroughBlock)
                    currentBlock = fallthroughBlock
                    bindings.positionBuilder(builder, at: fallthroughBlock)
                    if instructionIndex < liveness.deadOnFallthrough.count {
                        clearDeadGCRoots(liveness.deadOnFallthrough[instructionIndex])
                    }
                    return true
                }
                if let valueType,
                   let typeLowering,
                   let typeSystem,
                   case .stringStruct = typeSystem.kind(of: valueType),
                   let dataPointer = bindings.buildExtractValue(
                       builder,
                       aggregate: resolved,
                       index: 0,
                       name: "jnn_string_data_\(instructionIndex)"
                   ),
                   let nullPointer = bindings.constPointerNull(typeLowering.dataPointerType),
                   let condition = bindings.buildICmpNotEqual(
                       builder,
                       lhs: dataPointer,
                       rhs: nullPointer,
                       name: "jnn_string_nonnull_\(instructionIndex)"
                   ),
                   emitBranch(condition)
                {
                    continue
                }
                let nullSentinel = bindings.constInt(
                    int64Type,
                    value: UInt64(bitPattern: Int64.min),
                    signExtend: true
                ) ?? zeroValue
                let isNonZero = bindings.buildICmpNotEqual(
                    builder,
                    lhs: resolved,
                    rhs: zeroValue,
                    name: "jnn_nonzero_\(instructionIndex)"
                )
                let isNotSentinel = bindings.buildICmpNotEqual(
                    builder,
                    lhs: resolved,
                    rhs: nullSentinel,
                    name: "jnn_nonsentinel_\(instructionIndex)"
                )
                let condition: LLVMCAPIBindings.LLVMValueRef? = if nullableRawScalarPreservesZero(valueType) {
                    isNotSentinel
                } else if let isNonZero,
                          let isNotSentinel
                {
                    bindings.buildAnd(
                        builder,
                        lhs: isNonZero,
                        rhs: isNotSentinel,
                        name: "jnn_cond_\(instructionIndex)"
                    )
                } else {
                    nil
                }
                if let condition {
                    _ = emitBranch(condition)
                }

            case let .copy(from, to):
                var copySource = resolveValue(from)
                let fromType = module.arena.exprType(from)
                let toType = module.arena.exprType(to)
                if let targetExpr = module.arena.expr(to),
                   case let .symbolRef(targetSymbol) = targetExpr,
                   let globalPtr = globalVariables[targetSymbol]
                {
                    if stringAggregateBridge.isStringAggregateType(fromType) {
                        copySource = stringAggregateBridge.bridgeStringAggregateToRuntimeRaw(
                            copySource,
                            suffix: "copy_global_\(instructionIndex)"
                        ) ?? copySource
                    }
                    emitGCGlobalStore(symbol: targetSymbol, pointer: globalPtr, value: copySource)
                } else {
                    copySource = coerceStringValueForType(
                        copySource, from: fromType, to: toType,
                        suffix: "copy_\(instructionIndex)"
                    )
                    storeAssignment(to, copySource)
                }

            case let .storeGlobal(value, symbol):
                var resolved = resolveValue(value)
                if stringAggregateBridge.isStringAggregateType(module.arena.exprType(value)) {
                    resolved = stringAggregateBridge.bridgeStringAggregateToRuntimeRaw(
                        resolved,
                        suffix: "store_global_\(instructionIndex)"
                    ) ?? resolved
                }
                if let globalPtr = globalVariables[symbol] {
                    registerGCRootForGlobal(symbol, slot: globalPtr)
                    emitGCGlobalStore(symbol: symbol, pointer: globalPtr, value: resolved)
                }

            case let .loadGlobal(result, symbol):
                if let globalPtr = globalVariables[symbol] {
                    registerGCRootForGlobal(symbol, slot: globalPtr)
                    if let loaded = bindings.buildLoad(
                        builder, type: int64Type, pointer: globalPtr,
                        name: nameCounter.nextName("load_global_")
                    ) {
                        let loadedValue = if stringAggregateBridge.isStringAggregateType(module.arena.exprType(result)) {
                            stringAggregateBridge.bridgeRuntimeRawToStringAggregate(
                                loaded,
                                suffix: "load_global_\(instructionIndex)"
                            ) ?? loaded
                        } else {
                            loaded
                        }
                        storeResult(result, loadedValue)
                    }
                } else {
                    let missingValue = if stringAggregateBridge.isStringAggregateType(module.arena.exprType(result)) {
                        stringAggregateBridge.bridgeRuntimeRawToStringAggregate(
                            zeroValue,
                            suffix: "load_global_missing_\(instructionIndex)"
                        ) ?? zeroValue
                    } else {
                        zeroValue
                    }
                    storeResult(result, missingValue)
                }

            case let .rethrow(value):
                let resolved = resolveValue(value)
                emitThrowingReturn(resolved, suffix: "rethrow_\(instructionIndex)")

            case let .returnIfEqual(lhs, rhs):
                guard let trueBlock = bindings.appendBasicBlock(
                          context: context,
                          function: llvmFunction.value,
                          name: "ret_if_true_\(instructionIndex)"
                      ),
                      let falseBlock = bindings.appendBasicBlock(
                          context: context,
                          function: llvmFunction.value,
                          name: "ret_if_false_\(instructionIndex)"
                      )
                else {
                    continue
                }

                let (lhsValue, rhsValue) = rawComparableValues(lhs: lhs, rhs: rhs)
                let condition = bindings.buildICmpEqual(builder, lhs: lhsValue, rhs: rhsValue, name: "ret_if_cmp_\(instructionIndex)")
                _ = bindings.buildCondBr(builder, condition: condition, thenBlock: trueBlock, elseBlock: falseBlock)

                bindings.positionBuilder(builder, at: trueBlock)
                emitGCFrameExit(result: lhsValue, returnValue: lhsValue)

                currentBlock = falseBlock
                bindings.positionBuilder(builder, at: falseBlock)
                if instructionIndex < liveness.deadOnFallthrough.count {
                    clearDeadGCRoots(liveness.deadOnFallthrough[instructionIndex])
                }

            case .returnUnit:
                emitGCFrameExit(returnValue: zeroReturnValue)

            case let .returnValue(value):
                let returnValue = valueForReturn(value, label: "return", instructionIndex: instructionIndex)
                emitGCFrameExit(result: returnValue, returnValue: returnValue)

            case .resumeNonLocalReturn:
                assertionFailure("resumeNonLocalReturn reached codegen -- InlineLoweringPass should have converted it")
                continue

            case let .nonLocalReturn(value, _):
                assertionFailure("nonLocalReturn reached codegen -- InlineLoweringPass should have converted it")
                if let value {
                    let returnValue = valueForReturn(value, label: "nonlocal_return", instructionIndex: instructionIndex)
                    emitGCFrameExit(result: returnValue, returnValue: returnValue)
                } else {
                    emitGCFrameExit(returnValue: zeroReturnValue)
                }
            }
            if instructionIndex < liveness.deadAfterInstruction.count {
                clearDeadGCRoots(liveness.deadAfterInstruction[instructionIndex])
            }
        }

        if !bindings.hasTerminator(currentBlock) {
            emitGCFrameExit(returnValue: zeroReturnValue)
        }
    }

}
