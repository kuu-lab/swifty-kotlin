
import RuntimeABI

/// Chosen to avoid collision with user labels and tailrec loop-head labels.
let coroutineDispatchLabelBase: Int32 = 1000

struct StateMachineTypeContext {
    let continuationType: TypeID
    let anyType: TypeID
    let intType: TypeID?
    let longType: TypeID?
    let unitType: TypeID?
}

extension CoroutineLoweringPass {
    func lowerSuspendBodyToStateMachineSkeleton(
        originalBody: [KIRInstruction],
        originalLocations: [SourceRange?],
        continuationParameterSymbol: SymbolID,
        loweredSymbol: SymbolID,
        module: KIRModule,
        interner: StringInterner,
        externalLinkName: (SymbolID) -> String?,
        suspendFunctionSymbols: Set<SymbolID>,
        suspendFunctionNames: Set<InternedString>,
        runtimeSuspendCallNames: Set<InternedString>,
        symbolIdentityRequiredCallees: Set<InternedString> = [],
        runtimeDelayCallee: InternedString,
        runtimeYieldCallee: InternedString,
        sourceYieldCallee: InternedString,
        suspendPlan: SuspendLoweringPlan,
        spillSlotByExpr: [KIRExprID: Int64],
        smTypes: StateMachineTypeContext,
        suspendReturnType: TypeID,
        sema: SemaModule?,
        nominalDispatchCache: KIRNominalDispatchCache?
    ) -> KIRLoweringEmitContext {
        let continuationType = smTypes.continuationType
        let anyType = smTypes.anyType
        let intType = smTypes.intType
        let longType = smTypes.longType
        let unitType = smTypes.unitType
        let enterCallee = interner.intern("kk_coroutine_state_enter")
        let setLabelCallee = interner.intern("kk_coroutine_state_set_label")
        let exitCallee = interner.intern("kk_coroutine_state_exit")
        let setSpillCallee = interner.intern("kk_coroutine_state_set_spill")
        let getSpillCallee = interner.intern("kk_coroutine_state_get_spill")
        let setCompletionCallee = interner.intern("kk_coroutine_state_set_completion")
        let getCompletionCallee = interner.intern("kk_coroutine_state_get_completion")
        let getThrownExceptionCallee = interner.intern("kk_coroutine_state_get_thrown_exception")
        let suspendedProvider = interner.intern("kk_coroutine_suspended")
        let checkCancellationCallee = interner.intern("kk_coroutine_check_cancellation")
        let sourceDelayCallee = interner.intern("delay")
        let suspendCoroutineRuntimeCallee = interner.intern("kk_suspend_coroutine")
        let semaphoreAcquireCallee = interner.intern("kk_semaphore_acquire")
        let suspendCoroutineUninterceptedOrReturnCallee = interner.intern("suspendCoroutineUninterceptedOrReturn")
        let mutexLockCallees: Set<InternedString> = [
            interner.intern("kk_mutex_lock"),
            interner.intern("__kk_mutex_lock_owner"),
        ]
        let placeholderContinuationCallees = mutexLockCallees.union([
            interner.intern("kk_channel_send"),
            interner.intern("__kk_channel_receive_catching"),
        ])
        let continuationConsumingRuntimeCallees: Set<InternedString> = [
            interner.intern("kk_suspend_function_invoke_0"),
            interner.intern("kk_suspend_function_invoke"),
            interner.intern("kk_suspend_function_invoke_2"),
            interner.intern("kk_suspend_function_invoke_3"),
            interner.intern("kk_suspend_function_invoke_4"),
            interner.intern("kk_suspend_function_invoke_5"),
            interner.intern("kk_suspend_function_invoke_6"),
            interner.intern("kk_kxmini_delay"),
            interner.intern("kk_kxmini_async_await"),
            interner.intern("kk_job_join"),
            interner.intern("kk_job_await_completion"),
            interner.intern("kk_semaphore_acquire"),
            interner.intern("kk_await_cancellation"),
            interner.intern("__kk_deep_recursive_scope_callRecursive"),
            interner.intern("__kk_deep_recursive_function_callRecursive"),
        ]
        let stateBlocks = suspendPlan.stateBlocks
        let transitionsByResumeLabel = suspendPlan.transitionsByResumeLabel
        let spillPlan = suspendPlan.spillPlan

        var lowered = KIRLoweringEmitContext()
        lowered.instructions.reserveCapacity(originalBody.count * 6 + 24)

        func slotForSpillExpr(_ exprID: KIRExprID) -> Int64? {
            let slotDecision = LeanCoroutineResumePlanner.authoritativeDecision(.init(
                isFirstBlock: false,
                hasTransition: false,
                hasThrownResultSlot: false,
                isMutexAcquisition: false,
                hasOverrideSlot: spillSlotByExpr[exprID] != nil,
                hasPlanSlot: spillPlan.slotByExpr[exprID] != nil
            ))
            switch slotDecision.slotSource {
            case .override:
                return spillSlotByExpr[exprID]
            case .plan:
                return spillPlan.slotByExpr[exprID]
            case .none:
                return nil
            }
        }

        let continuationExpr = module.arena.appendTemporary(type: continuationType
        )
        lowered.append(.constValue(result: continuationExpr, value: .symbolRef(continuationParameterSymbol)))

        let functionIDExpr = module.arena.appendTemporary(type: intType
        )
        lowered.append(.constValue(result: functionIDExpr, value: .intLiteral(Int64(loweredSymbol.rawValue))))

        let resumeLabelExpr = module.arena.appendTemporary(type: intType
        )
        lowered.append(
            .call(callee: enterCallee, arguments: [continuationExpr, functionIDExpr], result: resumeLabelExpr, canThrow: false)
        )

        // Only the entry block and actual suspension continuations can be
        // entered from the dispatcher. Ordinary CFG blocks depend on values
        // defined by their predecessors and have no spill reload prologue.
        for block in stateBlocks {
            let dispatchDecision = LeanCoroutineResumePlanner.authoritativeDecision(.init(
                isFirstBlock: block.resumeLabel == stateBlocks.first?.resumeLabel,
                hasTransition: transitionsByResumeLabel[block.resumeLabel] != nil,
                hasThrownResultSlot: false,
                isMutexAcquisition: false,
                hasOverrideSlot: false,
                hasPlanSlot: false
            ))
            guard dispatchDecision.needsDispatcherEntry else { continue }
            let expectedResumeExpr = module.arena.appendTemporary(type: intType
            )
            lowered.append(.constValue(result: expectedResumeExpr, value: .intLiteral(block.resumeLabel)))
            lowered.append(
                .jumpIfEqual(
                    lhs: resumeLabelExpr,
                    rhs: expectedResumeExpr,
                    target: stateDispatchLabel(for: block.resumeLabel)
                )
            )
        }
        lowered.append(.jump(stateDispatchLabel(for: stateBlocks.first?.resumeLabel ?? 0)))

        for (index, block) in stateBlocks.enumerated() {
            lowered.append(.label(stateDispatchLabel(for: block.resumeLabel)))
            if let transition = transitionsByResumeLabel[block.resumeLabel] {
                let reloadExprs = spillPlan.exprsByTransitionSource[transition.sourceInstructionIndex] ?? []
                for exprID in reloadExprs {
                    guard let slot = slotForSpillExpr(exprID) else {
                        continue
                    }
                    let slotExpr = appendIntLiteralExpr(
                        slot,
                        intType: intType,
                        module: module,
                        lowered: &lowered
                    )
                    lowered.append(
                        .call(callee: getSpillCallee, arguments: [continuationExpr, slotExpr], result: exprID, canThrow: false)
                    )
                }
                if let callResultExpr = transition.callResultExpr {
                    let completionTokenExpr = module.arena.appendTemporary(type: anyType
                    )
                    lowered.append(
                        .call(callee: getCompletionCallee, arguments: [continuationExpr], result: completionTokenExpr, canThrow: false)
                    )
                    lowered.append(.copy(from: completionTokenExpr, to: callResultExpr))
                }

                // The runtime returns a Throwable handle, including the null
                // sentinel. An Int type here would box the handle when copied
                // into an adapter's nullable exception slot during ABI lowering.
                let thrownExceptionExpr = module.arena.appendTemporary(type: anyType
                )
                lowered.append(
                    .call(callee: getThrownExceptionCallee, arguments: [continuationExpr], result: thrownExceptionExpr, canThrow: false)
                )
                let throwLabel = Int32(4000 + block.resumeLabel * 2)
                let continueLabel = Int32(4000 + block.resumeLabel * 2 + 1)
                lowered.append(
                    .jumpIfNotNull(
                        value: thrownExceptionExpr,
                        target: throwLabel
                    )
                )

                // CORO-002: Check cancellation after resuming from suspension point.
                // If cancelled, kk_coroutine_check_cancellation writes a
                // CancellationException into the original call's thrown slot so
                // surrounding try/catch blocks can observe it.
                // Mutex owns prompt cancellation until acquisition is delivered.
                // A later generic check would throw after ownership was accepted.
                let isMutexAcquisition = transition.suspendingInstructionCallInfo.map {
                    mutexLockCallees.contains($0.callee)
                } ?? false
                let resumeDecision = LeanCoroutineResumePlanner.authoritativeDecision(.init(
                    isFirstBlock: false,
                    hasTransition: true,
                    hasThrownResultSlot: transition.suspendingInstructionCallInfo?.thrownResult != nil,
                    isMutexAcquisition: isMutexAcquisition,
                    hasOverrideSlot: false,
                    hasPlanSlot: false
                ))
                if !resumeDecision.skipCancellationCheck {
                    let cancelCheckResult = module.arena.appendTemporary(type: intType)
                    lowered.append(
                        .call(
                            callee: checkCancellationCallee,
                            arguments: [continuationExpr],
                            result: cancelCheckResult,
                            canThrow: true,
                            thrownResult: transition.suspendingInstructionCallInfo?.thrownResult
                        )
                    )
                }
                lowered.append(.jump(continueLabel))
                lowered.append(.label(throwLabel))
                if resumeDecision.exceptionRoute == .copyIntoThrownSlot,
                   let thrownResultSlot = transition.suspendingInstructionCallInfo?.thrownResult {
                    // STDLIB-CORO-BUG-03: this suspend call sits inside a
                    // try/catch (or similar) region, which tracks in-flight
                    // exceptions via a value in thrownResultSlot rather than a
                    // native throw -- see the jumpIfNotNull checks generated
                    // for the surrounding try elsewhere in this function.
                    // Route the resumed exception through that same slot
                    // instead of hard-rethrowing past it, otherwise the
                    // surrounding catch never observes it. The function has
                    // not finished (the exception may be caught locally), so
                    // its continuation must stay alive -- kk_coroutine_state_exit
                    // only runs once, at the function's real exit point.
                    lowered.append(.copy(from: thrownExceptionExpr, to: thrownResultSlot))
                } else {
                    lowered.append(
                        .call(callee: exitCallee, arguments: [continuationExpr, thrownExceptionExpr], result: nil, canThrow: false)
                    )
                    lowered.append(.rethrow(value: thrownExceptionExpr))
                }
                lowered.append(.label(continueLabel))
            }
            let nextResumeLabel = stateBlocks.indices.contains(index + 1)
                ? stateBlocks[index + 1].resumeLabel
                : nil

            for stateInstruction in block.instructions {
                lowered.currentSourceRange = stateInstruction.sourceIndex < originalLocations.count
                    ? originalLocations[stateInstruction.sourceIndex]
                    : nil
                let instruction = stateInstruction.instruction
                let suspendCallInfo = extractCallInfo(instruction)
                if let suspendCallInfo,
                   isSuspendCall(
                       symbol: suspendCallInfo.symbol,
                       callee: suspendCallInfo.callee,
                       suspendFunctionSymbols: suspendFunctionSymbols,
                       suspendFunctionNames: suspendFunctionNames,
                       runtimeSuspendCallNames: runtimeSuspendCallNames,
                       symbolIdentityRequiredCallees: symbolIdentityRequiredCallees
                   ),
                   let nextResumeLabel
                {
                    let spilledExprs = spillPlan.exprsByTransitionSource[stateInstruction.sourceIndex] ?? []
                    for exprID in spilledExprs {
                        guard let slot = slotForSpillExpr(exprID) else {
                            continue
                        }
                        let slotExpr = appendIntLiteralExpr(
                            slot,
                            intType: intType,
                            module: module,
                            lowered: &lowered
                        )
                        lowered.append(
                            .call(callee: setSpillCallee, arguments: [continuationExpr, slotExpr, exprID], result: nil, canThrow: false)
                        )
                    }

                    let resumeLabelExpr = module.arena.appendTemporary(type: intType
                    )
                    lowered.append(.constValue(result: resumeLabelExpr, value: .intLiteral(nextResumeLabel)))

                    lowered.append(
                        .call(callee: setLabelCallee, arguments: [continuationExpr, resumeLabelExpr], result: nil, canThrow: false)
                    )

                    let userResultExpr = suspendCallInfo.result
                    let suspendTokenResult = module.arena.appendTemporary(type: anyType
                    )
                    let loweredSuspendCallee: InternedString
                    var loweredSuspendArguments: [KIRExprID]
                    var loweredSuspendSymbol: SymbolID? = suspendCallInfo.symbol
                    // A symbol-backed user suspend function can have the same
                    // source spelling without using the intrinsic block ABI.
                    let isIntrinsicMarker = suspendCallInfo.callee == interner.intern("<suspendCoroutineUninterceptedOrReturn>")
                        || (suspendCallInfo.callee == suspendCoroutineUninterceptedOrReturnCallee
                            && (suspendCallInfo.symbol == nil
                                || suspendCallInfo.symbol.flatMap { sema?.symbols.symbol($0)?.fqName } == [
                                    interner.intern("kotlin"), interner.intern("coroutines"),
                                    interner.intern("intrinsics"), suspendCoroutineUninterceptedOrReturnCallee,
                                ]))
                    if isIntrinsicMarker {
                        guard let blockExpr = suspendCallInfo.arguments.first else {
                            lowered.append(instruction)
                            continue
                        }
                        loweredSuspendCallee = interner.intern("kk_suspend_coroutine_orreturn")
                        loweredSuspendArguments = [blockExpr, continuationExpr]
                    // Only the canonical top-level yield or symbol-less
                    // compatibility marker uses the intrinsic runtime ABI.
                    } else if suspendCallInfo.callee == sourceYieldCallee,
                              !suspendCallInfo.isVirtual,
                              suspendCallInfo.arguments.isEmpty,
                              suspendCallInfo.symbol == nil
                                || suspendCallInfo.symbol.flatMap({ sema?.symbols.symbol($0)?.fqName }) == [
                                    interner.intern("kotlinx"), interner.intern("coroutines"), sourceYieldCallee,
                                ]
                    {
                        loweredSuspendCallee = runtimeYieldCallee
                        loweredSuspendArguments = suspendCallInfo.arguments
                        loweredSuspendArguments.append(continuationExpr)
                    } else {
                        // KSP-1566: `delay(duration)` resolves to the bundled
                        // Duration overload; only calls whose first argument is
                        // a millis integer lower to the kk_kxmini_delay bridge.
                        // Duration calls keep their source callee so the bundled
                        // body delegates via `Duration.inWholeMilliseconds`.
                        // A user suspend function may share the source name
                        // `delay` without using the runtime bridge ABI. Check
                        // the resolved external link name before treating it
                        // as a kotlinx.coroutines delay call.
                        let isRuntimeDelaySourceCall = suspendCallInfo.symbol.flatMap { symbol in
                            externalLinkName(symbol)
                        } == interner.resolve(runtimeDelayCallee)
                        let isMillisDelayCall: Bool = {
                            guard suspendCallInfo.callee == sourceDelayCallee,
                                  isRuntimeDelaySourceCall
                            else {
                                return false
                            }
                            guard let firstArg = suspendCallInfo.arguments.first else {
                                return false
                            }
                            guard let argType = module.arena.exprType(firstArg) else { return true }
                            return argType == longType || argType == intType
                        }()
                        loweredSuspendCallee = isMillisDelayCall ? runtimeDelayCallee : suspendCallInfo.callee
                        loweredSuspendArguments = suspendCallInfo.arguments
                        if suspendCallInfo.callee == runtimeDelayCallee,
                           let firstArg = loweredSuspendArguments.first,
                           let argType = module.arena.exprType(firstArg),
                           argType != longType, argType != intType, let longType
                        {
                            let millisExpr = module.arena.appendTemporary(type: longType
                            )
                            lowered.append(.call(
                                callee: interner.intern("kk_duration_inWholeMilliseconds"),
                                arguments: [firstArg],
                                result: millisExpr,
                                canThrow: false,
                                isSuperCall: false
                            ))
                            loweredSuspendArguments[0] = millisExpr
                            // The emitted call targets the raw-milliseconds
                            // kk_kxmini_delay bridge, not the Kotlin
                            // `delay(duration)` declaration — keep the source
                            // symbol off it so ABI boxing does not see the
                            // stale Duration parameter and box the primitive
                            // back into an object the bridge would
                            // reinterpret as a millisecond count.
                            loweredSuspendSymbol = nil
                        }
                        if placeholderContinuationCallees.contains(suspendCallInfo.callee) {
                            let calleeName = interner.resolve(suspendCallInfo.callee)
                            let expectedArgCount = RuntimeABISpec.byName[calleeName].map { spec in
                                spec.parameters.filter { $0.name != "outThrown" }.count
                            }
                            if let expectedArgCount, loweredSuspendArguments.count < expectedArgCount {
                                loweredSuspendArguments.append(continuationExpr)
                            } else if !loweredSuspendArguments.isEmpty {
                                loweredSuspendArguments[loweredSuspendArguments.count - 1] = continuationExpr
                            } else {
                                loweredSuspendArguments.append(continuationExpr)
                            }
                        } else if isMillisDelayCall || continuationConsumingRuntimeCallees.contains(suspendCallInfo.callee) {
                            if suspendCallInfo.callee == semaphoreAcquireCallee,
                               loweredSuspendArguments.count >= 2
                            {
                                loweredSuspendArguments.removeLast()
                            }
                            loweredSuspendArguments.append(continuationExpr)
                        }
                    }
                    if suspendCallInfo.callee == suspendCoroutineRuntimeCallee {
                        loweredSuspendArguments.append(continuationExpr)
                    }
                    // Vtables and itables point to the original blocking wrappers,
                    // not the lowered continuation-taking entries.
                    if suspendCallInfo.isVirtual,
                       case let .virtualCall(_, _, receiver, _, _, _, _, dispatch) = suspendCallInfo.originalInstruction
                    {
                        lowered.append(
                            .virtualCall(
                                symbol: loweredSuspendSymbol,
                                callee: loweredSuspendCallee,
                                receiver: receiver,
                                arguments: loweredSuspendArguments,
                                result: suspendTokenResult,
                                canThrow: suspendCallInfo.canThrow,
                                thrownResult: suspendCallInfo.thrownResult,
                                dispatch: dispatch
                            )
                        )
                    } else {
                        lowered.append(
                            .call(
                                symbol: loweredSuspendSymbol,
                                callee: loweredSuspendCallee,
                                arguments: loweredSuspendArguments,
                                result: suspendTokenResult,
                                canThrow: suspendCallInfo.canThrow,
                                thrownResult: suspendCallInfo.thrownResult,
                                isSuperCall: suspendCallInfo.isSuperCall
                            )
                        )
                    }

                    let suspendedExpr = module.arena.appendTemporary(type: anyType
                    )
                    lowered.append(
                        .call(callee: suspendedProvider, arguments: [], result: suspendedExpr, canThrow: false)
                    )
                    lowered.append(.returnIfEqual(lhs: suspendTokenResult, rhs: suspendedExpr))
                    lowered.append(
                        .call(callee: setCompletionCallee, arguments: [continuationExpr, suspendTokenResult], result: nil, canThrow: false)
                    )
                    if let userResultExpr {
                        lowered.append(.copy(from: suspendTokenResult, to: userResultExpr))
                    }
                    let synchronousContinueLabel = Int32(4000 + nextResumeLabel * 2 + 1)
                    if let thrownResult = suspendCallInfo.thrownResult {
                        lowered.append(.jumpIfNotNull(value: thrownResult, target: synchronousContinueLabel))
                    }
                    if !mutexLockCallees.contains(suspendCallInfo.callee) {
                        lowered.append(.call(
                            callee: checkCancellationCallee,
                            arguments: [continuationExpr],
                            result: nil,
                            canThrow: true,
                            thrownResult: suspendCallInfo.thrownResult
                        ))
                    }
                    lowered.append(.jump(synchronousContinueLabel))
                    continue
                }

                switch instruction {
                case let .returnValue(value):
                    // The coroutine's completion value doubles as the `Result`
                    // payload and the suspend call's `Any?` result, so it must
                    // cross this boundary in boxed form — the same
                    // representation `Result.success(v)` stores. Without
                    // boxing, Unit/primitive/enum completions surface as their
                    // raw representation (`Success(0)` instead of
                    // `Success(kotlin.Unit)`, `Success(1)` instead of
                    // `Success(GREEN)`).
                    let exitPayload = boxedCoroutineCompletionValue(
                        value,
                        suspendReturnType: suspendReturnType,
                        resultType: anyType,
                        sema: sema,
                        nominalDispatchCache: nominalDispatchCache,
                        interner: interner,
                        module: module,
                        into: &lowered
                    )
                    let exitValueExpr = module.arena.appendTemporary(type: continuationType
                    )
                    lowered.append(
                        .call(callee: exitCallee, arguments: [continuationExpr, exitPayload], result: exitValueExpr, canThrow: false)
                    )
                    lowered.append(.returnValue(exitValueExpr))

                case .returnUnit:
                    let unitExpr = module.arena.appendExpr(.unit, type: unitType)
                    let boxedUnit = emitNonThrowingCall(
                        callee: interner.intern("kk_box_unit"),
                        arg: unitExpr,
                        resultType: anyType,
                        arena: module.arena,
                        into: &lowered
                    )
                    let exitValueExpr = module.arena.appendTemporary(type: continuationType
                    )
                    lowered.append(
                        .call(callee: exitCallee, arguments: [continuationExpr, boxedUnit], result: exitValueExpr, canThrow: false)
                    )
                    lowered.append(.returnValue(exitValueExpr))

                default:
                    lowered.append(instruction)
                }
            }
        }

        return lowered
    }

    private func boxedCoroutineCompletionValue(
        _ value: KIRExprID,
        suspendReturnType: TypeID,
        resultType: TypeID,
        sema: SemaModule?,
        nominalDispatchCache: KIRNominalDispatchCache?,
        interner: StringInterner,
        module: KIRModule,
        into lowered: inout KIRLoweringEmitContext
    ) -> KIRExprID {
        guard let types = sema?.types else {
            return value
        }
        let sourceType = module.arena.exprType(value) ?? suspendReturnType
        return boxValueForAnySlot(
            value,
            sourceType: sourceType,
            types: types,
            symbols: sema?.symbols,
            interner: interner,
            arena: module.arena,
            resultType: resultType,
            requireNonNull: true,
            sema: sema,
            cache: nominalDispatchCache,
            into: &lowered
        )
    }

    func stateDispatchLabel(for resumeLabel: Int64) -> Int32 {
        coroutineDispatchLabelBase + Int32(resumeLabel)
    }

    struct IndexedInstruction {
        let sourceIndex: Int
        let instruction: KIRInstruction
    }

    struct SuspendStateBlock {
        let resumeLabel: Int64
        let instructions: [IndexedInstruction]
    }

    struct SuspendTransition {
        let sourceInstructionIndex: Int
        let callResultExpr: KIRExprID?
        let suspendingInstructionCallInfo: CallInfo?
    }

    struct SpillPlan {
        let slotByExpr: [KIRExprID: Int64]
        let exprsByTransitionSource: [Int: [KIRExprID]]
    }

    struct SuspendLoweringPlan {
        let stateBlocks: [SuspendStateBlock]
        let transitionsByResumeLabel: [Int64: SuspendTransition]
        let spillPlan: SpillPlan
    }

    struct CFGBlock {
        let instructions: [IndexedInstruction]
        let successors: [Int]
    }
}
