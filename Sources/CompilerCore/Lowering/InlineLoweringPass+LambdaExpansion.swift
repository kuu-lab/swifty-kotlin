extension InlineLoweringPass {
    func lambdaCaptureArguments(
        for callableExpr: KIRExprID,
        symbol: SymbolID,
        aliases: [KIRExprID: KIRExprID],
        arena: KIRArena,
        ctx: KIRContext,
        into body: inout KIRLoweringEmitContext
    ) -> [KIRExprID] {
        let callable = InlineExprAliasing.resolveAlias(of: callableExpr, aliases: aliases)
        let expressionCaptures = lambdaCaptureArgsByExpr[callable]
        let symbolCaptures = arena.lambdaCaptureArgsBySymbol[symbol]
        let decision = LeanInlineLambdaCapturePlanner.authoritativeDecision(
            expressionCaptureCount: expressionCaptures?.count,
            symbolCaptureCount: symbolCaptures?.count,
            hasClosureParameter: arena.callableValueInfo(for: callable)?.hasClosureParam == true
        )
        let captures: [KIRExprID]
        switch decision.captureSource {
        case .expression:
            captures = expressionCaptures ?? []
        case .symbol:
            captures = symbolCaptures ?? []
        case .none:
            captures = []
        }
        precondition(captures.count == decision.captureCount)
        let resolved = captures.map { InlineExprAliasing.resolveAlias(of: $0, aliases: aliases) }
        guard decision.packsEnvironment,
              let types = ctx.sema?.types else { return resolved }
        // A HOF closure parameter receives one environment; passing its captured fields separately binds the final capture as that environment.
        let layout = LeanClosureCapturePlanner.authoritativeDecision(
            captureCount: resolved.count,
            captureIndex: 0
        )
        let count = arena.appendExpr(.intLiteral(layout.slotCount), type: types.intType)
        let classID = arena.appendExpr(.intLiteral(0), type: types.intType)
        body.append(.constValue(result: count, value: .intLiteral(layout.slotCount)))
        body.append(.constValue(result: classID, value: .intLiteral(0)))
        let environment = arena.appendTemporary(type: types.anyType)
        body.append(.call(callee: ctx.interner.intern("kk_object_new"), arguments: [count, classID], result: environment, canThrow: false))
        for (index, capture) in resolved.enumerated() {
            let fieldOffset = LeanClosureCapturePlanner.authoritativeDecision(
                captureCount: resolved.count,
                captureIndex: index
            ).fieldOffset
            let offset = arena.appendExpr(.intLiteral(fieldOffset), type: types.intType)
            body.append(.constValue(result: offset, value: .intLiteral(fieldOffset)))
            body.append(.call(callee: ctx.interner.intern("kk_array_set"), arguments: [environment, offset, capture], result: nil, canThrow: false))
        }
        return [environment]
    }

    func recordClonedLambdaCaptures(
        source: KIRExprID,
        cloned: KIRExprID,
        value: KIRExprKind,
        aliases: [KIRExprID: KIRExprID],
        arena: KIRArena
    ) {
        guard case let .symbolRef(symbol) = value else { return }
        let expressionCaptures = lambdaCaptureArgsByExpr[source]
        let symbolCaptures = arena.lambdaCaptureArgsBySymbol[symbol]
        let decision = LeanInlineLambdaCapturePlanner.authoritativeDecision(
            expressionCaptureCount: expressionCaptures?.count,
            symbolCaptureCount: symbolCaptures?.count,
            hasClosureParameter: arena.callableValueInfo(for: source)?.hasClosureParam == true
        )
        let captures: [KIRExprID]
        switch decision.captureSource {
        case .expression:
            captures = expressionCaptures ?? []
        case .symbol:
            captures = symbolCaptures ?? []
        case .none:
            captures = []
        }
        precondition(captures.count == decision.captureCount)
        guard !captures.isEmpty else { return }
        let clonedCaptures = captures.map {
            InlineExprAliasing.resolveAlias(of: $0, aliases: aliases)
        }
        lambdaCaptureArgsByExpr[cloned] = clonedCaptures
        if let info = arena.callableValueInfo(for: source) {
            arena.callableValueInfoByExprID[cloned] = KIRCallableValueInfo(
                symbol: symbol,
                callee: info.callee,
                captureArguments: clonedCaptures,
                hasClosureParam: info.hasClosureParam
            )
        } else if let function = arena.function(for: symbol) {
            arena.callableValueInfoByExprID[cloned] = KIRCallableValueInfo(
                symbol: symbol,
                callee: function.name,
                captureArguments: clonedCaptures,
                hasClosureParam: false
            )
        }
    }

    private func lambdaSymbolRef(
        for expr: KIRExprID,
        arena: KIRArena,
        callerBodyIndex: InlineCallerBodyIndex
    ) -> SymbolID? {
        if case let .symbolRef(symbol)? = arena.expr(expr) {
            return symbol
        }
        return callerBodyIndex.symbolRefBound(to: expr)
    }

    func resolveLambdaFunction(
        argExpr: KIRExprID,
        arena: KIRArena,
        allFunctionsBySymbol: [SymbolID: KIRFunction],
        callerBodyIndex: InlineCallerBodyIndex,
        ctx: KIRContext? = nil
    ) -> KIRFunction? {
        stats.resolveLambdaCalls += 1
        let producerCount = callerBodyIndex.producerCount(of: argExpr)
        let mayResolveStatically = producerCount <= 1
        let directSymbol = mayResolveStatically
            ? lambdaSymbolRef(for: argExpr, arena: arena, callerBodyIndex: callerBodyIndex)
            : nil
        let producers: [LeanInlineLambdaResolutionPlanner.ProducerCallSite]
        if mayResolveStatically, let ctx {
            producers = callerBodyIndex.callSites(producing: argExpr).map { callSite in
                let argumentSymbol = callSite.arguments.first.flatMap {
                    lambdaSymbolRef(for: $0, arena: arena, callerBodyIndex: callerBodyIndex)
                }
                return LeanInlineLambdaResolutionPlanner.ProducerCallSite(
                    calleeName: ctx.interner.resolve(callSite.callee),
                    argumentSymbol: argumentSymbol,
                    captureArgument: callSite.arguments.dropFirst().first
                )
            }
        } else {
            producers = []
        }
        var functionSymbols: Set<SymbolID> = []
        if let directSymbol, allFunctionsBySymbol[directSymbol] != nil {
            functionSymbols.insert(directSymbol)
        }
        for producer in producers {
            if let symbol = producer.argumentSymbol, allFunctionsBySymbol[symbol] != nil {
                functionSymbols.insert(symbol)
            }
        }
        guard let decision = LeanInlineLambdaResolutionPlanner.resolve(
            producerCount: producerCount,
            directSymbol: directSymbol,
            functionSymbols: functionSymbols,
            producers: producers
        ), let function = allFunctionsBySymbol[decision.symbol] else {
            return nil
        }
        if let capture = decision.captureArgument {
            lambdaCaptureArgsByExpr[argExpr] = [capture]
        }
        return function
    }

    func expandLambdaBody(
        lambdaFunction: KIRFunction,
        arguments: [KIRExprID],
        module: KIRModule,
        ctx: KIRContext,
        labels: inout InlineLabelAllocator,
        expansionBudget: InlineExpansionBudget? = nil,
        externalLoopAliases: [InlineLoopLabelAliases] = []
    ) -> InlineExpansion? {
        stats.lambdaExpansions += 1
        let budget = expansionBudget ?? InlineExpansionBudget(arena: module.arena)
        guard budget.enter(lambdaFunction, arena: module.arena) else { return nil }
        defer { budget.leave() }
        guard budget.permitsAdditional(arguments.count, outputCount: 0, arena: module.arena) else { return nil }
        var lambdaParamValues: [SymbolID: KIRExprID] = [:]
        let paramCount = lambdaFunction.params.count
        if arguments.count == paramCount {
            for (param, arg) in zip(lambdaFunction.params, arguments) {
                lambdaParamValues[param.symbol] = arg
            }
        } else if arguments.count < paramCount {
            let offset = paramCount - arguments.count
            for i in 0 ..< arguments.count {
                lambdaParamValues[lambdaFunction.params[offset + i].symbol] = arguments[i]
            }
        } else {
            let offset = arguments.count - paramCount
            for i in 0 ..< paramCount {
                lambdaParamValues[lambdaFunction.params[i].symbol] = arguments[offset + i]
            }
        }

        var localExprMap: [KIRExprID: KIRExprID] = [:]
        var lowered = KIRLoweringEmitContext()
        var callAncestries: [Int: [SymbolID]] = [:]
        var callExternalLoopAliases: [Int: [InlineLoopLabelAliases]] = [:]
        let lambdaAncestry = budget.ancestry.filter { !budget.inlineSymbols.contains($0) }
        lowered.instructions.reserveCapacity(lambdaFunction.body.count)
        for param in lambdaFunction.params {
            guard let argument = lambdaParamValues[param.symbol] else { continue }
            let bound = InlineErasedLambdaABI.bindEnumArgumentToInterfaceParameter(
                argument, parameterType: param.type, module: module, ctx: ctx, into: &lowered
            )
            lambdaParamValues[param.symbol] = InlineErasedLambdaABI.bindStringArgumentToErasedParameter(
                bound, parameterType: param.type, module: module, ctx: ctx, into: &lowered
            )
        }
        var returnedExpr: KIRExprID?
        var hasNonLocalReturn = false
        var hasNormalReturn = false

        let returnCount = lambdaFunction.body.reduce(0) { count, inst in
            switch inst {
            case .returnUnit, .returnValue: return count + 1
            default: return count
            }
        }
        let ownsNonLocalReturn = nonLocalReturnTargets.contains(.function(lambdaFunction.symbol))
        let needsMergeLabel = returnCount > 1 || ownsNonLocalReturn
        let exitLabel: Int32
        var mergeResult: KIRExprID?
        if needsMergeLabel {
            exitLabel = labels.allocateScratchLabel()
            let hasValueReturn = lambdaFunction.body.contains {
                if case .returnValue = $0 { return true }
                return false
            }
            if hasValueReturn || ownsNonLocalReturn {
                let returnType = lambdaFunction.returnType
                let mergeID = module.arena.appendTemporary(type: returnType
                )
                mergeResult = mergeID
                if ownsNonLocalReturn {
                    returnedExpr = mergeID
                    lowered.append(.beginNonLocalReturnScope(
                        value: mergeID, target: exitLabel, function: .function(lambdaFunction.symbol)
                    ))
                }
            }
        } else {
            exitLabel = -1
        }

        var labelRemap: [Int32: Int32] = [:]
        for instruction in lambdaFunction.body {
            if case let .label(id) = instruction {
                labelRemap[id] = labels.allocateScratchLabel()
            }
        }
        var enclosingCallAliases = externalLoopAliases
        if !labelRemap.isEmpty {
            enclosingCallAliases.insert(
                InlineLoopLabelAliases(labels: labelRemap, needsRelocation: true), at: 0
            )
        }
        for instruction in lambdaFunction.body {
            guard budget.permitsOutput(lowered.instructions.count, arena: module.arena) else { return nil }
            let outputStart = lowered.instructions.count
            defer {
                for offset in outputStart ..< lowered.instructions.count {
                    if case .call = lowered.instructions[offset], callAncestries[offset] == nil {
                        callAncestries[offset] = lambdaAncestry
                    }
                    if case .call = lowered.instructions[offset], callExternalLoopAliases[offset] == nil {
                        callExternalLoopAliases[offset] = enclosingCallAliases
                    }
                }
            }
            switch instruction {
            case .beginBlock, .endBlock:
                continue

            case .nop, .label, .jump, .jumpIfEqual, .jumpIfNotNull,
                 .beginFinallyGuard, .endFinallyGuard, .beginFinallyCleanup, .endFinallyCleanup,
                 .endNonLocalReturnScope:
                lowered.append(InlineExprCloning.cloneControlFlowInstruction(
                    instruction, aliases: localExprMap, labelRemap: labelRemap
                ))

            case .returnUnit:
                hasNormalReturn = true
                if needsMergeLabel {
                    if mergeResult == nil {
                        returnedExpr = nil
                    }
                    lowered.append(.jump(exitLabel))
                } else {
                    returnedExpr = nil
                }

            case let .returnValue(value):
                hasNormalReturn = true
                let resolved = InlineExprAliasing.resolveAlias(of: value, aliases: localExprMap)
                if needsMergeLabel, let dest = mergeResult {
                    lowered.append(.copy(from: resolved, to: dest))
                    lowered.append(.jump(exitLabel))
                    returnedExpr = dest
                } else {
                    returnedExpr = resolved
                }

            case let .constValue(result, value):
                if case let .symbolRef(symbol) = value,
                   let mapped = lambdaParamValues[symbol]
                {
                    localExprMap[result] = mapped
                    continue
                }
                let loweredResult = InlineExprCloning.cloneOrReuseExpr(result, localExprMap: &localExprMap, in: module.arena)
                recordClonedLambdaCaptures(
                    source: result, cloned: loweredResult, value: value,
                    aliases: localExprMap, arena: module.arena
                )
                lowered.append(.constValue(result: loweredResult, value: value))

            case let .binary(op, lhs, rhs, result):
                let loweredResult = InlineExprCloning.cloneOrReuseExpr(result, localExprMap: &localExprMap, in: module.arena)
                lowered.append(
                    .binary(
                        op: op,
                        lhs: InlineExprAliasing.resolveAlias(of: lhs, aliases: localExprMap),
                        rhs: InlineExprAliasing.resolveAlias(of: rhs, aliases: localExprMap),
                        result: loweredResult
                    )
                )

            case let .call(symbol, callee, args, result, canThrow, thrownResult, isSuperCall, qualifiedSuperType):
                guard budget.permitsAdditional(
                    args.count + (result == nil ? 0 : 2) + (thrownResult == nil ? 0 : 1),
                    outputCount: lowered.instructions.count, arena: module.arena
                ) else { return nil }
                let resolvedArgs = args.map { InlineExprAliasing.resolveAlias(of: $0, aliases: localExprMap) }
                // Keep nested calls in the caller's pending worklist. Recursively
                // expanding inline and lambda bodies here grows the Swift stack
                // with source nesting depth.
                let loweredResult = result.map { expr -> KIRExprID in
                    InlineExprCloning.cloneOrReuseExpr(expr, localExprMap: &localExprMap, in: module.arena)
                }
                let loweredThrownResult = thrownResult.map { expr -> KIRExprID in
                    InlineExprCloning.cloneOrReuseExpr(expr, localExprMap: &localExprMap, in: module.arena)
                }
                lowered.append(
                    .call(
                        symbol: symbol,
                        callee: callee,
                        arguments: resolvedArgs,
                        result: loweredResult,
                        canThrow: canThrow,
                        thrownResult: loweredThrownResult,
                        isSuperCall: isSuperCall,
                        qualifiedSuperType: qualifiedSuperType
                    )
                )

            case let .virtualCall(symbol, callee, receiver, args, result, canThrow, thrownResult, dispatch):
                let loweredResult = result.map { expr -> KIRExprID in
                    InlineExprCloning.cloneOrReuseExpr(expr, localExprMap: &localExprMap, in: module.arena)
                }
                let loweredThrownResult = thrownResult.map { expr -> KIRExprID in
                    InlineExprCloning.cloneOrReuseExpr(expr, localExprMap: &localExprMap, in: module.arena)
                }
                lowered.append(
                    .virtualCall(
                        symbol: symbol,
                        callee: callee,
                        receiver: InlineExprAliasing.resolveAlias(of: receiver, aliases: localExprMap),
                        arguments: args.map { InlineExprAliasing.resolveAlias(of: $0, aliases: localExprMap) },
                        result: loweredResult,
                        canThrow: canThrow,
                        thrownResult: loweredThrownResult,
                        dispatch: dispatch
                    )
                )

            case let .returnIfEqual(lhs, rhs):
                lowered.append(
                    .returnIfEqual(
                        lhs: InlineExprAliasing.resolveAlias(of: lhs, aliases: localExprMap),
                        rhs: InlineExprAliasing.resolveAlias(of: rhs, aliases: localExprMap)
                    )
                )

            case let .copy(from, to):
                // A copy defines its destination, so it clones like a call's
                // result rather than merely resolving an alias: a temporary
                // written from more than one branch (`&&`/`||`/`?:`) would
                // otherwise be cloned by whichever branch happened to be
                // rewritten into a call first and left dangling in the others.
                let loweredFrom = InlineExprAliasing.resolveAlias(of: from, aliases: localExprMap)
                let loweredTo = InlineExprCloning.cloneOrReuseExpr(to, localExprMap: &localExprMap, in: module.arena)
                lowered.append(.copy(from: loweredFrom, to: loweredTo))

            case let .storeGlobal(value, symbol):
                lowered.append(
                    .storeGlobal(
                        value: InlineExprAliasing.resolveAlias(of: value, aliases: localExprMap),
                        symbol: symbol
                    )
                )

            case let .loadGlobal(result, symbol):
                let loweredResult = InlineExprCloning.cloneOrReuseExpr(result, localExprMap: &localExprMap, in: module.arena)
                lowered.append(.loadGlobal(result: loweredResult, symbol: symbol))

            case let .rethrow(value):
                lowered.append(
                    .rethrow(value: InlineExprAliasing.resolveAlias(of: value, aliases: localExprMap))
                )

            case let .unary(op, operand, result):
                let loweredResult = InlineExprCloning.cloneOrReuseExpr(result, localExprMap: &localExprMap, in: module.arena)
                lowered.append(
                    .unary(
                        op: op,
                        operand: InlineExprAliasing.resolveAlias(of: operand, aliases: localExprMap),
                        result: loweredResult
                    )
                )

            case let .nullAssert(operand, result):
                let loweredResult = InlineExprCloning.cloneOrReuseExpr(result, localExprMap: &localExprMap, in: module.arena)
                lowered.append(
                    .nullAssert(
                        operand: InlineExprAliasing.resolveAlias(of: operand, aliases: localExprMap),
                        result: loweredResult
                    )
                )

            case let .nonLocalReturn(value, target):
                hasNonLocalReturn = true
                if let value {
                    lowered.append(.nonLocalReturn(InlineExprAliasing.resolveAlias(of: value, aliases: localExprMap), target: target))
                } else {
                    lowered.append(.nonLocalReturn(nil, target: target))
                }

            case let .beginNonLocalReturnScope(value, target, function):
                let slot = InlineExprCloning.cloneOrReuseExpr(value, localExprMap: &localExprMap, in: module.arena)
                lowered.append(.beginNonLocalReturnScope(value: slot, target: labelRemap[target] ?? target, function: function))

            case let .resumeNonLocalReturn(value):
                lowered.append(.resumeNonLocalReturn(InlineExprAliasing.resolveAlias(of: value, aliases: localExprMap)))

            }
        }

        if needsMergeLabel {
            lowered.append(.label(exitLabel))
            if ownsNonLocalReturn { lowered.append(.endNonLocalReturnScope) }
        }

        guard budget.permitsOutput(lowered.instructions.count, arena: module.arena) else { return nil }
        return InlineExpansion(
            instructions: lowered.instructions,
            returnedExpr: returnedExpr,
            hasNonLocalReturn: hasNonLocalReturn,
            hasNormalReturn: hasNormalReturn,
            callAncestries: callAncestries,
            callExternalLoopAliases: callExternalLoopAliases
        )
    }

    func appendInlinedLambdaExpansion(
        _ lambdaExpansion: InlineExpansion,
        callThrownResult: KIRExprID?,
        localExprMap: [KIRExprID: KIRExprID],
        labels: inout InlineLabelAllocator,
        callAncestries: inout [Int: [SymbolID]],
        callExternalLoopAliases: inout [Int: [InlineLoopLabelAliases]],
        into lowered: inout KIRLoweringEmitContext
    ) {
        let routedSlot = callThrownResult.map {
            InlineExprAliasing.resolveAlias(of: $0, aliases: localExprMap)
        }
        if let routedSlot {
            lowered.append(.constValue(result: routedSlot, value: .null))
        }
        // Stop at the first uncaught throw. Continuing through the expanded
        // lambda can overwrite the slot before the original invoke's catch
        // dispatch observes it (for example recover inside runCatching).
        let dispatchLabel = routedSlot == nil ? nil : labels.allocateScratchLabel()
        let routed = InlineThrowRerouting.rerouteUnprotectedThrows(
            in: lambdaExpansion.instructions,
            callerThrownResult: routedSlot,
            labels: &labels,
            dispatchLabel: dispatchLabel
        )
        let paths = lambdaExpansion.callPaths
        let aliasPaths = lambdaExpansion.callExternalLoopAliasPaths
        var callIndex = 0
        for instruction in routed.instructions {
            if case .call = instruction {
                callAncestries[lowered.instructions.count] = paths[callIndex]
                callExternalLoopAliases[lowered.instructions.count] = aliasPaths[callIndex]
                callIndex += 1
            }
            lowered.append(instruction)
        }
        if let label = routed.throwDispatchLabel {
            lowered.append(.label(label))
        }
    }
}

extension InlineExprCloning {
    static func cloneControlFlowInstruction(
        _ instruction: KIRInstruction,
        aliases: [KIRExprID: KIRExprID],
        labelRemap: [Int32: Int32]
    ) -> KIRInstruction {
        switch instruction {
        case .nop, .beginFinallyGuard, .endFinallyGuard, .beginFinallyCleanup, .endFinallyCleanup,
             .endNonLocalReturnScope:
            return instruction

        case let .label(id):
            return .label(labelRemap[id] ?? id)

        case let .jump(target):
            let remappedTarget: Int32
            if let externalTarget = KIRExternalLoopJump.label(for: target) {
                remappedTarget = KIRExternalLoopJump.marker(for: labelRemap[externalTarget] ?? externalTarget)
            } else {
                remappedTarget = labelRemap[target] ?? target
            }
            return .jump(remappedTarget)

        case let .jumpIfEqual(lhs, rhs, target):
            return .jumpIfEqual(
                lhs: InlineExprAliasing.resolveAlias(of: lhs, aliases: aliases),
                rhs: InlineExprAliasing.resolveAlias(of: rhs, aliases: aliases),
                target: labelRemap[target] ?? target
            )

        case let .jumpIfNotNull(value, target):
            return .jumpIfNotNull(
                value: InlineExprAliasing.resolveAlias(of: value, aliases: aliases),
                target: labelRemap[target] ?? target
            )

        case .beginBlock, .endBlock, .returnUnit, .returnValue, .returnIfEqual, .constValue,
             .binary, .unary, .nullAssert, .call, .virtualCall, .copy, .storeGlobal, .loadGlobal,
             .rethrow, .nonLocalReturn, .resumeNonLocalReturn, .beginNonLocalReturnScope:
            preconditionFailure("Expected an inline control-flow instruction")
        }
    }
}
