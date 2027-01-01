struct KIRCallableValueInfo {
    let symbol: SymbolID
    let callee: InternedString
    let captureArguments: [KIRExprID]
    let hasClosureParam: Bool
    let unboxedSymbol: SymbolID?
    /// Exact directly initialized immutable lambda local (not a copied alias
    /// or a deferred assignment). Only typed invocation may consume this proof.
    var directlyInitializedImmutableLocal: SymbolID? = nil
    /// The expression is already a heap function-value object — a
    /// `kk_function_create_N` box or a callable-ref tag target that shares
    /// its handle — rather than a bare `(fnPtr, closureRaw)` pair awaiting
    /// boxing. Erased boundaries must store such a value verbatim:
    /// re-wrapping mints a fresh object and `listOf(f)[0] === f`,
    /// `contains`, `indexOf`, `remove` and map-key lookups silently fail
    /// (KUU-4037).
    let isFunctionValueBox: Bool

    init(
        symbol: SymbolID,
        callee: InternedString,
        captureArguments: [KIRExprID],
        hasClosureParam: Bool,
        unboxedSymbol: SymbolID? = nil,
        isFunctionValueBox: Bool = false
    ) {
        self.symbol = symbol
        self.callee = callee
        self.captureArguments = captureArguments
        self.hasClosureParam = hasClosureParam
        self.unboxedSymbol = unboxedSymbol
        self.isFunctionValueBox = isFunctionValueBox
    }
}

final class LambdaLowerer {
    unowned let driver: KIRLoweringDriver

    init(driver: KIRLoweringDriver) {
        self.driver = driver
    }

    private func prepareLambdaScope(_ scopeSnapshot: KIRLoweringContext.ScopeSnapshot, allowsNonLocalReturn: Bool) {
        driver.ctx.resetScopeForFunction()
        driver.ctx.currentLambdaAllowsNonLocalReturn = allowsNonLocalReturn
        driver.ctx.currentLambdaAllowsNonLocalBreakContinue = allowsNonLocalReturn
        driver.ctx.nonLocalReturnTarget = scopeSnapshot.nonLocalReturnTarget ?? scopeSnapshot.currentFunctionSymbol
        if allowsNonLocalReturn {
            driver.ctx.enclosingLoopControlStack = scopeSnapshot.enclosingLoopControlStack + scopeSnapshot.loopControlStack
            driver.ctx.nextLoopLabel = max(scopeSnapshot.nextLoopLabel, 10000)
        }
    }

    func normalizeHOFPrimitiveParameter(
        _ exprID: KIRExprID,
        type: TypeID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction],
        isRawCallbackParameter: Bool = false
    ) -> KIRExprID {
        let rawKind = sema.types.kind(of: type)
        let kind = resolveValueClassKind(
            rawKind,
            types: sema.types,
            symbols: sema.symbols
        )
        // String parameters of raw-callback lambdas are bridged from raw handle
        // to flat aggregate by the backend at function entry. Unboxing them here
        // again would pass an already-flat aggregate to kk_string_to_flat and
        // crash, so skip the KIR-level unboxing only for those parameters.
        if isRawCallbackParameter, BoxingCalleeTable.isNonNullableStringStruct(rawKind) {
            return exprID
        }
        if isRawCallbackParameter,
           let valueClassSymbol = nullableUnderlyingValueClassSymbol(
               of: rawKind,
               types: sema.types,
               symbols: sema.symbols
           )
        {
            let normalizedExpr = arena.appendTemporary(type: type)
            emitValueClassUnboxCall(
                value: exprID,
                classSymbol: valueClassSymbol,
                result: normalizedExpr,
                types: sema.types,
                symbols: sema.symbols,
                interner: interner,
                arena: arena,
                into: &instructions
            )
            return normalizedExpr
        }
        let unboxCallee: InternedString? = {
            if case let .classType(classType) = rawKind,
               classType.nullability == .nonNull,
               let symbol = sema.symbols.symbol(classType.classSymbol),
               symbol.kind == .enumClass
            {
                return ABILoweringPass.primitiveUnboxingCallee(for: .int, interner: interner)
            }
            return BoxingCalleeTable(interner: interner).unboxCallee(
                for: kind,
                requireNonNull: true
            )
        }()
        guard let unboxCallee else {
            return exprID
        }
        let normalizedExpr = emitNonThrowingCall(
            callee: unboxCallee,
            arg: exprID,
            resultType: type,
            arena: arena,
            into: &instructions
        )
        return normalizedExpr
    }


    private func lambdaBodyRequiresSuspend(
        _ body: [KIRInstruction],
        arena: KIRArena,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        let suspendIndicatorNames: Set<String> = [
            "kk_kxmini_async_await",
            "kk_job_join",
            "kk_job_await_completion",
            "kk_kxmini_delay",
            "kk_coroutine_yield",
            "__kk_sequence_builder_yield",
            "__kk_iterator_builder_yield",
            "kk_suspend_function_invoke_0",
            "kk_suspend_function_invoke",
            "kk_suspend_function_invoke_2",
            "kk_suspend_function_invoke_3",
            "kk_suspend_function_invoke_4",
            "kk_suspend_function_invoke_5",
            "kk_suspend_function_invoke_6",
            "kk_suspend_coroutine",
            "kk_with_timeout",
            "kk_with_timeout_or_null_throwing",
            "kk_flow_collect",
            "__kk_flow_collectLatest",
            "kk_flow_emit",
            // `suspendCoroutineUninterceptedOrReturn` reaches this scan as a
            // symbol-less call: CallLowerer emits the angle-bracket marker for
            // the stdlib special-call kind, and serialized inline bodies (e.g.
            // `suspendCoroutine`, expanded later by InlineLoweringPass) keep
            // the plain source-name spelling.
            "suspendCoroutineUninterceptedOrReturn",
            "<suspendCoroutineUninterceptedOrReturn>",
        ]
        for instruction in body {
            let calleeInfo: (symbol: SymbolID?, callee: InternedString)
            switch instruction {
            case let .call(symbol, callee, _, _, _, _, _, _),
                 let .virtualCall(symbol, callee, _, _, _, _, _, _):
                calleeInfo = (symbol, callee)
            default:
                continue
            }
            let calleeName = interner.resolve(calleeInfo.callee)
            // The unqualified source spelling is also legal for an ordinary
            // user declaration. Only the symbol-less form is a marker;
            // symbol-backed calls rely on their actual suspend identity below.
            if suspendIndicatorNames.contains(calleeName),
               calleeName != "suspendCoroutineUninterceptedOrReturn" || calleeInfo.symbol == nil {
                return true
            }
            if let symbol = calleeInfo.symbol {
                if arena.function(for: symbol)?.isSuspend == true {
                    return true
                }
                // Imported suspend callees (e.g. the kklib `suspendCoroutine`)
                // own no KIR declaration in the arena, so the lookup above
                // cannot see that they suspend. The bound symbol's
                // `.suspendFunction` flag is the only signal left -- without
                // it the lambda stays non-suspend, CoroutineLoweringPass skips
                // it, and its suspension points survive to the KIR verifier.
                if sema.symbols.symbol(symbol)?.flags.contains(.suspendFunction) == true {
                    return true
                }
            }
        }
        return false
    }

    func lowerLambdaLiteralExpr(
        _ exprID: ExprID,
        params: [InternedString],
        bodyExpr: ExprID,
        allowsNonLocalReturn: Bool = false,
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID {
        let boundType = sema.bindings.exprTypes[exprID]
        let effectiveFuncTypeID: TypeID? = {
            if sema.bindings.isSamConversion(exprID),
               let samFuncType = sema.bindings.samUnderlyingFunctionType(for: exprID)
            {
                return samFuncType
            }
            return boundType
        }()
        let functionType = effectiveFuncTypeID.flatMap { typeID -> FunctionType? in
            guard case let .functionType(functionType) = sema.types.kind(of: typeID) else {
                return nil
            }
            return functionType
        }

        let lambdaName = syntheticLambdaName(for: exprID, interner: interner)
        let isSamConversion = sema.bindings.isSamConversion(exprID)
        let emission = isSamConversion ? nil : driver.ctx.beginSyntheticLambdaEmission(for: exprID)
        defer {
            if let emission {
                driver.ctx.endSyntheticLambdaEmission(for: exprID, previous: emission.previous)
            }
        }
        let lambdaSymbol: SymbolID = if let emission {
            emission.symbol
        } else {
            sema.symbols.define(
                kind: .function,
                name: lambdaName,
                fqName: [lambdaName],
                declSite: nil,
                visibility: .private,
                flags: [.synthetic]
            )
        }

        // A receiver lambda always takes its own receiver parameter, even when the
        // enclosing implicit receiver has a compatible type: `"a".run { "b".apply { this } }`
        // must see "b", and `this@run` must still reach "a".
        let hasReceiverParam = functionType?.receiver != nil
            && sema.bindings.coroutineScopeLambdaReceiverTypes[exprID] == nil
        let needsClosureParam = sema.bindings.isCollectionHOFLambdaExpr(exprID) && !isSamConversion
        let valueParamCount: Int = if params.isEmpty, let functionType, !functionType.params.isEmpty {
            functionType.params.count
        } else {
            params.count
        }
        let contextParameterTypes = functionType?.contextReceivers ?? []
        let contextParameterCount = contextParameterTypes.count

        let lambdaParameterTypes: [TypeID] = {
            var types = contextParameterTypes
            if hasReceiverParam, let receiverType = functionType?.receiver {
                types.append(receiverType)
            }
            for index in 0 ..< valueParamCount {
                if let functionType, index < functionType.params.count {
                    types.append(functionType.params[index])
                } else {
                    types.append(sema.types.anyType)
                }
            }
            return types
        }()
        let substitutedReturnType = functionType?.returnType
            ?? sema.bindings.exprTypes[bodyExpr]
            ?? sema.types.anyType
        let returnsErasedGeneric = !needsClosureParam && !isSamConversion
            && driver.ctx.lambdaReturnsErasedGeneric(for: exprID, ast: ast, sema: sema)
        let erasedLambdaReturnClaim = driver.ctx.erasedLambdaReturnClaim(for: exprID, ast: ast, sema: sema)
        let lambdaReturnType = erasedLambdaReturnType(
            substitutedReturnType,
            returnsErasedGeneric: returnsErasedGeneric,
            sema: sema,
            arena: arena,
            interner: interner
        )

        let captureSymbols = computeCaptureSymbolsForLambda(
            lambdaExprID: exprID,
            lambdaParamCount: lambdaParameterTypes.count,
            lambdaBodyExprID: bodyExpr,
            ast: ast,
            sema: sema,
            arena: arena,
            receiverType: functionType?.receiver ?? sema.bindings.coroutineScopeLambdaReceiverTypes[exprID]
        )

        let isNonCapturingLambda = captureSymbols.isEmpty && !needsClosureParam
        if isNonCapturingLambda {
            return lowerNonCapturingLambda(
                exprID: exprID,
                lambdaSymbol: isSamConversion ? driver.ctx.syntheticLambdaSymbol(for: exprID) : lambdaSymbol,
                params: params,
                bodyExpr: bodyExpr,
                allowsNonLocalReturn: allowsNonLocalReturn,
                hasExplicitReceiverParam: hasReceiverParam,
                lambdaParameterTypes: lambdaParameterTypes,
                lambdaReturnType: lambdaReturnType,
                substitutedReturnType: substitutedReturnType,
                returnsErasedGeneric: returnsErasedGeneric,
                erasedLambdaReturnClaim: erasedLambdaReturnClaim,
                functionType: functionType,
                isSamConversion: isSamConversion,
                boundType: boundType,
                effectiveFuncTypeID: effectiveFuncTypeID,
                ast: ast,
                sema: sema,
                arena: arena,
                interner: interner,
                propertyConstantInitializers: propertyConstantInitializers,
                instructions: &instructions
            )
        }

        var captureBindings: [(capturedSymbol: SymbolID, param: KIRParameter, valueExpr: KIRExprID, declaredType: TypeID)] = []
        captureBindings.reserveCapacity(captureSymbols.count)
        for (index, symbol) in captureSymbols.enumerated() {
            let declaredType = driver.ctx.localDeclaredType(for: symbol) ?? typeForSymbolReference(symbol, sema: sema)
            guard let captureValueExpr = captureValueExpr(
                for: symbol,
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions
            ) else {
                continue
            }
            let captureType = arena.exprType(captureValueExpr) ?? typeForSymbolReference(symbol, sema: sema)
            let captureParamSymbol = syntheticLambdaCaptureParamSymbol(
                lambdaExprID: exprID,
                captureIndex: index
            )
            let captureParam = KIRParameter(symbol: captureParamSymbol, type: captureType)
            captureBindings.append((
                capturedSymbol: symbol,
                param: captureParam,
                valueExpr: captureValueExpr,
                declaredType: declaredType
            ))
        }

        let lambdaParameters: [KIRParameter]
        if needsClosureParam {
            let closureParamType = captureBindings.count == 1
                ? captureBindings[0].param.type
                : sema.types.intType
            let closureParam = KIRParameter(
                symbol: syntheticLambdaClosureParamSymbol(lambdaExprID: exprID),
                type: closureParamType
            )
            let valueParams = makeLambdaValueParameters(exprID: exprID, types: lambdaParameterTypes)
            lambdaParameters = [closureParam] + valueParams
        } else {
            lambdaParameters = makeLambdaValueParameters(exprID: exprID, types: lambdaParameterTypes)
        }
        let usesClosureRawCapture = needsClosureParam && captureBindings.count == 1
        let usesClosureObjectCapture = needsClosureParam && captureBindings.count >= 2
        let functionCaptureBindings = needsClosureParam ? [] : captureBindings

        let scopeSnapshot = driver.ctx.saveScope()
        let savedReceiverSymbol = scopeSnapshot.currentImplicitReceiverSymbol
        let capturesRuntimeScopeReceiver = scopeSnapshot.currentImplicitReceiverExprID.map {
            driver.ctx.runtimeCoroutineScopeReceiverExprIDs.contains($0)
        } ?? false
        defer { driver.ctx.restoreScope(scopeSnapshot) }
        prepareLambdaScope(scopeSnapshot, allowsNonLocalReturn: allowsNonLocalReturn)

        var lambdaBody: [KIRInstruction] = [.beginBlock]
        func bindCapture(
            _ capture: (capturedSymbol: SymbolID, param: KIRParameter, valueExpr: KIRExprID, declaredType: TypeID),
            value: KIRExprID,
            receiverSymbol: SymbolID,
            into lambdaBody: inout [KIRInstruction]
        ) {
            bindCapturedLambdaValue(value, capture: capture, sema: sema, arena: arena, interner: interner, instructions: &lambdaBody)
            if capture.capturedSymbol == savedReceiverSymbol {
                // A captured outer `this` is the implicit receiver only when the
                // lambda has no receiver of its own; a `SequenceScope.() -> Unit`-style
                // receiver lambda must keep its receiver param innermost so member
                // calls like `yield` dispatch on it.
                if !hasReceiverParam {
                    driver.ctx.setImplicitReceiver(symbol: receiverSymbol, exprID: value)
                }
                driver.ctx.setLocalDeclaredType(capture.declaredType, for: receiverSymbol)
                bindCapturedOuterLambdaReceiver(value, type: capture.param.type, sema: sema, overwriteExisting: false)
                if capturesRuntimeScopeReceiver {
                    driver.ctx.runtimeCoroutineScopeReceiverExprIDs.insert(value)
                }
            }
        }
        for capture in functionCaptureBindings {
            let captureExpr = emitConstant(.symbolRef(capture.param.symbol), type: capture.param.type, arena: arena, into: &lambdaBody)
            bindCapture(capture, value: captureExpr, receiverSymbol: capture.param.symbol, into: &lambdaBody)
        }
        for (paramIndex, lambdaParam) in lambdaParameters.enumerated() {
            let paramExpr = emitConstant(.symbolRef(lambdaParam.symbol), type: lambdaParam.type, arena: arena, into: &lambdaBody)
            let normalizedParamExpr: KIRExprID
            if needsClosureParam, paramIndex > 0 {
                normalizedParamExpr = normalizeHOFPrimitiveParameter(
                    paramExpr,
                    type: lambdaParam.type,
                    sema: sema,
                    arena: arena,
                    interner: interner,
                    instructions: &lambdaBody,
                    isRawCallbackParameter: true
                )
            } else {
                normalizedParamExpr = paramExpr
            }
            driver.ctx.setLocalValue(normalizedParamExpr, for: lambdaParam.symbol)
            let receiverParamIndex = (needsClosureParam ? 1 : 0) + contextParameterCount
            if hasReceiverParam, paramIndex == receiverParamIndex {
                driver.ctx.setImplicitReceiver(symbol: lambdaParam.symbol, exprID: normalizedParamExpr)
            }
        }
        if usesClosureRawCapture,
           let closureCapture = captureBindings.first,
           let closureParam = lambdaParameters.first,
           let closureExpr = driver.ctx.localValue(for: closureParam.symbol)
        {
            bindCapture(closureCapture, value: closureExpr, receiverSymbol: closureParam.symbol, into: &lambdaBody)
        }
        if usesClosureObjectCapture,
           let closureParam = lambdaParameters.first,
           let closureObjExpr = driver.ctx.localValue(for: closureParam.symbol)
        {
            let kkArrayGet = interner.intern("kk_array_get_inbounds")
            for (captureIndex, capture) in captureBindings.enumerated() {
                let fieldOffset = Int64(captureIndex + 2)
                let offsetExpr = emitConstant(.intLiteral(fieldOffset), type: sema.types.intType, arena: arena, into: &lambdaBody)
                let loadedExpr = arena.appendTemporary(type: capture.param.type)
                lambdaBody.append(.call(callee: kkArrayGet, arguments: [closureObjExpr, offsetExpr], result: loadedExpr, canThrow: false))
                bindCapture(capture, value: loadedExpr, receiverSymbol: capture.param.symbol, into: &lambdaBody)
            }
        }
        var capturedValues: [KIRExprID: KIRExprID] = [:]
        for capture in captureBindings {
            if let value = driver.ctx.localValue(for: capture.capturedSymbol)
                ?? driver.ctx.localDelegateStorage(for: capture.capturedSymbol)
            {
                capturedValues[capture.valueExpr] = value
            }
        }
        for capture in captureBindings {
            guard sema.symbols.symbol(capture.capturedSymbol)?.flags.contains(.localFunction) == true,
                  let callable = driver.ctx.callableValueInfo(for: capture.valueExpr),
                  let value = driver.ctx.localValue(for: capture.capturedSymbol)
            else { continue }
            let arguments = callable.captureArguments.map { argument in
                guard let captured = capturedValues[argument] else {
                    preconditionFailure("BuildKIRPhase: missing callable environment in lambda capture")
                }
                return captured
            }
            driver.ctx.registerCallableValue(
                value, symbol: callable.symbol, callee: callable.callee,
                captureArguments: arguments,
                hasClosureParam: callable.hasClosureParam,
                unboxedSymbol: callable.unboxedSymbol
            )
        }

        // The lambda's own receiver parameter is the innermost implicit
        // receiver inside its body, but the closure-capture loops above run
        // after it and re-claim the single active-receiver slot for a
        // captured enclosing `this`. Re-assert the receiver parameter here so
        // e.g. `iterator { yield(w) }` dispatches `yield` on the
        // SequenceScope parameter rather than the captured class instance.
        if hasReceiverParam {
            let receiverParam = lambdaParameters[(needsClosureParam ? 1 : 0) + contextParameterCount]
            if let receiverValue = driver.ctx.localValue(for: receiverParam.symbol) {
                driver.ctx.setImplicitReceiver(symbol: receiverParam.symbol, exprID: receiverValue)
            }
        }
        bindCoroutineScopeLambdaReceiver(exprID, sema: sema, arena: arena, interner: interner, instructions: &lambdaBody)
        registerLambdaReceiverValue(lambdaExprID: exprID, hasReceiverParam: hasReceiverParam)
        registerLambdaValueParameterNames(
            params, functionType: functionType, lambdaParameters: lambdaParameters,
            closureParamCount: needsClosureParam ? 1 : 0, contextParameterCount: contextParameterCount,
            hasReceiverParam: hasReceiverParam, interner: interner
        )

        lowerLambdaBody(
            bodyExpr: bodyExpr, lambdaParameters: lambdaParameters,
            contextParameterTypes: contextParameterTypes, closureParamCount: needsClosureParam ? 1 : 0,
            substitutedReturnType: substitutedReturnType, returnsErasedGeneric: returnsErasedGeneric,
            erasedLambdaReturnClaim: erasedLambdaReturnClaim,
            shared: .init(ast: ast, sema: sema, arena: arena, interner: interner,
                          propertyConstantInitializers: propertyConstantInitializers),
            lambdaBody: &lambdaBody
        )

        let receiverFirstLauncherABI = sema.bindings.isCoroutineLauncherLambdaExpr(exprID)
            && hasReceiverParam
        if receiverFirstLauncherABI {
            driver.ctx.receiverFirstLauncherLambdaSymbols.insert(lambdaSymbol)
        }
        let functionParameters = receiverFirstLauncherABI
            ? lambdaParameters + functionCaptureBindings.map(\.param)
            : functionCaptureBindings.map(\.param) + lambdaParameters

        // If such a lambda is lowered as `isSuspend: false` anyway, it never gets
        // picked up by CoroutineLoweringPass's CPS transform, so its suspend calls
        // run without a valid continuation and corrupt memory at runtime instead
        // of suspending. Detect that mismatch directly from the lowered body so
        let (effectiveIsSuspend, hasNonLocalReturn, hasNonLocalLoopJump) = lambdaBodyEffects(
            lambdaBody, exprID: exprID, functionType: functionType,
            arena: arena, sema: sema, interner: interner
        )

        let lambdaDecl = arena.appendDecl(
            .function(
                KIRFunction(
                    symbol: lambdaSymbol,
                    name: lambdaName,
                    params: functionParameters,
                    returnType: lambdaReturnType,
                    body: lambdaBody,
                    isSuspend: effectiveIsSuspend,
                    isInline: false,
                    isInlineOnly: hasNonLocalReturn || hasNonLocalLoopJump
                )
            )
        )
        driver.ctx.appendGeneratedCallableDecl(lambdaDecl)

        if isSamConversion,
           let boundType,
           case let .classType(interfaceType) = sema.types.kind(of: boundType),
           let samValue = lowerSamWrapperValue(
               exprID,
               interfaceType: interfaceType,
               lambdaSymbol: lambdaSymbol,
               lambdaName: lambdaName,
               lambdaReturnType: lambdaReturnType,
               captureBindings: captureBindings,
               samMethodReceiverType: functionType?.receiver,
               samMethodContextParameterTypes: functionType?.contextReceivers ?? [],
               samMethodParamTypes: functionType?.params ?? lambdaParameterTypes,
               sema: sema,
               arena: arena,
               interner: interner,
               instructions: &instructions
           )
        {
            return samValue
        }

        let lambdaValueType = effectiveFuncTypeID
            ?? sema.types.make(
                .functionType(
                    FunctionType(
                        params: lambdaParameterTypes,
                        returnType: lambdaReturnType,
                        isSuspend: effectiveIsSuspend,
                        nullability: .nonNull
                    )
                )
            )
        let lambdaValueExpr = emitConstant(.symbolRef(lambdaSymbol), type: lambdaValueType, arena: arena, into: &instructions)
        let captureArgs = captureBindings.map(\.valueExpr)
        driver.ctx.registerCallableValue(
            lambdaValueExpr,
            symbol: lambdaSymbol,
            callee: lambdaName,
            captureArguments: captureArgs,
            hasClosureParam: needsClosureParam
        )
        if !captureArgs.isEmpty {
            arena.registerLambdaCaptureArgs(lambdaSymbol, captureArgs: captureArgs)
        }
        // Lambdas passed to runBlocking/launch/async/produce are excluded: their
        // captures are forwarded through CoroutineLoweringPass+LauncherSupport's
        // own launcher-continuation rewrite (BUG-049), which expects to resolve
        // the raw lambda symbol directly rather than a kk_function_create_N
        // boxed closure -- see the coroutineLauncherLambdaExprIDs doc comment.
        // Inline arguments must retain their raw captures even when the return
        // is normal or belongs to a nested lambda.
        if !hasNonLocalReturn,
           !allowsNonLocalReturn,
           !captureArgs.isEmpty,
           !needsClosureParam,
           !isSamConversion,
           !sema.bindings.isCoroutineLauncherLambdaExpr(exprID),
           !sema.bindings.rawSuspendEntryLambdaExprIDs.contains(exprID),
           let functionType
        {
            let functionValueType = sema.bindings.functionValueExpectedType(for: exprID)
                .flatMap { typeID -> FunctionType? in
                    guard case let .functionType(expectedType) = sema.types.kind(of: typeID) else {
                        return nil
                    }
                    return expectedType
                } ?? functionType
            if let materialized = materializeEscapingCallableValue(
                exprID: exprID,
                lambdaSymbol: lambdaSymbol,
                lambdaName: syntheticLambdaName(for: exprID, interner: interner),
                lambdaReturnType: lambdaReturnType,
                functionType: functionValueType,
                captureArguments: captureArgs,
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions
            ) {
                emitLambdaEnclosingClassMetadata(
                    exprID: exprID,
                    value: materialized,
                    ast: ast,
                    sema: sema,
                    arena: arena,
                    interner: interner,
                    instructions: &instructions
                )
                return materialized
            }
        }
        if !hasNonLocalReturn {
            if let functionType {
                emitFunctionValueTypeTag(
                    lambdaValueExpr, functionType: functionType, sema: sema,
                    arena: arena, interner: interner, instructions: &instructions
                )
            }
            emitFunctionDescription(
                value: lambdaValueExpr,
                description: functionType.map {
                    functionTypeDescription($0, sema: sema, interner: interner)
                } ?? "kotlin.Function\(lambdaParameterTypes.count)",
                identity: functionType == nil,
                sema: sema, arena: arena, interner: interner, instructions: &instructions
            )
        }
        emitLambdaEnclosingClassMetadata(
            exprID: exprID,
            value: lambdaValueExpr,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        )
        return lambdaValueExpr
    }

    /// (`setLocalDelegateStorage`) -- reads inside the lambda body must
    /// still call getValue fresh, exactly like reads in the declaring
    /// scope (see `ExprLowerer.readLocalDelegateValue`), or a vetoable/
    /// observable delegate's writes wouldn't be observed from inside the
    /// lambda.
    private func bindCapturedLambdaValue(
        _ capturedValue: KIRExprID,
        capture: (capturedSymbol: SymbolID, param: KIRParameter, valueExpr: KIRExprID, declaredType: TypeID),
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) {
        if sema.symbols.delegateGetValueSymbol(for: capture.capturedSymbol) != nil {
            driver.ctx.setLocalDelegateStorage(capturedValue, for: capture.capturedSymbol)
        } else if let semanticSymbol = sema.symbols.symbol(capture.capturedSymbol),
                  semanticSymbol.kind == .local,
                  (semanticSymbol.flags.contains(.mutable)
                      || sema.bindings.isContractCallsInPlaceInitializedSymbol(capture.capturedSymbol))
        {
            driver.ctx.setMutableCaptureCell(capturedValue, for: capture.capturedSymbol)
        } else {
            driver.ctx.setLocalValue(capturedValue, for: capture.capturedSymbol)
        }
        driver.ctx.setLocalDeclaredType(capture.declaredType, for: capture.capturedSymbol)
        if let capturedKind = sema.symbols.symbol(capture.capturedSymbol)?.kind,
           capturedKind == .class || capturedKind == .interface
        {
            bindCapturedOuterLambdaReceiver(capturedValue, type: capture.param.type, sema: sema)
        }
        if let semanticSymbol = sema.symbols.symbol(capture.capturedSymbol),
           semanticSymbol.kind == .typeParameter,
           semanticSymbol.flags.contains(.reifiedTypeParameter)
        {
            let tokenSymbol = SyntheticSymbolScheme.reifiedTypeTokenSymbol(for: capture.capturedSymbol)
            let componentSymbol = SyntheticSymbolScheme.reifiedKTypeSymbol(for: capture.capturedSymbol)
            let classToken = arena.appendTemporary(type: sema.types.intType)
            let componentToken = arena.appendTemporary(type: sema.types.intType)
            instructions.append(.call(callee: interner.intern("__kk_pair_first"), arguments: [capturedValue], result: classToken, canThrow: false))
            instructions.append(.call(
                callee: interner.intern("__kk_pair_second"), arguments: [capturedValue],
                result: componentToken, canThrow: false
            ))
            driver.ctx.setLocalValue(classToken, for: tokenSymbol)
            driver.ctx.setLocalDeclaredType(sema.types.intType, for: tokenSymbol)
            driver.ctx.setLocalValue(componentToken, for: componentSymbol)
            driver.ctx.setLocalDeclaredType(sema.types.intType, for: componentSymbol)
        }
    }

    private func bindCapturedOuterLambdaReceiver(_ receiver: KIRExprID, type: TypeID, sema: SemaModule, overwriteExisting: Bool = true) {
        guard case let .classType(classType) = sema.types.kind(of: type) else { return }
        if !overwriteExisting, driver.ctx.capturedOuterReceiverExprID(for: classType.classSymbol) != nil {
            return
        }
        driver.ctx.setCapturedOuterReceiver(receiver, for: classType.classSymbol)
        driver.ctx.setLocalValue(receiver, for: classType.classSymbol)
        if let owner = sema.symbols.symbol(classType.classSymbol) {
            driver.ctx.setQualifiedThisReceiver(receiver, for: owner.name)
        }
    }

    private func makeLambdaValueParameters(exprID: ExprID, types: [TypeID]) -> [KIRParameter] {
        (0 ..< types.count).map { index in
            KIRParameter(
                symbol: syntheticLambdaParamSymbol(lambdaExprID: exprID, paramIndex: index),
                type: types[index]
            )
        }
    }

    private func registerLambdaValueParameterNames(
        _ params: [InternedString], functionType: FunctionType?, lambdaParameters: [KIRParameter],
        closureParamCount: Int, contextParameterCount: Int, hasReceiverParam: Bool, interner: StringInterner
    ) {
        let effectiveParamNames: [InternedString] = if params.isEmpty, let functionType, !functionType.params.isEmpty {
            [interner.intern("it")]
        } else {
            params
        }
        let valueParamStart = closureParamCount + contextParameterCount + (hasReceiverParam ? 1 : 0)
        for (i, paramName) in effectiveParamNames.enumerated() where valueParamStart + i < lambdaParameters.count {
            driver.ctx.registerLambdaParam(symbol: lambdaParameters[valueParamStart + i].symbol, forName: paramName)
        }
    }

    private func lambdaBodyEffects(
        _ lambdaBody: [KIRInstruction], exprID: ExprID, functionType: FunctionType?,
        arena: KIRArena, sema: SemaModule, interner: StringInterner
    ) -> (isSuspend: Bool, hasNonLocalReturn: Bool, hasNonLocalLoopJump: Bool) {
        let effectiveIsSuspend = (functionType?.isSuspend ?? false)
            || lambdaBodyRequiresSuspend(lambdaBody, arena: arena, sema: sema, interner: interner)
        let hasNonLocalReturn = lambdaBody.contains { instruction in
            if case .nonLocalReturn = instruction { return true }
            return false
        }
        let hasNonLocalLoopJump = KIRExternalLoopJump.containsExternalJump(in: lambdaBody)
            || sema.bindings.loopJumpLambdaPaths.values.contains { $0.contains(exprID) }
        return (effectiveIsSuspend, hasNonLocalReturn, hasNonLocalLoopJump)
    }

    private func lowerLambdaBody(
        bodyExpr: ExprID, lambdaParameters: [KIRParameter],
        contextParameterTypes: [TypeID], closureParamCount: Int,
        substitutedReturnType: TypeID, returnsErasedGeneric: Bool,
        erasedLambdaReturnClaim: (declaredSymbol: SymbolID, substituted: TypeID)?,
        shared: KIRLoweringSharedContext, lambdaBody: inout [KIRInstruction]
    ) {
        let (ast, sema, arena, interner) = (shared.ast, shared.sema, shared.arena, shared.interner)
        let propertyConstantInitializers = shared.propertyConstantInitializers
        let contextReceiverValues: [KIRLoweringContext.ContextReceiverValue] = contextParameterTypes
            .enumerated()
            .compactMap { index, type in
                let parameterIndex = closureParamCount + index
                guard lambdaParameters.indices.contains(parameterIndex),
                      let value = driver.ctx.localValue(for: lambdaParameters[parameterIndex].symbol)
                else {
                    return nil
                }
                return KIRLoweringContext.ContextReceiverValue(type: type, exprID: value)
            }
        let loweredBody = driver.ctx.withContextReceiverValues(contextReceiverValues) {
            driver.ctx.withErasedLambdaReturnClaim(
                returnsErasedGeneric ? erasedLambdaReturnClaim : nil
            ) {
                driver.lowerExpr(
                    bodyExpr,
                    ast: ast,
                    sema: sema,
                    arena: arena,
                    interner: interner,
                    propertyConstantInitializers: propertyConstantInitializers,
                    instructions: &lambdaBody
                )
            }
        }
        if !driver.controlFlowLowerer.isTerminatedExpr(loweredBody, arena: arena, sema: sema) {
            let returnedBody = boxErasedReturnValue(
                loweredBody,
                returnType: substitutedReturnType,
                returnsErasedGeneric: returnsErasedGeneric,
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &lambdaBody
            )
            lambdaBody.append(.returnValue(returnedBody))
        }
        lambdaBody.append(.endBlock)
    }

    private func lowerNonCapturingLambda(
        exprID: ExprID,
        lambdaSymbol: SymbolID,
        params: [InternedString],
        bodyExpr: ExprID,
        allowsNonLocalReturn: Bool,
        hasExplicitReceiverParam: Bool,
        lambdaParameterTypes: [TypeID],
        lambdaReturnType: TypeID,
        substitutedReturnType: TypeID,
        returnsErasedGeneric: Bool,
        erasedLambdaReturnClaim: (declaredSymbol: SymbolID, substituted: TypeID)?,
        functionType: FunctionType?,
        isSamConversion: Bool,
        boundType: TypeID?,
        effectiveFuncTypeID: TypeID?,
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID {
        let lambdaName = syntheticLambdaName(for: exprID, interner: interner)
        let contextParameterTypes = functionType?.contextReceivers ?? []
        let contextParameterCount = contextParameterTypes.count

        let lambdaParameters = makeLambdaValueParameters(exprID: exprID, types: lambdaParameterTypes)

        let scopeSnapshot = driver.ctx.saveScope()
        defer { driver.ctx.restoreScope(scopeSnapshot) }
        prepareLambdaScope(scopeSnapshot, allowsNonLocalReturn: allowsNonLocalReturn)

        var lambdaBody: [KIRInstruction] = [.beginBlock]

        for (paramIndex, lambdaParam) in lambdaParameters.enumerated() {
            let paramExpr = emitConstant(.symbolRef(lambdaParam.symbol), type: lambdaParam.type, arena: arena, into: &lambdaBody)
            driver.ctx.setLocalValue(paramExpr, for: lambdaParam.symbol)

            if paramIndex == contextParameterCount, hasExplicitReceiverParam {
                driver.ctx.setImplicitReceiver(symbol: lambdaParam.symbol, exprID: paramExpr)
            }
        }

        bindCoroutineScopeLambdaReceiver(exprID, sema: sema, arena: arena, interner: interner, instructions: &lambdaBody)
        registerLambdaReceiverValue(lambdaExprID: exprID, hasReceiverParam: functionType?.receiver != nil)

        registerLambdaValueParameterNames(
            params, functionType: functionType, lambdaParameters: lambdaParameters,
            closureParamCount: 0, contextParameterCount: contextParameterCount,
            hasReceiverParam: hasExplicitReceiverParam, interner: interner
        )

        lowerLambdaBody(
            bodyExpr: bodyExpr, lambdaParameters: lambdaParameters,
            contextParameterTypes: contextParameterTypes, closureParamCount: 0,
            substitutedReturnType: substitutedReturnType, returnsErasedGeneric: returnsErasedGeneric,
            erasedLambdaReturnClaim: erasedLambdaReturnClaim,
            shared: .init(ast: ast, sema: sema, arena: arena, interner: interner,
                          propertyConstantInitializers: propertyConstantInitializers),
            lambdaBody: &lambdaBody
        )

        let (effectiveIsSuspend, hasNonLocalReturn, hasNonLocalLoopJump) = lambdaBodyEffects(
            lambdaBody, exprID: exprID, functionType: functionType,
            arena: arena, sema: sema, interner: interner
        )

        let lambdaDecl = arena.appendDecl(
            .function(
                KIRFunction(
                    symbol: lambdaSymbol,
                    name: lambdaName,
                    params: lambdaParameters,
                    returnType: lambdaReturnType,
                    body: lambdaBody,
                    isSuspend: effectiveIsSuspend,
                    isInline: !effectiveIsSuspend || hasNonLocalReturn || hasNonLocalLoopJump,
                    isInlineOnly: hasNonLocalReturn || hasNonLocalLoopJump
                )
            )
        )
        driver.ctx.appendGeneratedCallableDecl(lambdaDecl)

        if isSamConversion,
           let boundType,
           case let .classType(interfaceType) = sema.types.kind(of: boundType),
           let samValue = lowerSamWrapperValue(
               exprID,
               interfaceType: interfaceType,
               lambdaSymbol: lambdaSymbol,
               lambdaName: lambdaName,
               lambdaReturnType: lambdaReturnType,
               captureBindings: [],
               samMethodReceiverType: functionType?.receiver,
               samMethodContextParameterTypes: functionType?.contextReceivers ?? [],
               samMethodParamTypes: functionType?.params ?? lambdaParameterTypes,
               sema: sema,
               arena: arena,
               interner: interner,
               instructions: &instructions
           )
        {
            return samValue
        }

        let lambdaValueType = effectiveFuncTypeID
            ?? sema.types.make(
                .functionType(
                    FunctionType(
                        params: lambdaParameterTypes,
                        returnType: lambdaReturnType,
                        isSuspend: effectiveIsSuspend,
                        nullability: .nonNull
                    )
                )
            )
        let lambdaValueExpr = emitConstant(.symbolRef(lambdaSymbol), type: lambdaValueType, arena: arena, into: &instructions)

        if !hasNonLocalReturn {
            emitFunctionDescription(
                value: lambdaValueExpr,
                description: functionType.map {
                    functionTypeDescription($0, sema: sema, interner: interner)
                } ?? "kotlin.Function\(lambdaParameterTypes.count)",
                identity: functionType == nil,
                sema: sema, arena: arena, interner: interner, instructions: &instructions
            )
        }

        driver.ctx.registerCallableValue(
            lambdaValueExpr,
            symbol: lambdaSymbol,
            callee: lambdaName,
            captureArguments: [],
            hasClosureParam: false
        )

        // A stored lambda can reach an erased invocation — or an identity
        // probe (`===`, `contains`, `indexOf`, `remove`, map keys) — after
        // leaving through a factory, property, field or cast. Materialize
        // every function-typed non-capturing lambda into its function-value
        // box here so the value that escapes is the same object a collection
        // later stores and reads back (KUU-4037), matching kotlinc where a
        // lambda is an object. Primitive-parameter lambdas additionally need
        // the adapter's argument check/unbox before the body (KUU-3535).
        if !hasNonLocalReturn,
           !allowsNonLocalReturn,
           !isSamConversion,
           !sema.bindings.isCoroutineLauncherLambdaExpr(exprID),
           !sema.bindings.rawSuspendEntryLambdaExprIDs.contains(exprID),
           let functionType
        {
            let functionValueType = sema.bindings.functionValueExpectedType(for: exprID)
                .flatMap { typeID -> FunctionType? in
                    guard case let .functionType(expectedType) = sema.types.kind(of: typeID) else {
                        return nil
                    }
                    return expectedType
                } ?? functionType
            if let materialized = materializeEscapingCallableValue(
                exprID: exprID,
                lambdaSymbol: lambdaSymbol,
                lambdaName: lambdaName,
                lambdaReturnType: lambdaReturnType,
                functionType: functionValueType,
                captureArguments: [],
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions
            ) {
                emitLambdaEnclosingClassMetadata(
                    exprID: exprID,
                    value: materialized,
                    ast: ast,
                    sema: sema,
                    arena: arena,
                    interner: interner,
                    instructions: &instructions
                )
                return materialized
            }
        }

        if !hasNonLocalReturn, let functionType {
            emitFunctionValueTypeTag(
                lambdaValueExpr, functionType: functionType, sema: sema,
                arena: arena, interner: interner, instructions: &instructions
            )
        }
        emitLambdaEnclosingClassMetadata(
            exprID: exprID,
            value: lambdaValueExpr,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        )
        return lambdaValueExpr
    }
}
