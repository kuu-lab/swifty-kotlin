
extension CoroutineLoweringPass {
    func rewriteCoroutineBuilderBuildCall(
        call: CallRewriteInput,
        symbolByExprRaw: [Int32: SymbolID],
        using rewrite: SuspendRewriteContext
    ) -> KIRInstruction? {
        let replacementCallee: InternedString
        if call.callee == rewrite.sequenceBuilderBuildCallee {
            replacementCallee = rewrite.sequenceBuilderBuildCoroCallee
        } else if call.callee == rewrite.iteratorBuilderBuildCallee {
            replacementCallee = rewrite.iteratorBuilderBuildCoroCallee
        } else {
            return nil
        }

        guard let callableExpr = call.arguments.first,
              let referencedSymbol = symbolReference(
                  for: callableExpr,
                  module: rewrite.module,
                  propagatedSymbols: symbolByExprRaw
              ),
              let loweredTarget = rewrite.loweredBySymbol[referencedSymbol]
        else {
            return nil
        }

        // The callable owns the captures, evaluation order and continuation ID.
        // A single distinct inner target can still be invoked more than once.
        if replacementCallee == rewrite.sequenceBuilderBuildCoroCallee,
           let producerFunction = rewrite.module.arena.function(for: loweredTarget.symbol)
        {
            if loweredFunctionContainsCallee(
                producerFunction,
                callee: rewrite.ctx.interner.intern("kk_coroutine_continuation_new")
            ),
               !loweredFunctionContainsCallee(
                   producerFunction,
                   callee: rewrite.directSuspendCallCallee
               )
            {
                return nil
            }
            if loweredFunctionContainsCalleeNamedLike(
                producerFunction,
                interner: rewrite.ctx.interner,
                isMatch: { name in
                    name.hasPrefix("kk_lambda_") || name.hasPrefix("kk_suspend_kk_lambda_")
                }
            ) {
                return nil
            }
            if loweredFunctionContainsCallee(
                producerFunction,
                callee: rewrite.sequenceBuilderYieldCallee
            ),
               loweredFunctionContainsCallee(
                   producerFunction,
                   callee: rewrite.sequenceBuilderYieldAllCallee
               )
            {
                return nil
            }
            if loweredFunctionContainsCallee(
                producerFunction,
                callee: rewrite.sequenceBuilderYieldAllCallee
            ),
               !loweredFunctionContainsYieldAllOfSequence(
                   producerFunction,
                   using: rewrite
               )
            {
                return nil
            }
        }

        let chosenEntryPoint: SymbolID
        if replacementCallee == rewrite.sequenceBuilderBuildCoroCallee,
           let sequenceEntryPoint = rewrite.sequenceBuilderThunkByOriginalSymbol[referencedSymbol]?.symbol
        {
            chosenEntryPoint = sequenceEntryPoint
        } else {
            chosenEntryPoint = entryPointSymbol(
                for: referencedSymbol,
                loweredTarget: loweredTarget,
                hasLauncherArg: true,
                using: rewrite
            )
        }
        let entryPointExpr = rewrite.module.arena.appendExpr(
            .symbolRef(chosenEntryPoint),
            type: rewrite.intType
        )
        let functionIDExpr = rewrite.module.arena.appendExpr(
            .intLiteral(Int64(loweredTarget.symbol.rawValue)),
            type: rewrite.intType
        )
        let closureRawExpr: KIRExprID
        if call.arguments.count >= 2 {
            closureRawExpr = call.arguments[1]
        } else {
            closureRawExpr = rewrite.module.arena.appendExpr(
                .intLiteral(0),
                type: rewrite.intType
            )
        }

        return .call(
            callee: replacementCallee,
            arguments: [entryPointExpr, functionIDExpr, closureRawExpr],
            result: call.result,
            canThrow: call.canThrow,
            thrownResult: call.thrownResult,
            isSuperCall: call.isSuperCall
        )
    }

    private func loweredFunctionContainsYieldAllOfSequence(
        _ function: KIRFunction,
        using rewrite: SuspendRewriteContext
    ) -> Bool {
        guard let sequenceClassSymbol = rewrite.sequenceClassSymbol,
              let types = rewrite.ctx.sema?.types
        else {
            return false
        }
        for instruction in function.body {
            let callSymbol: SymbolID?
            let instructionCallee: InternedString
            switch instruction {
            case let .call(sym, callee, _, _, _, _, _, _):
                callSymbol = sym
                instructionCallee = callee
            case let .virtualCall(sym, callee, _, _, _, _, _, _):
                callSymbol = sym
                instructionCallee = callee
            default:
                continue
            }
            guard instructionCallee == rewrite.sequenceBuilderYieldAllCallee,
                  let callSymbol,
                  let calleeFunction = rewrite.module.arena.function(for: callSymbol),
                  let firstParamType = calleeFunction.params.first?.type
            else {
                continue
            }
            let normalizedType = types.makeNonNullable(firstParamType)
            if case let .classType(classType) = types.kind(of: normalizedType),
               classType.classSymbol == sequenceClassSymbol {
                return true
            }
        }
        return false
    }

    private func loweredFunctionContainsCallee(
        _ function: KIRFunction,
        callee: InternedString
    ) -> Bool {
        loweredFunctionCalls(function) { $0 == callee }
    }

    private func loweredFunctionContainsCalleeNamedLike(
        _ function: KIRFunction,
        interner: StringInterner,
        isMatch: (String) -> Bool
    ) -> Bool {
        loweredFunctionCalls(function) { isMatch(interner.resolve($0)) }
    }

    private func loweredFunctionCalls(
        _ function: KIRFunction,
        where matches: (InternedString) -> Bool
    ) -> Bool {
        function.body.contains { instruction in
            switch instruction {
            case let .call(_, callee, _, _, _, _, _, _),
                 let .virtualCall(_, callee, _, _, _, _, _, _):
                return matches(callee)
            default:
                return false
            }
        }
    }

    func rewriteDeepRecursiveFunctionNewCall(
        call: CallRewriteInput,
        symbolByExprRaw: [Int32: SymbolID],
        using rewrite: SuspendRewriteContext
    ) -> KIRInstruction? {
        let newCallee = rewrite.ctx.interner.intern("__kk_deep_recursive_function_new")
        guard call.callee == newCallee else {
            return nil
        }

        var lambdaIndex: Int?
        var referencedSymbol: SymbolID?
        var loweredTarget: LoweredSuspendFunction?
        for (index, argument) in call.arguments.enumerated() {
            guard let symbol = symbolReference(
                for: argument,
                module: rewrite.module,
                propagatedSymbols: symbolByExprRaw
            ),
            let lowered = rewrite.loweredBySymbol[symbol]
            else {
                continue
            }
            (lambdaIndex, referencedSymbol, loweredTarget) = (index, symbol, lowered)
            break
        }
        guard let lambdaIndex, let referencedSymbol, let loweredTarget else {
            return nil
        }

        let chosenEntryPoint = entryPointSymbol(
            for: referencedSymbol,
            loweredTarget: loweredTarget,
            hasLauncherArg: true,
            using: rewrite
        )
        let entryPointExpr = rewrite.module.arena.appendExpr(
            .symbolRef(chosenEntryPoint),
            type: rewrite.intType
        )
        let functionIDExpr = rewrite.module.arena.appendExpr(
            .intLiteral(Int64(loweredTarget.symbol.rawValue)),
            type: rewrite.intType
        )
        let closureRawExpr = deepRecursiveClosureRaw(
            call: call,
            lambdaIndex: lambdaIndex,
            referencedSymbol: referencedSymbol,
            symbolByExprRaw: symbolByExprRaw,
            using: rewrite
        )
        let launcherArgCount = rewrite.suspendFunctionArityBySymbol[referencedSymbol] ?? 2
        let launcherArgCountExpr = rewrite.module.arena.appendExpr(
            .intLiteral(Int64(launcherArgCount)),
            type: rewrite.intType
        )

        return .call(
            callee: newCallee,
            arguments: [entryPointExpr, functionIDExpr, closureRawExpr, launcherArgCountExpr],
            result: call.result,
            canThrow: call.canThrow,
            thrownResult: call.thrownResult,
            isSuperCall: call.isSuperCall
        )
    }

    private func deepRecursiveClosureRaw(
        call: CallRewriteInput,
        lambdaIndex: Int,
        referencedSymbol: SymbolID,
        symbolByExprRaw: [Int32: SymbolID],
        using rewrite: SuspendRewriteContext
    ) -> KIRExprID {
        if let candidate = call.arguments.dropFirst(lambdaIndex + 1).first {
            let isLoweredLambda = symbolReference(
                for: candidate,
                module: rewrite.module,
                propagatedSymbols: symbolByExprRaw
            ).map { rewrite.loweredBySymbol[$0] != nil } ?? false
            if !isLoweredLambda {
                return candidate
            }
        }
        if let first = rewrite.module.arena.lambdaCaptureArgsBySymbol[referencedSymbol]?.first {
            return first
        }
        return rewrite.module.arena.appendExpr(
            .intLiteral(0),
            type: rewrite.intType
        )
    }
}
