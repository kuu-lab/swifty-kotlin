extension CallLowerer {
    /// Tries the common special-call suffix after each caller's enumValues/enumEntries policy.
    func lowerStdlibSpecialCallSuffix(
        _ exprID: ExprID, args: [CallArgument],
        ast: ASTModule, sema: SemaModule, arena: KIRArena, interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        if let enumValue = lowerEnumValueOfCallExpr(
            exprID,
            args: args,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        ) {
            return enumValue
        }

        if let typeOfResult = lowerTypeOfCallExpr(
            exprID,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        ) {
            return typeOfResult
        }

        // The source-backed overloads exist only for Sema overload resolution —
        // CallLowerer never emits them as real symbols — so falling through to
        // lowerResolvedCallBody leaves an undefined `minOf`/`maxOf` reference at
        // link time.
        return lowerComparisonSpecialCallExpr(
            exprID,
            args: args,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )
    }

    private func isStdlibContextOfCall(
        _ exprID: ExprID,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        guard case let .symbol(symbol)? = sema.bindings.callableTarget(for: exprID),
              let resolved = sema.symbols.symbol(symbol)
        else {
            return false
        }
        return resolved.fqName == KnownCompilerNames(interner: interner).kotlinContextOfFQName
    }

    private func isStdlibAssertCall(
        _ exprID: ExprID,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        guard case let .symbol(symbol)? = sema.bindings.callableTarget(for: exprID),
              let resolved = sema.symbols.symbol(symbol)
        else {
            return false
        }
        return resolved.fqName == KnownCompilerNames(interner: interner).kotlinAssertFQName
    }

    func lowerResolvedArgumentOperands(
        _ args: [CallArgument],
        callBinding: CallBinding?, chosen: SymbolID?, freezesMutableOperands: Bool,
        ast: ASTModule, sema: SemaModule, arena: KIRArena, interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction],
        canFreezeOperand: (_ argumentIndex: Int, _ raw: KIRExprID) -> Bool = { _, _ in true }
    ) -> [KIRExprID] {
        var lastMutatingArgumentIndex: Int?
        return args.enumerated().map { argumentIndex, argument in
            let previousAllowance = driver.ctx.pendingLambdaNonLocalReturnAllowance
            driver.ctx.pendingLambdaNonLocalReturnAllowance = allowsNonLocalReturn(
                argumentExpr: argument.expr,
                argumentIndex: argumentIndex,
                ast: ast,
                sema: sema,
                callBinding: callBinding,
                chosen: chosen
            )
            defer {
                driver.ctx.pendingLambdaNonLocalReturnAllowance = previousAllowance
            }
            let rawArgID = driver.lowerExpr(
                argument.expr,
                ast: ast,
                sema: sema,
                arena: arena,
                interner: interner,
                propertyConstantInitializers: propertyConstantInitializers,
                instructions: &instructions
            )
            // Freeze each bare mutable-local argument immediately after
            // lowering it (e.g. `x` in `f(x, x++)`) so it observes its
            // value at the point it was evaluated, not any mutation a later
            // argument performs on the same variable. Anything else (a
            // literal, a lambda, a nested call, ...) is left untouched —
            // see needsEvaluationOrderFreeze's doc comment for why an
            // unconditional freeze here is unsafe for trailing-lambda
            // arguments to inline functions. Only worth it when a later
            // argument could actually mutate something (expressionMayMutateState).
            return freezesMutableOperands
                && needsEvaluationOrderFreeze(argument.expr, ast: ast, sema: sema)
                && laterArgumentMayMutateState(
                    after: argumentIndex, args: args, ast: ast,
                    lastMutatingArgumentIndex: &lastMutatingArgumentIndex
                )
                && canFreezeOperand(argumentIndex, rawArgID)
                ? freezeEvaluationOrderOperand(rawArgID, arena: arena, instructions: &instructions)
                : rawArgID
        }
    }

    // swiftlint:disable:next cyclomatic_complexity
    func lowerCallExpr(
        _ exprID: ExprID,
        calleeExpr: ExprID,
        args: [CallArgument],
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID {
        if sema.bindings.callableValueCallBinding(for: exprID)?.isImplicitSafeChainInvoke == true {
            return lowerSafeMemberCallExpr(
                exprID, receiverExpr: calleeExpr, calleeName: interner.intern("invoke"),
                args: args, ast: ast, sema: sema, arena: arena, interner: interner,
                propertyConstantInitializers: propertyConstantInitializers,
                instructions: &instructions
            )
        }
        // `contract { ... }` is a compiler-only DSL. Sema has already recorded
        // its effects, so lowering the builder lambda would create dead KIR
        // (including enum references such as InvocationKind.EXACTLY_ONCE)
        // with no runtime meaning and potentially undefined link symbols.
        if sema.bindings.stdlibSpecialCallKind(for: exprID) == .contract {
            let unit = emitConstant(.unit, type: sema.types.unitType, arena: arena, into: &instructions)
            return unit
        }

        // `-Xassertions=always-disable` erases `kotlin.assert` calls outright
        // (KUU-3817), matching kotlinc: the call vanishes at compile time, so
        // neither the condition nor the lazy message may evaluate. Return Unit
        // without touching the argument expressions.
        if driver.ctx.assertionsMode == .alwaysDisable,
           isStdlibAssertCall(exprID, sema: sema, interner: interner)
        {
            let unit = emitConstant(.unit, type: sema.types.unitType, arena: arena, into: &instructions)
            return unit
        }

        if let paInfo = sema.powerAssertCalls[exprID] {
            return lowerPowerAssertCallExpr(
                exprID,
                info: paInfo,
                args: args,
                ast: ast,
                sema: sema,
                arena: arena,
                interner: interner,
                propertyConstantInitializers: propertyConstantInitializers,
                instructions: &instructions
            )
        }

        if let callBinding = sema.bindings.callBindings[exprID],
           let calleeSymbol = sema.symbols.symbol(callBinding.chosenCallee),
           calleeSymbol.fqName == KnownCompilerNames(interner: interner).kotlinIsArrayOfFQName
        {
            // The receiver tower can hold unrelated receivers (e.g. a
            // `with("s")` lambda nested inside `with(array)`); only a
            // candidate matching the declared `Array<*>` receiver supplies
            // the array, mirroring the member-extension receiver selection
            // in CallLowerer+ResolvedCallEmission.swift.
            let declaredReceiverType = sema.symbols
                .functionSignature(for: callBinding.chosenCallee)?.receiverType
            func suppliesArrayReceiver(_ candidate: KIRExprID?) -> Bool {
                guard let candidate,
                      let candidateType = arena.exprType(candidate),
                      let declaredReceiverType
                else { return false }
                return sema.types.isSubtype(
                    sema.types.makeNonNullable(candidateType),
                    sema.types.makeNonNullable(declaredReceiverType)
                )
            }
            let receiverCandidates: [KIRExprID?] = [
                sema.bindings.implicitExtensionReceiver(for: exprID)
                    .flatMap({ driver.ctx.localValue(for: $0) }),
                sema.bindings.implicitReceiverOuterReceiver(for: exprID)
                    .flatMap({ driver.ctx.localValue(for: $0) }),
                driver.ctx.activeImplicitReceiverExprID(),
            ]
            let receiver = receiverCandidates.compactMap({ $0 }).first(where: suppliesArrayReceiver)
            if let receiver {
                let componentToken = runtimeArrayComponentTypeExpr(
                    for: callBinding.substitutedTypeArguments.first ?? sema.types.anyType,
                    useReifiedToken: false,
                    context: driver.ctx,
                    sema: sema,
                    arena: arena,
                    interner: interner,
                    instructions: &instructions
                )
                let result = arena.appendTemporary(
                    type: sema.bindings.exprType(for: exprID) ?? sema.types.booleanType
                )
                instructions.append(.call(
                    callee: interner.intern("kk_array_is_array_of"),
                    arguments: [receiver, componentToken],
                    result: result,
                    canThrow: false
                ))
                return result
            }
        }

        if ast.arena.isTypeQualifierCall(exprID),
           let qualifierSymbol = sema.bindings.identifierSymbol(for: exprID)
        {
            if sema.symbols.symbol(qualifierSymbol)?.kind == .object {
                driver.emitObjectLazyInitGuardIfNeeded(
                    objectSymbol: qualifierSymbol, arena: arena, sema: sema,
                    interner: interner,
                    instructions: &instructions
                )
            }
            let boundType = sema.bindings.exprTypes[exprID] ?? sema.types.anyType
            let id = arena.appendExpr(.symbolRef(qualifierSymbol), type: boundType)
            instructions.append(.constValue(result: id, value: .symbolRef(qualifierSymbol)))
            return id
        }

        let companionGuard = companionConstructorGuard(
            exprID: exprID,
            args: args,
            sema: sema,
            interner: interner
        )
        if let companionGuard, !companionGuard.afterArguments {
            driver.emitObjectLazyInitGuardIfNeeded(
                objectSymbol: companionGuard.companion,
                arena: arena,
                sema: sema,
                interner: interner,
                instructions: &instructions
            )
        }

        // No call binding exists for a SAM constructor call (the callee name is
        // the fun interface itself); the SAM wrapper is produced by
        // LambdaLowerer. A regular function call with a single SAM-converted
        // argument (e.g. `useOp(::myCompare)`) must still call the function, so
        // require the absence of a call binding here.
        if args.count == 1,
           sema.bindings.isSamConversion(args[0].expr),
           sema.bindings.callBinding(for: exprID) == nil
        {
            return driver.lowerExpr(
                args[0].expr,
                ast: ast,
                sema: sema,
                arena: arena,
                interner: interner,
                propertyConstantInitializers: propertyConstantInitializers,
                instructions: &instructions
            )
        }

        if sema.bindings.isInvokeOperatorCall(exprID) {
            let invokeName = interner.intern("invoke")
            return lowerMemberCallExpr(
                exprID,
                receiverExpr: calleeExpr,
                calleeName: invokeName,
                args: args,
                ast: ast,
                sema: sema,
                arena: arena,
                interner: interner,
                propertyConstantInitializers: propertyConstantInitializers,
                instructions: &instructions
            )
        }

        if let loweredSuspendIntrinsic = lowerSuspendCoroutineUninterceptedOrReturnCallExpr(
            exprID,
            args: args,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        ) {
            return loweredSuspendIntrinsic
        }

        if let loweredSuspendLiteral = lowerSuspendLambdaLiteralCallExpr(
            exprID,
            args: args,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        ) {
            return loweredSuspendLiteral
        }

        if let loweredRepeat = lowerRepeatCallExpr(
            exprID,
            args: args,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        ) {
            return loweredRepeat
        }

        if let loweredArrayConstructor = lowerArrayConstructorCallExpr(
            exprID,
            args: args,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        ) {
            return loweredArrayConstructor
        }

        if let loweredAtomicIntArrayFactory = lowerAtomicIntArrayFactoryCallExpr(
            exprID,
            args: args,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        ) {
            return loweredAtomicIntArrayFactory
        }

        if let loweredAtomicLongArrayFactory = lowerAtomicLongArrayFactoryCallExpr(
            exprID,
            args: args,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        ) {
            return loweredAtomicLongArrayFactory
        }

        if let loweredEnumValues = lowerEnumValuesCallExpr(
            exprID,
            args: args,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        ) {
            return loweredEnumValues
        }

        if let loweredEnumEntries = lowerEnumEntriesCallExpr(
            exprID,
            args: args,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        ) {
            return loweredEnumEntries
        }

        if let specialResult = lowerStdlibSpecialCallSuffix(
            exprID, args: args, ast: ast, sema: sema, arena: arena, interner: interner,
            propertyConstantInitializers: propertyConstantInitializers, instructions: &instructions
        ) {
            return specialResult
        }

        if args.isEmpty,
           let callee = ast.arena.expr(calleeExpr),
           case let .nameRef(calleeName, _) = callee,
           calleeName == interner.intern("contextOf"),
           isStdlibContextOfCall(exprID, sema: sema, interner: interner)
        {
            let boundType = sema.bindings.exprTypes[exprID] ?? sema.types.anyType
            if let contextValue = driver.ctx.contextReceiverValue(matching: boundType, sema: sema) {
                return contextValue
            }
            let fallback = emitConstant(.unit, type: boundType, arena: arena, into: &instructions)
            return fallback
        }

        if let scopeKind = sema.bindings.scopeFunctionKind(for: exprID),
           scopeKind == .scopeContext,
           args.count >= 2,
           args.count <= 23
        {
            let boundType = sema.bindings.exprTypes[exprID] ?? sema.types.anyType
            let loweredContextArguments = args.dropLast().map { contextArgument in
                driver.lowerExpr(
                    contextArgument.expr,
                    ast: ast, sema: sema, arena: arena, interner: interner,
                    propertyConstantInitializers: propertyConstantInitializers,
                    instructions: &instructions
                )
            }
            if case let .lambdaLiteral(_, bodyExpr, _, _) = ast.arena.expr(args[args.count - 1].expr) {
                let contextReceiverValues = zip(args.dropLast(), loweredContextArguments).map { argument, loweredExpr in
                    KIRLoweringContext.ContextReceiverValue(
                        type: sema.bindings.exprTypes[argument.expr] ?? sema.types.anyType,
                        exprID: loweredExpr
                    )
                }
                return driver.ctx.withContextReceiverValues(contextReceiverValues) {
                    driver.lowerExpr(
                        bodyExpr,
                        ast: ast, sema: sema, arena: arena, interner: interner,
                        propertyConstantInitializers: propertyConstantInitializers,
                        instructions: &instructions
                    )
                }
            }
            let previousLambdaAllowance = driver.ctx.pendingLambdaNonLocalReturnAllowance
            driver.ctx.pendingLambdaNonLocalReturnAllowance = allowsNonLocalReturn(
                argumentExpr: args[args.count - 1].expr,
                argumentIndex: args.count - 1,
                ast: ast,
                sema: sema,
                callBinding: sema.bindings.callBinding(for: exprID),
                chosen: sema.bindings.callBinding(for: exprID)?.chosenCallee
            )
            let loweredLambdaID = driver.lowerExpr(
                args[args.count - 1].expr,
                ast: ast, sema: sema, arena: arena, interner: interner,
                propertyConstantInitializers: propertyConstantInitializers,
                instructions: &instructions
            )
            driver.ctx.pendingLambdaNonLocalReturnAllowance = previousLambdaAllowance

            let result = arena.appendTemporary(type: boundType
            )
            if let info = driver.ctx.callableValueInfo(for: loweredLambdaID) {
                instructions.append(.call(
                    symbol: info.symbol,
                    callee: info.callee,
                    arguments: info.captureArguments,
                    result: result,
                    canThrow: false
                ))
            } else {
                emitNonThrowingCall(
                    callee: interner.intern("invoke"),
                    arg: loweredLambdaID,
                    result: result,
                    into: &instructions
                )
            }
            return result
        }

        if let loweredMemScoped = lowerMemScopedCallExpr(
            exprID,
            args: args,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        ) {
            return loweredMemScoped
        }

        let boundType = sema.bindings.exprTypes[exprID]
        if sema.bindings.scopeFunctionKind(for: exprID) == .scopeUsePinned,
           let receiver = sema.bindings.implicitReceiverOuterReceiver(for: exprID)
               .flatMap({ driver.ctx.localValue(for: $0) }) ?? driver.ctx.activeImplicitReceiverExprID(),
           let lowered = tryScopeFunctionLowering(
               exprID, receiverExpr: calleeExpr, args: args, ast: ast, sema: sema,
               arena: arena, interner: interner, propertyConstantInitializers: propertyConstantInitializers,
               instructions: &instructions, precomputedReceiver: receiver
           )
        {
            return lowered
        }
        let callableValueCallBinding = sema.bindings.callableValueCalls[exprID]
        let callableValueExpr = callableValueCallBinding?.implicitInvokeReceiverExpr ?? calleeExpr
        let loweredCalleeExprID = driver.lowerExpr(
            callableValueExpr,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )
        let callBinding = sema.bindings.callBindings[exprID]
        let chosen = callBinding?.chosenCallee
        let loweredCallable = driver.ctx.callableValueInfo(for: loweredCalleeExprID)
            ?? chosen.flatMap { symbol in
                driver.ctx.localValue(for: symbol).flatMap { driver.ctx.callableValueInfo(for: $0) }
            }
        let sourceCalleeName: InternedString = if let callee = ast.arena.expr(calleeExpr), case let .nameRef(name, _) = callee {
            name
        } else if let loweredCallable {
            loweredCallable.callee
        } else {
            interner.intern("<unknown>")
        }
        let loweredArgIDs = lowerResolvedArgumentOperands(
            args, callBinding: callBinding, chosen: chosen, freezesMutableOperands: true,
            ast: ast, sema: sema, arena: arena, interner: interner,
            propertyConstantInitializers: propertyConstantInitializers, instructions: &instructions
        )
        if let companionGuard, companionGuard.afterArguments {
            driver.emitObjectLazyInitGuardIfNeeded(
                objectSymbol: companionGuard.companion,
                arena: arena,
                sema: sema,
                interner: interner,
                instructions: &instructions
            )
        }
        let knownNames = KnownCompilerNames(interner: interner)
        if let loweredCollectionFactory = tryLowerCollectionFactoryCall(
            args: args,
            loweredArgIDs: loweredArgIDs,
            chosenCallee: chosen,
            boundType: boundType,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        ) {
            // Runtime factories like `linkedSetOf()` return concrete-class
            // boxes that never pass `kk_object_new`, so the constructor-site
            // vtable registrations never ran for them. Register the nominal
            // vtable implementations on the box so an open member dispatch
            // (e.g. `LinkedHashSet.size`) resolves instead of trapping at
            // `kk_vtable_lookup`. No-ops for interface-typed results.
            if let factoryResultClass = collectionFactoryResultClassSymbol(
                result: loweredCollectionFactory,
                boundType: boundType,
                arena: arena,
                sema: sema
            ) {
                appendFactoryObjectVtableMethodRegistrations(
                    objectValue: loweredCollectionFactory,
                    nominalSymbol: factoryResultClass,
                    driver: driver,
                    sema: sema,
                    cache: driver.ctx.nominalDispatchCache,
                    arena: arena,
                    interner: interner,
                    instructions: &instructions
                )
            }
            return loweredCollectionFactory
        }
        return lowerResolvedCallBody(
            exprID,
            args: args,
            loweredArgIDs: loweredArgIDs,
            chosen: chosen,
            callBinding: callBinding,
            callableValueCallBinding: callableValueCallBinding,
            loweredCallable: loweredCallable,
            loweredCalleeExprID: loweredCalleeExprID,
            sourceCalleeName: sourceCalleeName,
            boundType: boundType,
            knownNames: knownNames,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )
    }

    private func collectionFactoryResultClassSymbol(
        result: KIRExprID,
        boundType: TypeID?,
        arena: KIRArena,
        sema: SemaModule
    ) -> SymbolID? {
        let resultType = boundType ?? arena.exprType(result)
        guard let resultType,
              let resolved = resolveClassTypeSymbol(resultType, sema: sema),
              resolved.symbol.kind == .class
        else { return nil }
        return resolved.symbol.id
    }
}
