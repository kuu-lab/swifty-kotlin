extension CallTypeChecker {
    private struct NestedClassifierCompanionInvokeTarget {
        let companionSymbol: SymbolID
        let receiverType: TypeID
        let candidates: [SymbolID]
        let action: UInt64
        let visibilityDiagnosticCandidate: SemanticSymbol?
    }

    func inferQualifiedNestedClassifierCompanionInvoke(
        _ request: MemberCallInferenceRequest,
        classifierSymbol: SymbolID,
        argTypes: [TypeID],
        locals: inout LocalBindings
    ) -> TypeID? {

        guard request.ast.arena.isExplicitCall(request.id),
              let target = nestedClassifierCompanionInvokeTarget(
                  classifierSymbol: classifierSymbol,
                  ctx: request.ctx
              )
        else {
            return nil
        }

        if target.action == LeanParser.nestedClassifierCompanionInvokeActionVisibilityError {
            guard let firstInvisible = target.visibilityDiagnosticCandidate else {
                preconditionFailure("Lean nested-classifier invoke planning returned no visibility diagnostic candidate")
            }
            driver.helpers.emitVisibilityError(
                for: firstInvisible,
                name: request.interner.resolve(request.calleeName),
                range: request.range,
                diagnostics: request.sema.diagnostics
            )
            return driver.helpers.bindAndReturnErrorType(request.id, sema: request.sema)
        }
        if target.action == LeanParser.nestedClassifierCompanionInvokeActionEmptyAfterVisibility {
            return nil
        }
        guard target.action == LeanParser.nestedClassifierCompanionInvokeActionProceed else {
            preconditionFailure("Lean nested-classifier invoke planning returned an invalid action")
        }
        let candidates = target.candidates

        var preInferredNonLambdaArgTypes: [Int: TypeID] = [:]
        for (index, argument) in request.args.enumerated() {
            switch request.ast.arena.expr(argument.expr) {
            case .lambdaLiteral, .callableRef:
                continue
            case .blockExpr where request.ast.arena.isAnonymousFunction(argument.expr):
                continue
            default:
                preInferredNonLambdaArgTypes[index] = argTypes[index]
            }
        }

        var expectedTypeOverrides: [Int: TypeID] = [:]
        var lambdaContextOverrides: [Int: TypeInferenceContext] = [:]
        let expectedTypeHintIndices = prepareCallExprArgumentContexts(
            args: request.args,
            callRange: request.range,
            ctx: request.ctx,
            expectedType: request.expectedType,
            explicitTypeArgs: request.explicitTypeArgs,
            calleeName: request.calleeName,
            candidates: candidates,
            locals: locals,
            withContextExpectedLambdaType: nil,
            receiverType: target.receiverType,
            expectedTypeOverrides: &expectedTypeOverrides,
            lambdaContextOverrides: &lambdaContextOverrides
        )
        let preparedArgs = prepareCallArguments(
            args: request.args,
            callRange: request.range,
            candidates: candidates,
            preInferredNonLambdaArgTypes: preInferredNonLambdaArgTypes,
            expectedTypeOverrides: expectedTypeOverrides,
            expectedTypeHintIndices: expectedTypeHintIndices,
            contextualCallResultType: request.ctx.isCallResultDiscarded && request.ctx.isUnitCoercionContext
                ? request.sema.types.unitType : request.expectedType,
            explicitTypeArgs: request.explicitTypeArgs,
            receiverType: target.receiverType,
            boundObjectDispatchReceiverCandidates: Set(candidates),
            lambdaContextOverrides: lambdaContextOverrides,
            ctx: request.ctx,
            locals: &locals
        )
        let resolved = resolveCallRespectingLambdaReturnType(
            candidates: candidates,
            args: request.args,
            argTypes: preparedArgs.argTypes,
            range: request.range,
            calleeName: request.calleeName,
            explicitTypeArgs: request.explicitTypeArgs,
            expectedType: request.expectedType,
            implicitReceiverType: nil,
            additionalDispatchReceiverTypes: [target.receiverType],
            additionalBoundObjectDispatchReceiverCandidates: Set(candidates),
            lambdaLiteralIndices: preparedArgs.lambdaLiteralIndices,
            inputOnlyLambdaIndices: preparedArgs.inputOnlyLambdaIndices,
            blockedLambdaRefinement: preparedArgs.blockedLambdaRefinement,
            hasUnresolvableImplicitLambdaParameter: preparedArgs.hasUnresolvableImplicitLambdaParameter,
            ctx: request.ctx
        )
        if let diagnostic = resolved.diagnostic {
            request.sema.diagnostics.emit(diagnostic)
            return driver.helpers.bindAndReturnErrorType(request.id, sema: request.sema)
        }
        guard let chosen = resolved.chosenCallee else {
            return nil
        }

        contextualizeResolvedIntegerArguments(args: request.args, resolved: resolved, ctx: request.ctx, locals: &locals)
        let contextParameterReceiverSymbols = contextParameterReceiverSymbols(
            for: chosen,
            substitution: resolved.substitutedTypeArguments,
            ctx: request.ctx
        )
        let resultType = bindCallAndResolveReturnType(
            request.id,
            chosen: chosen,
            resolved: resolved,
            sema: request.sema,
            dispatchReceiverSymbol: target.companionSymbol,
            contextParameterReceiverSymbols: contextParameterReceiverSymbols
        )
        request.sema.bindings.bindIdentifier(request.id, symbol: chosen)
        request.sema.bindings.bindIdentifier(request.receiverID, symbol: target.companionSymbol)
        request.sema.bindings.bindExprType(request.receiverID, type: target.receiverType)
        request.sema.bindings.markInvokeOperatorCall(request.id)
        applyContractEffects(id: request.id, chosen: chosen, args: request.args, ctx: request.ctx, locals: &locals)
        driver.helpers.checkDeprecation(
            for: chosen,
            sema: request.sema,
            interner: request.interner,
            range: request.range,
            diagnostics: request.sema.diagnostics
        )
        driver.helpers.checkOptIn(
            for: chosen,
            ctx: request.ctx,
            range: request.range,
            diagnostics: request.sema.diagnostics
        )
        request.sema.bindings.bindExprType(request.id, type: resultType)
        return resultType
    }

    private func nestedClassifierCompanionInvokeTarget(
        classifierSymbol: SymbolID,
        ctx: TypeInferenceContext
    ) -> NestedClassifierCompanionInvokeTarget? {
        let sema = ctx.sema
        let invokeName = ctx.interner.intern("invoke")
        // The old implementation evaluated these three owner queries while
        // building its receiver array. Keep that part eager, and let Lean own
        // the object → companion-block → companion ordering. Candidate lookup
        // below remains lazy and stops at the first operator-bearing slot.
        let objectSelfSymbol = sema.symbols.symbol(classifierSymbol)?.kind == .object ? classifierSymbol : nil
        let companionBlockSymbol = sema.symbols.companionBlockObjectSymbol(
            for: classifierSymbol,
            interner: ctx.interner
        )
        let companionSymbol = sema.symbols.companionObjectSymbol(for: classifierSymbol)
        guard let orderedSlots = LeanParser.nestedClassifierCompanionInvokeSlots(
            objectSelfPresent: objectSelfSymbol != nil,
            companionBlockPresent: companionBlockSymbol != nil,
            companionPresent: companionSymbol != nil
        ) else {
            preconditionFailure("Lean nested-classifier invoke slot planning did not return a valid result")
        }

        func receiverSymbol(for slot: UInt64) -> SymbolID? {
            switch slot {
            case 0:
                return objectSelfSymbol
            case 1:
                return companionBlockSymbol
            case 2:
                return companionSymbol
            default:
                return nil
            }
        }

        func element<T>(at index: UInt64, in values: [T]) -> T? {
            guard let index = Int(exactly: index), values.indices.contains(index) else {
                return nil
            }
            return values[index]
        }

        for slot in orderedSlots {
            guard let receiverSymbol = receiverSymbol(for: slot) else {
                preconditionFailure("Lean nested-classifier invoke planning returned an invalid receiver slot")
            }
            let receiverType = sema.symbols.propertyType(for: receiverSymbol)
                ?? sema.types.make(.classType(ClassType(
                    classSymbol: receiverSymbol,
                    args: [],
                    nullability: .nonNull
                )))
            let invokeCandidates = driver.helpers.collectMemberFunctionCandidates(
                named: invokeName,
                receiverType: receiverType,
                sema: sema,
                interner: ctx.interner
            )
            let operatorFlags = invokeCandidates.map { candidate in
                sema.symbols.symbol(candidate)?.flags.contains(.operatorFunction) == true
            }
            guard let operatorIndexes = LeanParser.nestedClassifierCompanionInvokeOperatorIndices(
                isOperator: operatorFlags
            ) else {
                preconditionFailure("Lean nested-classifier invoke operator selection did not return a valid result")
            }
            guard !operatorIndexes.isEmpty else { continue }
            let operatorCandidates: [SymbolID] = operatorIndexes.map { index in
                guard let candidate = element(at: index, in: invokeCandidates) else {
                    preconditionFailure("Lean nested-classifier invoke planning returned an invalid candidate index")
                }
                return candidate
            }

            let (visibleIDs, invisibleSymbols) = ctx.filterByVisibility(operatorCandidates)
            let visibleIDSet = Set(visibleIDs)
            var invisibleSymbolsByID: [SymbolID: SemanticSymbol] = [:]
            for symbol in invisibleSymbols {
                invisibleSymbolsByID[symbol.id] = symbol
            }
            let statuses = operatorCandidates.map { candidate in
                if visibleIDSet.contains(candidate) {
                    return LeanParser.nestedClassifierCompanionInvokeStatusVisible
                }
                if invisibleSymbolsByID[candidate] != nil {
                    return LeanParser.nestedClassifierCompanionInvokeStatusInvisible
                }
                return LeanParser.nestedClassifierCompanionInvokeStatusDropped
            }
            guard let visibilityPlan = LeanParser.nestedClassifierCompanionInvokeVisibilityPlan(
                statuses: statuses
            ) else {
                preconditionFailure("Lean nested-classifier invoke visibility planning did not return a valid result")
            }
            let visibleCandidates: [SymbolID] = visibilityPlan.visibleIndices.map { index in
                guard let candidate = element(at: index, in: operatorCandidates) else {
                    preconditionFailure("Lean nested-classifier invoke visibility planning returned an invalid visible index")
                }
                return candidate
            }
            let visibilityDiagnosticCandidate: SemanticSymbol?
            if visibilityPlan.firstInvisibleIndex == UInt64(operatorCandidates.count) {
                visibilityDiagnosticCandidate = nil
            } else {
                guard let candidate = element(at: visibilityPlan.firstInvisibleIndex, in: operatorCandidates) else {
                    preconditionFailure("Lean nested-classifier invoke visibility planning returned an invalid diagnostic index")
                }
                visibilityDiagnosticCandidate = invisibleSymbolsByID[candidate]
            }

            return NestedClassifierCompanionInvokeTarget(
                companionSymbol: receiverSymbol,
                receiverType: receiverType,
                candidates: visibleCandidates,
                action: visibilityPlan.action,
                visibilityDiagnosticCandidate: visibilityDiagnosticCandidate
            )
        }
        return nil
    }
}
