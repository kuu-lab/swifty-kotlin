extension LocalDeclTypeChecker {
    func resolveIndexedGet(
        candidates: [SymbolID], call: CallExpr, receiverType: TypeID,
        expectedType: TypeID?, ctx: TypeInferenceContext
    ) -> ResolvedCall {
        let hasUninferredGetReturn = candidates.contains { candidate in
            driver.inferredReturnFunctions[candidate] != nil
                && !driver.checkedInferredReturnFunctions.contains(candidate)
                && !driver.checkingInferredReturnFunctions.contains(candidate)
        }
        if hasUninferredGetReturn {
            let inputSelection = ctx.resolver.resolveCall(
                candidates: candidates,
                call: call,
                expectedType: nil,
                implicitReceiverType: receiverType,
                ctx: ctx.sema
            )
            if inputSelection.diagnostic == nil,
               let chosen = inputSelection.chosenCallee
            {
                driver.inferFunctionReturnTypesIfNeeded(for: [chosen])
            }
        }
        return ctx.resolver.resolveCall(
            candidates: candidates,
            call: call,
            expectedType: expectedType,
            implicitReceiverType: receiverType,
            ctx: ctx.sema
        )
    }

    func bindIndexedGet(
        _ id: ExprID, chosen: SymbolID, signature: FunctionSignature, resolved: ResolvedCall,
        receiverType: TypeID, name: InternedString, ctx: TypeInferenceContext
    ) -> TypeID {
        let sema = ctx.sema
        var mergedSubstitution = resolved.substitutedTypeArguments
        if let varianceResult = sema.types.buildVarianceProjectionSubstitutions(
            receiverType: receiverType,
            signature: signature,
            symbols: sema.symbols
        ) {
            mergedSubstitution.merge(varianceResult.covariantSubstitution) { _, projected in projected }
        }
        sema.bindings.bindCall(id, binding: CallBinding(
            chosenCallee: chosen,
            substitutedTypeArguments: mergedSubstitution
                .sorted(by: { $0.key.rawValue < $1.key.rawValue }).map { _, value in value },
            parameterMapping: resolved.parameterMapping,
            dispatchReceiverSymbol: indexedOperatorDispatchReceiverSymbol(
                for: chosen, named: name, ctx: ctx
            )
        ))
        sema.bindings.bindCallableTarget(id, target: .symbol(chosen))
        let typeVarBySymbol = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
        return sema.types.substituteTypeParameters(
            in: signature.returnType,
            substitution: mergedSubstitution,
            typeVarBySymbol: typeVarBySymbol
        )
    }

    func indexedOperatorMemberCandidates(
        named name: InternedString,
        receiverExpr: ExprID,
        receiverType: TypeID,
        ctx: TypeInferenceContext
    ) -> (receiverType: TypeID, candidates: [SymbolID], allMembers: [SymbolID]) {
        let sema = ctx.sema
        let interner = ctx.interner
        func visibleOperators(_ members: [SymbolID]) -> [SymbolID] {
            ctx.filterByVisibility(members).visible.filter {
                ctx.cachedSymbol($0)?.flags.contains(.operatorFunction) == true
            }
        }
        guard let ownerNominal = driver.helpers.classNameReceiverNominalSymbol(
            forReceiverExpr: receiverExpr, ctx: ctx
        ) else {
            let members = driver.helpers.collectMemberFunctionCandidates(
                named: name, receiverType: receiverType, sema: sema, interner: interner
            )
            return (receiverType, visibleOperators(members), members)
        }
        var allMembers: [SymbolID] = []
        var candidates: [SymbolID] = []
        var selectedScopeType: TypeID?
        for scopeType in driver.helpers.companionScopeProbeTypes(for: ownerNominal, ctx: ctx) {
            let scopeMembers = driver.helpers.collectMemberFunctionCandidates(
                named: name, receiverType: scopeType, sema: sema, interner: interner
            )
            allMembers.append(contentsOf: scopeMembers)
            let operators = visibleOperators(scopeMembers)
            if selectedScopeType == nil, !operators.isEmpty {
                selectedScopeType = scopeType
                candidates = operators
            }
        }
        guard let selectedScopeType else {
            return (receiverType, [], allMembers)
        }
        sema.bindings.bindExprType(receiverExpr, type: selectedScopeType)
        return (selectedScopeType, candidates, allMembers)
    }

    func collectIndexedOperatorExtensionCandidates(
        named name: InternedString,
        receiverType: TypeID,
        call: CallExpr? = nil,
        locals: LocalBindings,
        ctx: TypeInferenceContext
    ) -> [SymbolID] {
        let sema = ctx.sema
        let nonNullReceiver = sema.types.makeNonNullable(receiverType)
        func matches(_ candidate: SymbolID) -> Bool {
            guard let symbol = ctx.cachedSymbol(candidate),
                  symbol.kind == .function,
                  symbol.flags.contains(.operatorFunction),
                  let signature = sema.symbols.functionSignature(for: candidate),
                  let declaredReceiver = signature.receiverType,
                  driver.helpers.declaresExtensionReceiver(candidate, sema: sema, interner: ctx.interner),
                  !isHiddenByDeprecationOrVersionAnnotation(candidate, symbols: sema.symbols),
                  ctx.visibilityChecker.isAccessible(
                      symbol, fromFile: ctx.currentFileID, enclosingClass: ctx.enclosingClassSymbol
                  ),
                  !(symbol.flags.contains(.expectDeclaration) && sema.symbols.actualSymbol(for: candidate) != nil),
                  driver.callChecker.extensionSyntheticFallbackReceiverMatches(
                      callSiteReceiver: nonNullReceiver, declaredReceiver: declaredReceiver, sema: sema
                  )
            else { return false }
            guard let call else { return true }
            return !ctx.resolver.probeCall(
                candidates: [candidate], call: call, expectedType: nil,
                implicitReceiverType: receiverType, ctx: sema
            ).viableCandidates.isEmpty
        }

        let localCandidates = driver.exprChecker.collectLocalOperatorExtensionCandidates(
            names: [name], receiverType: receiverType, call: call, locals: locals, ctx: ctx
        )
        if !localCandidates.isEmpty { return localCandidates }

        let memberExtensionCandidates = collectIndexedOperatorMemberExtensionCandidates(
            named: name, receiverType: receiverType, call: call, ctx: ctx
        )
        if !memberExtensionCandidates.isEmpty { return memberExtensionCandidates }

        let scoped = ctx.scope.lookup(name, matching: matches)
        if !scoped.isEmpty { return scoped }

        let synthetic = sema.symbols.lookupByShortName(name).filter { candidate in
            guard let symbol = ctx.cachedSymbol(candidate),
                  symbol.flags.contains(.synthetic),
                  !symbol.flags.contains(.importedLibrary)
            else { return false }
            if let parent = sema.symbols.parentSymbol(for: candidate),
               sema.symbols.symbol(parent)?.kind == .property
            {
                return false
            }
            return matches(candidate)
        }
        if !synthetic.isEmpty { return synthetic }

        return driver.callChecker.collectBundledStdlibExtensionCandidates(
            named: name, receiverType: receiverType, requireOperator: true,
            sourceFile: ctx.currentASTFile, sema: sema, interner: ctx.interner
        ).filter(matches)
    }

    func collectIndexedOperatorMemberExtensionCandidates(
        named name: InternedString,
        receiverType: TypeID,
        call: CallExpr? = nil,
        ctx: TypeInferenceContext
    ) -> [SymbolID] {
        let sema = ctx.sema
        let nonNullReceiver = sema.types.makeNonNullable(receiverType)

        func matches(_ candidate: SymbolID) -> Bool {
            guard let symbol = ctx.cachedSymbol(candidate),
                  symbol.kind == .function,
                  symbol.flags.contains(.operatorFunction),
                  sema.symbols.memberExtensionOwnerSymbol(for: candidate) != nil,
                  let signature = sema.symbols.functionSignature(for: candidate),
                  let declaredReceiver = signature.receiverType,
                  driver.helpers.declaresExtensionReceiver(candidate, sema: sema, interner: ctx.interner),
                  !isHiddenByDeprecationOrVersionAnnotation(candidate, symbols: sema.symbols),
                  ctx.visibilityChecker.isAccessible(
                      symbol, fromFile: ctx.currentFileID, enclosingClass: ctx.enclosingClassSymbol
                  ),
                  !(symbol.flags.contains(.expectDeclaration) && sema.symbols.actualSymbol(for: candidate) != nil),
                  driver.callChecker.extensionSyntheticFallbackReceiverMatches(
                      callSiteReceiver: nonNullReceiver, declaredReceiver: declaredReceiver, sema: sema
                  ),
                  !ctx.isCandidateBlockedByDslMarker(candidate)
            else {
                return false
            }

            guard let call else { return true }
            return !ctx.resolver.probeCall(
                candidates: [candidate], call: call, expectedType: nil,
                implicitReceiverType: receiverType, ctx: sema
            ).viableCandidates.isEmpty
        }

        for dispatchReceiver in ctx.implicitReceiverMemberLookupEntries() {
            let candidates = driver.helpers.collectMemberFunctionCandidates(
                named: name, receiverType: dispatchReceiver.type, sema: sema, interner: ctx.interner
            ).filter(matches)
            guard !candidates.isEmpty else { continue }
            if let call {
                let viable = ctx.resolver.probeCall(
                    candidates: candidates, call: call, expectedType: nil,
                    implicitReceiverType: receiverType, ctx: sema
                ).viableCandidates.map(\.symbol)
                if !viable.isEmpty { return viable }
            } else {
                return candidates
            }
        }
        return []
    }

    func indexedOperatorDispatchReceiverSymbol(
        for candidate: SymbolID,
        named name: InternedString,
        ctx: TypeInferenceContext
    ) -> SymbolID? {
        guard ctx.sema.symbols.memberExtensionOwnerSymbol(for: candidate) != nil else { return nil }
        return ctx.implicitReceiverMemberLookupEntries().first { entry in
            driver.helpers.collectMemberFunctionCandidates(
                named: name, receiverType: entry.type, sema: ctx.sema, interner: ctx.interner
            ).contains(candidate)
        }?.symbol
    }
}
