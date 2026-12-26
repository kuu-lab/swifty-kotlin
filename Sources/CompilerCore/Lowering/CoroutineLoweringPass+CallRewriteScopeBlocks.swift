
extension CoroutineLoweringPass {
    func rewriteWithContextCall(
        call: CallRewriteInput,
        symbolByExprRaw: [Int32: SymbolID],
        functionValueInfoByExprRaw: [Int32: KIRCallableValueInfo],
        using rewrite: SuspendRewriteContext
    ) -> [KIRInstruction]? {
        guard call.callee == rewrite.withContextCallee else { return nil }
        // A user member or extension can have this name and a suspend
        // callback as its argument; its receiver is not a dispatcher.
        if hasRealDeclaration(call.symbol, in: rewrite.ctx),
           let selected = call.symbol,
           let sema = rewrite.ctx.sema,
           let info = sema.symbols.symbol(selected),
           info.fqName != ["kotlinx", "coroutines", "withContext"].map(rewrite.ctx.interner.intern)
        {
            return nil
        }
        guard call.arguments.count >= 2,
              let referencedSymbol = symbolReference(
                  for: call.arguments[1],
                  module: rewrite.module,
                  propagatedSymbols: symbolByExprRaw
              ) ?? functionValueInfoByExprRaw[call.arguments[1].rawValue]?.symbol,
              let loweredTarget = rewrite.loweredBySymbol[referencedSymbol]
        else {
            return nil
        }

        let dispatcherExpr = call.arguments[0]
        let extraArgs = blockLauncherArguments(
            for: call,
            referencedSymbol: referencedSymbol,
            functionValueInfoByExprRaw: functionValueInfoByExprRaw,
            using: rewrite
        )
        let targetArity = rewrite.suspendFunctionArityBySymbol[referencedSymbol] ?? 0
        guard extraArgs.count == targetArity else {
            rewrite.ctx.diagnostics.error(
                "KSWIFTK-CORO-0004",
                "withContext block capture arity mismatch.",
                range: nil
            )
            return [call.instruction]
        }

        let entryTarget: LoweredSuspendFunction
        var rewritten: [KIRInstruction] = []
        let continuationFunctionID = rewrite.module.arena.appendTemporary(type: rewrite.intType
        )
        let continuationExpr = rewrite.module.arena.appendTemporary(type: rewrite.continuationTypeByLoweredSymbol[loweredTarget.symbol] ?? rewrite.anyType
        )

        if extraArgs.isEmpty {
            entryTarget = loweredTarget
        } else {
            guard let thunk = rewrite.launcherThunkByOriginalSymbol[referencedSymbol] else {
                return [call.instruction]
            }
            entryTarget = thunk
        }

        rewritten.append(.constValue(
            result: continuationFunctionID,
            value: .intLiteral(Int64(loweredTarget.symbol.rawValue))
        ))
        rewritten.append(.call(callee: rewrite.continuationFactory, arguments: [continuationFunctionID], result: continuationExpr, canThrow: false))

        for (index, argExpr) in extraArgs.enumerated() {
            let slotExpr = rewrite.module.arena.appendExpr(
                .intLiteral(Int64(index)),
                type: rewrite.intType
            )
            rewritten.append(.call(
                callee: rewrite.launcherArgSetCallee,
                arguments: [continuationExpr, slotExpr, argExpr],
                result: nil,
                canThrow: false
            ))
        }

        let entryPointExpr = rewrite.module.arena.appendExpr(
            .symbolRef(entryTarget.symbol),
            type: rewrite.intType
        )
        rewritten.append(.call(
            callee: rewrite.runtimeWithContextCallee,
            arguments: [dispatcherExpr, entryPointExpr, continuationExpr],
            result: call.result,
            canThrow: call.canThrow,
            thrownResult: call.thrownResult
        ))
        return rewritten
    }

    func rewriteWithTimeoutCall(
        call: CallRewriteInput,
        symbolByExprRaw: [Int32: SymbolID],
        functionValueInfoByExprRaw: [Int32: KIRCallableValueInfo],
        using rewrite: SuspendRewriteContext
    ) -> [KIRInstruction]? {
        let calleeName = rewrite.ctx.interner.resolve(call.callee)
        let runtimeCallee: InternedString
        if calleeName == "withTimeoutOrNull"
            || calleeName.hasPrefix("withTimeoutOrNull_")
            || calleeName.hasPrefix("kk_fn_withTimeoutOrNull_")
            || calleeName.hasPrefix("kk_suspend_withTimeoutOrNull")
            || call.callee == rewrite.runtimeWithTimeoutOrNullCallee
        {
            runtimeCallee = rewrite.runtimeWithTimeoutOrNullCallee
        } else if calleeName == "withTimeout"
            || calleeName.hasPrefix("withTimeout_")
            || calleeName.hasPrefix("kk_fn_withTimeout_")
            || calleeName.hasPrefix("kk_suspend_withTimeout")
            || call.callee == rewrite.runtimeWithTimeoutCallee
        {
            runtimeCallee = rewrite.runtimeWithTimeoutCallee
        } else {
            return nil
        }

        // Mangled names are compatibility markers, not declaration
        // identities. Keep real selected non-coroutine functions ordinary.
        if call.callee != rewrite.runtimeWithTimeoutCallee,
           call.callee != rewrite.runtimeWithTimeoutOrNullCallee,
           let selected = call.symbol,
           let sema = rewrite.ctx.sema,
           let selectedInfo = sema.symbols.symbol(selected),
           sema.symbols.isSourceBackedSymbol(selected),
           !sema.symbols.isSyntheticStubSymbol(selected)
        {
            let expectedName = runtimeCallee == rewrite.runtimeWithTimeoutOrNullCallee
                ? "withTimeoutOrNull" : "withTimeout"
            guard selectedInfo.fqName
                == ["kotlinx", "coroutines", expectedName].map(rewrite.ctx.interner.intern)
            else { return nil }
        }

        guard call.arguments.count >= 2 else {
            return nil
        }

        var timeMillisExpr = call.arguments[0]
        var rewritten: [KIRInstruction] = []
        if let argType = rewrite.module.arena.exprType(timeMillisExpr) {
            let longType = rewrite.ctx.sema?.types.make(.primitive(.long, .nonNull))
            if argType != longType, argType != rewrite.intType {
                let millisExpr = rewrite.module.arena.appendTemporary(type: longType)
                rewritten.append(.call(
                    callee: rewrite.ctx.interner.intern("kk_duration_inWholeMilliseconds"),
                    arguments: [timeMillisExpr],
                    result: millisExpr,
                    canThrow: false,
                    isSuperCall: false
                ))
                timeMillisExpr = millisExpr
            }
        }

        let referencedSymbol = symbolReference(
            for: call.arguments[1],
            module: rewrite.module,
            propagatedSymbols: symbolByExprRaw
        )
        guard let referencedSymbol,
              let loweredTarget = rewrite.loweredBySymbol[referencedSymbol]
        else {
            return nil
        }
        let extraArgs = blockLauncherArguments(
            for: call,
            referencedSymbol: referencedSymbol,
            functionValueInfoByExprRaw: functionValueInfoByExprRaw,
            using: rewrite
        )
        let targetArity = rewrite.suspendFunctionArityBySymbol[referencedSymbol] ?? 0
        guard extraArgs.count == targetArity else {
            rewrite.ctx.diagnostics.error(
                "KSWIFTK-CORO-0005",
                "withTimeout block capture arity mismatch.",
                range: nil
            )
            return [call.instruction]
        }

        let entryTarget: LoweredSuspendFunction
        let continuationFunctionID = rewrite.module.arena.appendTemporary(type: rewrite.intType
        )
        let continuationExpr = rewrite.module.arena.appendTemporary(type: rewrite.continuationTypeByLoweredSymbol[loweredTarget.symbol] ?? rewrite.anyType
        )

        if extraArgs.isEmpty {
            entryTarget = loweredTarget
        } else {
            guard let thunk = rewrite.launcherThunkByOriginalSymbol[referencedSymbol] else {
                return [call.instruction]
            }
            entryTarget = thunk
        }

        rewritten.append(.constValue(
            result: continuationFunctionID,
            value: .intLiteral(Int64(loweredTarget.symbol.rawValue))
        ))
        rewritten.append(.call(callee: rewrite.continuationFactory, arguments: [continuationFunctionID], result: continuationExpr, canThrow: false))

        for (index, argExpr) in extraArgs.enumerated() {
            let slotExpr = rewrite.module.arena.appendExpr(
                .intLiteral(Int64(index)),
                type: rewrite.intType
            )
            rewritten.append(.call(
                callee: rewrite.launcherArgSetCallee,
                arguments: [continuationExpr, slotExpr, argExpr],
                result: nil,
                canThrow: false
            ))
        }

        let entryPointExpr = rewrite.module.arena.appendExpr(
            .symbolRef(entryTarget.symbol),
            type: rewrite.intType
        )
        rewritten.append(.call(
            callee: runtimeCallee,
            arguments: [timeMillisExpr, entryPointExpr, continuationExpr],
            result: call.result,
            canThrow: call.canThrow,
            thrownResult: call.thrownResult
        ))
        return rewritten
    }

    private func blockLauncherArguments(
        for call: CallRewriteInput,
        referencedSymbol: SymbolID,
        functionValueInfoByExprRaw: [Int32: KIRCallableValueInfo],
        using rewrite: SuspendRewriteContext
    ) -> [KIRExprID] {
        if call.arguments.count > 2 {
            return Array(call.arguments.dropFirst(2))
        }
        guard let callableInfo = rewrite.module.arena.callableValueInfo(for: call.arguments[1])
            ?? functionValueInfoByExprRaw[call.arguments[1].rawValue],
            callableInfo.symbol == referencedSymbol
        else { return [] }
        return callableInfo.captureArguments
    }
}
