
extension KIRLoweringDriver {
    func postProcessTopLevelInitializersAndDelegates(
        ast: ASTModule,
        sema: SemaModule,
        compilationCtx: CompilationContext,
        arena: KIRArena,
        allTopLevelInitInstructions: KIRLoweringEmitContext,
        delegateStorageSymbolByPropertySymbol: [SymbolID: SymbolID]
    ) {
        guard !allTopLevelInitInstructions.isEmpty || !delegateStorageSymbolByPropertySymbol.isEmpty else { return }

        let interner = compilationCtx.interner
        let entrySymbol = compilationCtx.options.emit == .library ? nil : ExecutableEntryPointSelector.firstFileLevelSymbol(
            ast: ast, bindings: sema.bindings, arena: arena, interner: interner,
            symbols: sema.symbols, entryPointFQName: compilationCtx.options.entryPointFQName
        )
        var startupInitializers = allTopLevelInitInstructions
        if entrySymbol != nil, !startupInitializers.isEmpty {
            let flagName = interner.intern("$startupInitialized")
            let flagSymbol = sema.symbols.define(
                kind: .field, name: flagName,
                fqName: [interner.intern(compilationCtx.options.moduleName), flagName],
                declSite: nil, visibility: .private, flags: [.synthetic]
            )
            _ = arena.appendDecl(.global(KIRGlobal(symbol: flagSymbol, type: sema.types.booleanType)))
            let flag = arena.appendTemporary(type: sema.types.booleanType)
            let yes = arena.appendExpr(.boolLiteral(true), type: sema.types.booleanType)
            let done = ctx.makeLoopLabel()
            var guarded: KIRLoweringEmitContext = []
            guarded.append(.loadGlobal(result: flag, symbol: flagSymbol))
            guarded.append(.constValue(result: yes, value: .boolLiteral(true)))
            guarded.append(.jumpIfEqual(lhs: flag, rhs: yes, target: done))
            guarded.append(.storeGlobal(value: yes, symbol: flagSymbol))
            let relocated = KIRLabelRelocation.relocatingLabels(
                of: startupInitializers.instructions, toAvoidCollisionsWith: [.label(done)]
            )
            for (instruction, location) in zip(relocated, startupInitializers.instructionLocations) {
                guarded.currentSourceRange = location
                guarded.append(instruction)
            }
            guarded.currentSourceRange = nil
            guarded.append(.label(done))
            startupInitializers = guarded
        }

        // The delegate rewrite only adds KIR expressions/instructions, so
        // the Sema property/storage map is identical for every function.
        // Match the original scan gate: no delegate or no function means no scan.
        let delegateStorage: (properties: [SymbolID: SymbolID], storageSymbols: Set<SymbolID>)?
        if !delegateStorageSymbolByPropertySymbol.isEmpty,
           arena.declarations.contains(where: {
               if case .function = $0 { return true }
               return false
           })
        {
            var fullStorageMap = delegateStorageSymbolByPropertySymbol
            for symbol in sema.symbols.allSymbols() where symbol.kind == .property {
                if let storageSymbol = sema.symbols.delegateStorageSymbol(for: symbol.id) {
                    fullStorageMap[symbol.id] = storageSymbol
                }
            }
            delegateStorage = (fullStorageMap, Set(fullStorageMap.values))
        } else {
            delegateStorage = nil
        }

        arena.transformFunctions { function in
            var updated = function
            if function.symbol == entrySymbol, !startupInitializers.isEmpty {
                updated.replaceBody(injectTopLevelInits(
                    body: function.body,
                    bodyLocations: function.instructionLocations,
                    inits: startupInitializers
                ))
            }

            if let delegateStorage {
                updated.replaceBody(rewriteDelegateAccesses(
                    body: updated.body,
                    bodyLocations: updated.instructionLocations,
                    sema: sema,
                    arena: arena,
                    fullStorageMap: delegateStorage.properties,
                    storageSymbols: delegateStorage.storageSymbols, interner: interner
                ))
            }

            return updated
        }
    }


    private func injectTopLevelInits(
        body: [KIRInstruction],
        bodyLocations: [SourceRange?],
        inits: KIRLoweringEmitContext
    ) -> KIRLoweringEmitContext {
        let relocatedInits = KIRLabelRelocation.relocatingLabels(
            of: inits.instructions,
            toAvoidCollisionsWith: body
        )
        var newBody = KIRLoweringEmitContext()
        func appendAll(
            _ instructions: some Sequence<KIRInstruction>,
            locations: some Sequence<SourceRange?>
        ) {
            for (instruction, location) in zip(instructions, locations) {
                newBody.currentSourceRange = location
                newBody.append(instruction)
            }
        }
        if let first = body.first, case .beginBlock = first {
            newBody.currentSourceRange = bodyLocations.first ?? nil
            newBody.append(first)
            appendAll(relocatedInits, locations: inits.instructionLocations)
            appendAll(body.dropFirst(), locations: bodyLocations.dropFirst())
        } else {
            appendAll(relocatedInits, locations: inits.instructionLocations)
            appendAll(body, locations: bodyLocations)
        }
        return newBody
    }


    private func rewriteDelegateAccesses(
        body: [KIRInstruction],
        bodyLocations: [SourceRange?],
        sema: SemaModule,
        arena: KIRArena,
        fullStorageMap: [SymbolID: SymbolID],
        storageSymbols: Set<SymbolID>,
        interner: StringInterner
    ) -> KIRLoweringEmitContext {
        let getValueName = interner.intern("getValue")
        let setValueName = interner.intern("setValue")
        let getAccessorName = interner.intern("get")
        let setAccessorName = interner.intern("set")
        let intType = sema.types.make(.primitive(.int, .nonNull))

        var copyTargetExprs: Set<KIRExprID> = []
        for instruction in body {
            if case let .copy(_, toExpr) = instruction { copyTargetExprs.insert(toExpr) }
        }

        var targets: [KIRExprID: SymbolID] = [:]
        var result = KIRLoweringEmitContext()
        result.instructions.reserveCapacity(body.count)

        // begin/endFinallyGuard regions delimit try bodies already wrapped by
        // appendThrowAwareInstructions. A synthesized accessor call landing
        // inside one must route its thrown value the same way, or the
        // exception propagates out of the function instead of reaching the
        // enclosing catch dispatch (KSWIFTK-LINK-0003 on a top-level
        // `Delegates.notNull()` read wrapped in try/catch).
        var guardStack: [FinallyGuardThrowContext?] = []

        func appendAccessorCall(
            symbol: SymbolID,
            callee: InternedString,
            arguments: [KIRExprID],
            callResult: KIRExprID?
        ) {
            guard let context = guardStack.last ?? nil else {
                result.append(.call(symbol: symbol, callee: callee, arguments: arguments, result: callResult, canThrow: false))
                return
            }
            result.append(.call(
                symbol: symbol, callee: callee, arguments: arguments,
                result: callResult, canThrow: true, thrownResult: context.exceptionSlot
            ))
            let unknownTypeToken = arena.appendExpr(.intLiteral(0), type: intType)
            result.append(.constValue(result: unknownTypeToken, value: .intLiteral(0)))
            result.append(.copy(from: unknownTypeToken, to: context.exceptionTypeSlot))
            result.append(.jumpIfNotNull(value: context.exceptionSlot, target: context.thrownTarget))
        }

        for (index, instruction) in body.enumerated() {
            result.currentSourceRange = index < bodyLocations.count
                ? bodyLocations[index]
                : nil
            switch instruction {
            case .beginFinallyGuard:
                guardStack.append(resolveGuardRegionThrowContext(body: body, beginIndex: index))
                result.append(instruction)
                continue
            case .endFinallyGuard:
                _ = guardStack.popLast()
                result.append(instruction)
                continue
            default:
                break
            }

            if case let .call(symbol, callee, _, _, _, _, _, _) = instruction,
               let storageSymbol = symbol,
               storageSymbols.contains(storageSymbol),
               callee == getValueName || callee == setValueName
            {
                result.append(instruction)
                continue
            }

            if case let .loadGlobal(res, sym) = instruction,
               fullStorageMap[sym] != nil
            {
                appendAccessorCall(
                    symbol: SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: sym),
                    callee: getAccessorName,
                    arguments: [],
                    callResult: res
                )
                continue
            }

            if case let .constValue(res, value) = instruction,
               case let .symbolRef(sym) = value,
               fullStorageMap[sym] != nil
            {
                if copyTargetExprs.contains(res) {
                    targets[res] = sym
                    // This symbol reference is only the marker pairing the
                    // assignment target with its following copy. The copy is
                    // rewritten to the delegate setter below, so retaining
                    // the marker would let PropertyLowering reinterpret it as
                    // a getter read before the setter (notably breaking an
                    // uninitialized `Delegates.notNull()` property).
                } else {
                    appendAccessorCall(
                        symbol: SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: sym),
                        callee: getAccessorName,
                        arguments: [],
                        callResult: res
                    )
                }
                continue
            }

            if case let .copy(fromExpr, toExpr) = instruction,
               let propSym = targets.removeValue(forKey: toExpr),
               fullStorageMap[propSym] != nil
            {
                appendAccessorCall(
                    symbol: SyntheticSymbolScheme.propertySetterAccessorSymbol(for: propSym),
                    callee: setAccessorName,
                    arguments: [fromExpr],
                    callResult: nil
                )
                continue
            }

            result.append(instruction)
        }
        return result
    }

    struct FinallyGuardThrowContext {
        var exceptionSlot: KIRExprID
        var exceptionTypeSlot: KIRExprID
        var thrownTarget: Int32
    }

    func resolveGuardRegionThrowContext(
        body: [KIRInstruction],
        beginIndex: Int
    ) -> FinallyGuardThrowContext? {
        var depth = 0
        var matchingEnd = -1
        var index = beginIndex + 1
        while index < body.count {
            switch body[index] {
            case .beginFinallyGuard:
                depth += 1
            case .endFinallyGuard:
                if depth == 0 {
                    matchingEnd = index
                } else {
                    depth -= 1
                }
            case let .jumpIfNotNull(value, target) where depth == 0:
                if index >= 2,
                   case let .copy(from: token, to: typeSlot) = body[index - 1],
                   case let .constValue(result: tokenDef, value: .intLiteral(0)) = body[index - 2],
                   tokenDef == token
                {
                    return FinallyGuardThrowContext(
                        exceptionSlot: value,
                        exceptionTypeSlot: typeSlot,
                        thrownTarget: target
                    )
                }
            default:
                break
            }
            if matchingEnd >= 0 { break }
            index += 1
        }
        guard matchingEnd >= 0 else { return nil }

        // Init block the guard producers emit just before the region:
        //   constValue(a, .null); constValue(b, .intLiteral(0));
        //   copy(a -> exceptionSlot); copy(b -> exceptionTypeSlot)
        var exceptionSlot: KIRExprID?
        var exceptionTypeSlot: KIRExprID?
        var cursor = beginIndex - 4
        var remaining = 40
        while cursor >= 0, remaining > 0 {
            switch body[cursor] {
            case .label, .jump, .jumpIfEqual, .jumpIfNotNull,
                 .beginFinallyGuard, .endFinallyGuard,
                 .beginBlock, .endBlock,
                 .returnUnit, .returnValue, .rethrow:
                remaining = 0
            case let .constValue(result: nullConst, value: .null):
                if cursor + 3 < body.count,
                   case let .constValue(result: zeroConst, value: .intLiteral(0)) = body[cursor + 1],
                   case let .copy(from: nullSrc, to: slot) = body[cursor + 2],
                   case let .copy(from: zeroSrc, to: typeSlot) = body[cursor + 3],
                   nullSrc == nullConst, zeroSrc == zeroConst
                {
                    exceptionSlot = slot
                    exceptionTypeSlot = typeSlot
                    remaining = 0
                }
            default:
                break
            }
            cursor -= 1
            remaining -= 1
        }

        var thrownTarget: Int32?
        if exceptionSlot != nil {
            var scan = matchingEnd + 1
            while scan < body.count, scan <= matchingEnd + 8 {
                if case let .label(labelID) = body[scan] {
                    thrownTarget = labelID
                    break
                }
                scan += 1
            }
        }

        guard let exceptionSlot, let exceptionTypeSlot, let thrownTarget else {
            return nil
        }
        return FinallyGuardThrowContext(
            exceptionSlot: exceptionSlot,
            exceptionTypeSlot: exceptionTypeSlot,
            thrownTarget: thrownTarget
        )
    }
}

extension KIRLoweringDriver {
    /// vetoable delegate objects). These callbacks cannot simply gain an extra
    /// KIR parameter because the runtime side always invokes them through a
    /// fixed dispatch entry point
    /// (`kk_function_invoke_0` for `.lazy`, `kk_function_invoke_3` for
    /// `.observable`/`.vetoable`) that already distinguishes a raw thunk
    /// pointer from a boxed `Function0`/`Function3` closure value (BUG-151
    /// made the latter dispatch safe for `.observable`/`.vetoable` too, by
    /// unboxing through the same arity-tagged `RuntimeFunctionValueBox` the
    /// general closure-invocation path uses). Captured outer values are
    /// threaded in by materializing a closure object instead, mirroring
    func lowerDelegateLambdaBody(
        delegateBody: FunctionBody?,
        delegateBodyParams: [InternedString] = [],
        valueType: TypeID? = nil,
        propertySymbol: SymbolID,
        paramCount: Int,
        shared: KIRLoweringSharedContext,
        emit instructions: inout KIRLoweringEmitContext
    ) -> KIRExprID {
        let sema = shared.sema
        let arena = shared.arena
        let interner = shared.interner
        let outerReceiver = ctx.activeImplicitReceiver()

        let scopeSnapshot = ctx.saveScope()
        let capturedValues = capturedDelegateLambdaParameterValues(
            delegateBody: delegateBody,
            scopeSnapshot: scopeSnapshot,
            ast: shared.ast,
            sema: sema,
            arena: arena
        )
        defer { ctx.restoreScope(scopeSnapshot) }
        ctx.resetScopeForFunction()

        let lambdaSymbol = ctx.allocateSyntheticGeneratedSymbol()
        let lambdaName = interner.intern("kk_delegate_lambda_\(propertySymbol.rawValue)")

        var numberedParams: [KIRParameter] = []
        for i in 0 ..< paramCount {
            let paramSymbol = SyntheticSymbolScheme.delegateLambdaParameterSymbol(
                for: propertySymbol, at: i
            )
            // `(property, oldValue, newValue)`: only the two value parameters
            // carry the property's type; typing them keeps operations on them
            // (comparisons, string templates) from treating the raw value as an
            // untyped object handle.
            let paramType = i == 0 ? sema.types.anyType : (valueType ?? sema.types.anyType)
            numberedParams.append(KIRParameter(symbol: paramSymbol, type: paramType))
        }
        let receiverParam: KIRParameter? = outerReceiver.map { receiver in
            KIRParameter(
                symbol: ctx.allocateSyntheticGeneratedSymbol(),
                type: arena.exprType(receiver.exprID) ?? sema.types.anyType
            )
        }
        let capturedParams = capturedValues.map { capture in
            KIRParameter(symbol: ctx.allocateSyntheticGeneratedSymbol(), type: capture.type)
        }
        let params = (receiverParam.map { [$0] } ?? []) + capturedParams + numberedParams

        var lambdaBody: KIRLoweringEmitContext = [.beginBlock]
        if let receiverParam {
            let receiverExpr = arena.appendExpr(.symbolRef(receiverParam.symbol), type: receiverParam.type)
            lambdaBody.append(.constValue(result: receiverExpr, value: .symbolRef(receiverParam.symbol)))
            ctx.setLocalValue(receiverExpr, for: receiverParam.symbol)
            // Bare-name instance-field references inside this body must resolve
            // against the captured receiver, not the enclosing constructor's —
            // this standalone function has no way to see that one.
            ctx.setImplicitReceiver(symbol: receiverParam.symbol, exprID: receiverExpr)
        }
        for (capture, param) in zip(capturedValues, capturedParams) {
            let captureExpr = arena.appendExpr(.symbolRef(param.symbol), type: param.type)
            lambdaBody.append(.constValue(result: captureExpr, value: .symbolRef(param.symbol)))
            ctx.setLocalValue(captureExpr, for: capture.symbol)
        }
        objectLiteralLowerer.restoreObjectLiteralCaptures(
            forMemberFunction: propertySymbol,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &lambdaBody.instructions
        )
        let underscore = interner.intern("_")
        for (index, param) in numberedParams.enumerated() {
            let paramExpr = arena.appendExpr(.symbolRef(param.symbol), type: param.type)
            lambdaBody.append(.constValue(result: paramExpr, value: .symbolRef(param.symbol)))
            ctx.setLocalValue(paramExpr, for: param.symbol)
            guard index < delegateBodyParams.count else { continue }
            let name = delegateBodyParams[index]
            guard name != underscore else { continue }
            ctx.registerLambdaParam(symbol: param.symbol, forName: name)
        }

        switch delegateBody {
        case let .block(exprIDs, _):
            var lastValue: KIRExprID?
            for exprID in exprIDs {
                lastValue = lowerExpr(exprID, shared: shared, emit: &lambdaBody)
            }
            if let lastValue {
                lambdaBody.append(.returnValue(lastValue))
            } else {
                lambdaBody.append(.returnUnit)
            }
        case let .expr(exprID, _):
            let value = lowerExpr(exprID, shared: shared, emit: &lambdaBody)
            lambdaBody.append(.returnValue(value))
        case .unit, nil:
            lambdaBody.append(.returnUnit)
        }
        lambdaBody.append(.endBlock)

        let lambdaDecl = arena.appendDecl(.function(KIRFunction(
            symbol: lambdaSymbol, name: lambdaName, params: params,
            returnType: sema.types.anyType, body: lambdaBody,
            isSuspend: false, isInline: false
        )))
        ctx.appendGeneratedCallableDecl(lambdaDecl)

        if outerReceiver == nil, !capturedValues.isEmpty {
            return materializeCapturingDelegateLambda(
                innerLambdaSymbol: lambdaSymbol,
                innerLambdaName: lambdaName,
                receiverExpr: nil,
                capturedValues: capturedValues,
                numberedParams: numberedParams,
                returnType: sema.types.anyType,
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions
            )
        }

        guard let outerReceiver else {
            // KSP-491: `lambdaSymbol` above was previously returned bare (a
            // "raw thunk" `(numberedParams...) -> T` function pointer),
            // relying on it only ever being invoked through
            // kk_function_invoke_0/_3's raw-thunk branch. Passed instead to a
            // real Kotlin closure-typed parameter (`LazyImpl`'s
            // `initializer`, `ObservableProperty`'s callback, ...)
            // and invoked there through ordinary closure-call syntax, the
            // value must be a genuine boxed FunctionN -- but
            // `kk_function_create_N` boxes a `(closureRaw, args..., outThrown)`-
            // shaped pointer, one parameter more than `lambdaSymbol` has, so
            // boxing it directly shifts every argument by one slot at
            // invocation. Wrap it in a trivial closure-shaped adapter (an
            // unused leading parameter, forwarding the rest) first, mirroring
            // `materializeCapturingDelegateLambda` below minus the actual
            // capture load this receiverless case has nothing to load.
            let adapterSymbol = boxableDelegateLambdaAdapter(
                innerLambdaSymbol: lambdaSymbol,
                innerLambdaName: lambdaName,
                numberedParams: numberedParams,
                sema: sema,
                arena: arena,
                interner: interner
            )
            let lambdaRefExpr = arena.appendExpr(.symbolRef(adapterSymbol), type: sema.types.anyType)
            instructions.append(.constValue(result: lambdaRefExpr, value: .symbolRef(adapterSymbol)))
            return boxDelegateLambdaAsClosure(
                lambdaRefExpr: lambdaRefExpr,
                paramCount: paramCount,
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions
            )
        }
        return materializeCapturingDelegateLambda(
            innerLambdaSymbol: lambdaSymbol,
            innerLambdaName: lambdaName,
            receiverExpr: outerReceiver.exprID,
            capturedValues: capturedValues,
            numberedParams: numberedParams,
            returnType: sema.types.anyType,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        )
    }

    private func capturedDelegateLambdaParameterValues(
        delegateBody: FunctionBody?,
        scopeSnapshot: KIRLoweringContext.ScopeSnapshot,
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena
    ) -> [(symbol: SymbolID, value: KIRExprID, type: TypeID)] {
        guard let delegateBody else { return [] }
        let outerParameters = Set(scopeSnapshot.localValuesBySymbol.keys.filter { symbol in
            sema.symbols.symbol(symbol)?.kind == .valueParameter
        })
        guard !outerParameters.isEmpty else { return [] }

        let capturedSymbols = CaptureAnalyzer().collectCapturedOuterSymbols(
            inBody: delegateBody,
            ast: ast,
            sema: sema,
            outerSymbols: outerParameters,
            skipNestedClosures: false
        )
        return capturedSymbols.compactMap { symbol in
            guard let value = scopeSnapshot.localValuesBySymbol[symbol] else { return nil }
            let type = arena.exprType(value) ?? lambdaLowerer.typeForSymbolReference(symbol, sema: sema)
            return (symbol: symbol, value: value, type: type)
        }
    }

    private func boxableDelegateLambdaAdapter(
        innerLambdaSymbol: SymbolID,
        innerLambdaName: InternedString,
        numberedParams: [KIRParameter],
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner
    ) -> SymbolID {
        let adapterSymbol = ctx.allocateSyntheticGeneratedSymbol()
        let adapterName = interner.intern("kk_delegate_lambda_noop_adapter_\(adapterSymbol.rawValue)")
        let closureParam = KIRParameter(symbol: ctx.allocateSyntheticGeneratedSymbol(), type: sema.types.intType)
        let adapterNumberedParams = numberedParams.map {
            KIRParameter(symbol: ctx.allocateSyntheticGeneratedSymbol(), type: $0.type)
        }
        let adapterParams = [closureParam] + adapterNumberedParams

        var body: KIRLoweringEmitContext = [.beginBlock]
        var forwardedArgs: [KIRExprID] = []
        for param in adapterNumberedParams {
            let paramExpr = arena.appendExpr(.symbolRef(param.symbol), type: param.type)
            body.append(.constValue(result: paramExpr, value: .symbolRef(param.symbol)))
            forwardedArgs.append(paramExpr)
        }
        let callResult = arena.appendTemporary(type: sema.types.anyType)
        body.append(.call(symbol: innerLambdaSymbol, callee: innerLambdaName, arguments: forwardedArgs, result: callResult, canThrow: false))
        body.append(.returnValue(callResult))
        body.append(.endBlock)

        let adapterDecl = arena.appendDecl(.function(KIRFunction(
            symbol: adapterSymbol, name: adapterName, params: adapterParams,
            returnType: sema.types.anyType, body: body, isSuspend: false, isInline: false
        )))
        ctx.appendGeneratedCallableDecl(adapterDecl)
        return adapterSymbol
    }

    private func boxDelegateLambdaAsClosure(
        lambdaRefExpr: KIRExprID,
        paramCount: Int,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout KIRLoweringEmitContext
    ) -> KIRExprID {
        let zeroClosureExpr = arena.appendExpr(.intLiteral(0), type: sema.types.intType)
        instructions.append(.constValue(result: zeroClosureExpr, value: .intLiteral(0)))
        let createCallee: InternedString = switch paramCount {
        case 0: interner.intern("kk_function_create_0")
        case 1: interner.intern("kk_function_create_1")
        case 2: interner.intern("kk_function_create_2")
        case 3: interner.intern("kk_function_create_3")
        case 4: interner.intern("kk_function_create_4")
        case 5: interner.intern("kk_function_create_5")
        default: preconditionFailure("Unsupported delegate callback arity: \(paramCount)")
        }
        let materializedExpr = arena.appendTemporary(type: sema.types.anyType)
        instructions.append(.call(callee: createCallee, arguments: [lambdaRefExpr, zeroClosureExpr], result: materializedExpr, canThrow: false))
        return materializedExpr
    }

    private func materializeCapturingDelegateLambda(
        innerLambdaSymbol: SymbolID,
        innerLambdaName: InternedString,
        receiverExpr: KIRExprID?,
        capturedValues: [(symbol: SymbolID, value: KIRExprID, type: TypeID)],
        numberedParams: [KIRParameter],
        returnType: TypeID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout KIRLoweringEmitContext
    ) -> KIRExprID {
        let adapterSymbol = ctx.allocateSyntheticGeneratedSymbol()
        let adapterName = interner.intern("kk_delegate_lambda_adapter_\(adapterSymbol.rawValue)")
        let closureParam = KIRParameter(symbol: ctx.allocateSyntheticGeneratedSymbol(), type: sema.types.intType)
        let firstCaptureOffset = Int64(2)
        let adapterNumberedParams = numberedParams.map {
            KIRParameter(symbol: ctx.allocateSyntheticGeneratedSymbol(), type: $0.type)
        }
        let adapterParams = [closureParam] + adapterNumberedParams

        var body: KIRLoweringEmitContext = [.beginBlock]
        let closureExpr = arena.appendExpr(.symbolRef(closureParam.symbol), type: closureParam.type)
        body.append(.constValue(result: closureExpr, value: .symbolRef(closureParam.symbol)))

        let captureTypes = (receiverExpr.map { [arena.exprType($0) ?? sema.types.anyType] } ?? [])
            + capturedValues.map { $0.type }
        var forwardedArgs: [KIRExprID] = []
        for (index, captureType) in captureTypes.enumerated() {
            let offset = firstCaptureOffset + Int64(index)
            let offsetExpr = arena.appendExpr(.intLiteral(offset), type: sema.types.intType)
            body.append(.constValue(result: offsetExpr, value: .intLiteral(offset)))
            let loadedCapture = arena.appendTemporary(type: captureType)
            body.append(.call(
                callee: interner.intern("kk_array_get_inbounds"),
                arguments: [closureExpr, offsetExpr],
                result: loadedCapture,
                canThrow: false
            ))
            forwardedArgs.append(loadedCapture)
        }
        for param in adapterNumberedParams {
            let paramExpr = arena.appendExpr(.symbolRef(param.symbol), type: param.type)
            body.append(.constValue(result: paramExpr, value: .symbolRef(param.symbol)))
            forwardedArgs.append(paramExpr)
        }

        let callResult = arena.appendTemporary(type: returnType)
        body.append(.call(symbol: innerLambdaSymbol, callee: innerLambdaName, arguments: forwardedArgs, result: callResult, canThrow: false))
        body.append(.returnValue(callResult))
        body.append(.endBlock)

        let adapterDecl = arena.appendDecl(.function(KIRFunction(
            symbol: adapterSymbol, name: adapterName, params: adapterParams,
            returnType: returnType, body: body, isSuspend: false, isInline: false
        )))
        ctx.appendGeneratedCallableDecl(adapterDecl)

        let captureValues = (receiverExpr.map { [$0] } ?? []) + capturedValues.map { $0.value }
        let slotCount = Int64(2 + captureValues.count)
        let slotCountExpr = arena.appendExpr(.intLiteral(slotCount), type: sema.types.intType)
        instructions.append(.constValue(result: slotCountExpr, value: .intLiteral(slotCount)))
        let classIDExpr = arena.appendExpr(.intLiteral(0), type: sema.types.intType)
        instructions.append(.constValue(result: classIDExpr, value: .intLiteral(0)))
        let closureObj = arena.appendTemporary(type: sema.types.intType)
        instructions.append(.call(
            callee: interner.intern("kk_object_new"),
            arguments: [slotCountExpr, classIDExpr],
            result: closureObj,
            canThrow: false
        ))
        for (index, captureValue) in captureValues.enumerated() {
            let offset = firstCaptureOffset + Int64(index)
            let storeOffsetExpr = arena.appendExpr(.intLiteral(offset), type: sema.types.intType)
            instructions.append(.constValue(result: storeOffsetExpr, value: .intLiteral(offset)))
            let setResult = arena.appendTemporary(type: sema.types.anyType)
            instructions.append(.call(
                callee: interner.intern("kk_array_set"),
                arguments: [closureObj, storeOffsetExpr, captureValue],
                result: setResult,
                canThrow: true
            ))
        }

        let adapterExpr = arena.appendExpr(.symbolRef(adapterSymbol), type: sema.types.intType)
        instructions.append(.constValue(result: adapterExpr, value: .symbolRef(adapterSymbol)))
        let materializedExpr = arena.appendTemporary(type: sema.types.anyType)
        let createCallee: InternedString = switch adapterNumberedParams.count {
        case 0: interner.intern("kk_function_create_0")
        case 1: interner.intern("kk_function_create_1")
        case 2: interner.intern("kk_function_create_2")
        case 3: interner.intern("kk_function_create_3")
        case 4: interner.intern("kk_function_create_4")
        case 5: interner.intern("kk_function_create_5")
        default: preconditionFailure("Unsupported delegate callback arity: \(adapterNumberedParams.count)")
        }
        instructions.append(.call(callee: createCallee, arguments: [adapterExpr, closureObj], result: materializedExpr, canThrow: false))
        return materializedExpr
    }

}
