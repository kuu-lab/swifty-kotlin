extension CallLowerer {
    func emitIncrementDecrementOperatorCall(
        callBinding: CallBinding,
        operatorName: String,
        receiverArgument: KIRExprID,
        callExprID: ExprID?,
        result: KIRExprID,
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) {
        let callee = callBinding.chosenCallee
        let normalized = driver.callSupportLowerer.normalizedCallArguments(
            providedArguments: [],
            callBinding: callBinding,
            chosenCallee: callee,
            spreadFlags: [],
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )
        var captureArguments: [KIRExprID] = []
        if sema.symbols.symbol(callee)?.flags.contains(.localFunction) == true {
            if let callableInfo = driver.ctx.localValue(for: callee)
                .flatMap({ driver.ctx.callableValueInfo(for: $0) }),
               !callableInfo.captureArguments.isEmpty
            {
                captureArguments.append(contentsOf: callableInfo.captureArguments)
            } else {
                for capturedSymbol in sema.bindings.localFunctionCaptureSymbols(for: callee) {
                    guard let captureValue = driver.lambdaLowerer.captureValueExpr(
                        for: capturedSymbol,
                        sema: sema,
                        arena: arena,
                        interner: interner,
                        instructions: &instructions
                    ) else {
                        assertionFailure("BuildKIRPhase: missing local operator capture '\(capturedSymbol)'")
                        continue
                    }
                    captureArguments.append(captureValue)
                }
            }
        }
        let dispatchReceiver = memberExtensionDispatchReceiver(
            for: callee,
            callExprID: callExprID,
            dispatchReceiverSymbol: callBinding.dispatchReceiverSymbol,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        )
        let contextArguments: [KIRExprID] = if let signature = sema.symbols.functionSignature(for: callee),
                                              !signature.contextParameterTypes.isEmpty
        {
            contextArgumentValues(
                for: signature,
                callExprID: callExprID,
                callBinding: callBinding,
                sema: sema,
                arena: arena
            )
        } else {
            []
        }
        var reifiedArguments: [KIRExprID] = []
        appendReifiedTypeTokens(
            chosenCallee: callee,
            callBinding: callBinding,
            sema: sema,
            interner: interner,
            arena: arena,
            instructions: &instructions,
            arguments: &reifiedArguments
        )
        let stubOwner = driver.callSupportLowerer.defaultStubOwnerSymbol(
            for: callee, sema: sema, callBinding: callBinding
        )
        let stubSymbol = driver.callSupportLowerer.defaultStubSymbol(for: stubOwner)
        let externalLinkName = sema.symbols.externalLinkName(for: callee)
        let plan = LeanIncrementDecrementCallPlanner.plan(
            hasDispatchReceiver: dispatchReceiver != nil,
            hasOmittedDefaults: normalized.hasOmittedDefaultArguments,
            hasExternalCallee: externalLinkName?.isEmpty == false,
            hasExternalStub: sema.symbols.externalLinkName(for: stubSymbol) != nil
        )
        var finalArguments: [KIRExprID] = []
        for group in plan.arguments {
            switch group {
            case .captures:
                finalArguments.append(contentsOf: captureArguments)
            case .dispatchReceiver:
                finalArguments.append(requireLeanResult(dispatchReceiver))
            case .target:
                finalArguments.append(receiverArgument)
            case .context:
                finalArguments.append(contentsOf: contextArguments)
            case .normalized:
                finalArguments.append(contentsOf: normalized.arguments)
            case .reified:
                finalArguments.append(contentsOf: reifiedArguments)
            case .defaultMasks:
                appendDefaultMaskArguments(
                    normalized.defaultMaskWords,
                    sema: sema,
                    arena: arena,
                    instructions: &instructions,
                    arguments: &finalArguments
                )
            }
        }
        if plan.usesDefaultStub {
            let stubName = interner.intern(
                (sema.symbols.symbol(callee).map { interner.resolve($0.name) } ?? operatorName) + "$default"
            )
            instructions.append(.call(
                symbol: stubSymbol,
                callee: stubName,
                arguments: finalArguments,
                result: result,
                canThrow: false
            ))
            return
        }
        let loweredCalleeName: InternedString = if let externalLinkName, !externalLinkName.isEmpty {
            interner.intern(externalLinkName)
        } else {
            sema.symbols.symbol(callee)?.name ?? interner.intern(operatorName)
        }
        for dispatch in plan.ordinaryDispatches {
            switch dispatch {
            case .runtimeCollection:
                if emitRuntimeBackedCollectionMemberCallIfNeeded(
                    memberName: sema.symbols.symbol(callee)?.name ?? loweredCalleeName,
                    receiverType: arena.exprType(receiverArgument) ?? sema.types.anyType,
                    chosenCallee: callee,
                    arguments: finalArguments,
                    result: result,
                    sema: sema,
                    arena: arena,
                    interner: interner,
                    instructions: &instructions
                ) {
                    return
                }
            case .virtual:
                let virtualReceiver = plan.virtualUsesDispatchReceiver
                    ? requireLeanResult(dispatchReceiver) : receiverArgument
                if let virtualInstruction = tryEmitVirtualDispatch(
                    chosenCallee: callee,
                    calleeName: loweredCalleeName,
                    receiverExpr: nil,
                    loweredReceiverID: virtualReceiver,
                    isSuperCall: false,
                    finalArguments: finalArguments,
                    result: result,
                    sema: sema,
                    arena: arena,
                    interner: interner
                ) {
                    instructions.append(virtualInstruction)
                    return
                }
            case .direct:
                instructions.append(.call(
                    symbol: callee,
                    callee: loweredCalleeName,
                    arguments: finalArguments,
                    result: result,
                    canThrow: false
                ))
                return
            }
        }
        preconditionFailure("Incomplete Lean increment/decrement dispatch plan")
    }
}
