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
        func matches(_ candidate: SymbolID, mode: LeanParser.IndexedExtensionMode) -> Bool {
            matchesIndexedOperatorExtension(
                candidate, mode: mode, receiverType: receiverType,
                nonNullReceiver: nonNullReceiver, call: call, ctx: ctx
            )
        }

        var candidates: [SymbolID] = []
        let found = LeanParser.indexedOperatorExtension(
            .tiers, diagnostics: sema.diagnostics, range: call?.range
        ) { tier in
            switch LeanParser.IndexedExtensionTier(rawValue: tier)! {
            case .local:
                candidates = driver.exprChecker.collectLocalOperatorExtensionCandidates(
                    names: [name], receiverType: receiverType, call: call, locals: locals, ctx: ctx
                )
            case .member:
                candidates = collectIndexedOperatorMemberExtensionCandidates(
                    named: name, receiverType: receiverType, call: call, ctx: ctx
                )
            case .scoped:
                candidates = ctx.scope.lookup(name, matching: { matches($0, mode: .ordinaryCandidate) })
            case .synthetic:
                candidates = sema.symbols.lookupByShortName(name).filter { matches($0, mode: .syntheticCandidate) }
            case .bundled:
                candidates = driver.callChecker.collectBundledStdlibExtensionCandidates(
                    named: name, receiverType: receiverType, requireOperator: true,
                    sourceFile: ctx.currentASTFile, sema: sema, interner: ctx.interner
                ).filter { matches($0, mode: .ordinaryCandidate) }
            }
            return !candidates.isEmpty
        }
        return found ? candidates : []
    }

    func collectIndexedOperatorMemberExtensionCandidates(
        named name: InternedString,
        receiverType: TypeID,
        call: CallExpr? = nil,
        ctx: TypeInferenceContext
    ) -> [SymbolID] {
        let sema = ctx.sema
        let dispatchReceivers = ctx.implicitReceiverMemberLookupEntries()
        guard !dispatchReceivers.isEmpty else { return [] }
        let nonNullReceiver = sema.types.makeNonNullable(receiverType)
        var candidates: [SymbolID] = []
        let found = LeanParser.indexedOperatorExtension(
            .memberGroups, argument: dispatchReceivers.count,
            diagnostics: sema.diagnostics, range: call?.range
        ) { index in
            candidates = driver.helpers.collectMemberFunctionCandidates(
                named: name, receiverType: dispatchReceivers[index].type, sema: sema, interner: ctx.interner
            ).filter { candidate in
                matchesIndexedOperatorExtension(
                    candidate, mode: .memberCandidate, receiverType: receiverType,
                    nonNullReceiver: nonNullReceiver, call: call, ctx: ctx
                )
            }
            if let call, !candidates.isEmpty {
                candidates = ctx.resolver.probeCall(
                    candidates: candidates, call: call, expectedType: nil,
                    implicitReceiverType: receiverType, ctx: sema
                ).viableCandidates.map(\.symbol)
            }
            return !candidates.isEmpty
        }
        return found ? candidates : []
    }

    private func matchesIndexedOperatorExtension(
        _ candidate: SymbolID,
        mode: LeanParser.IndexedExtensionMode,
        receiverType: TypeID,
        nonNullReceiver: TypeID,
        call: CallExpr?,
        ctx: TypeInferenceContext
    ) -> Bool {
        let sema = ctx.sema
        guard let symbol = ctx.cachedSymbol(candidate) else { return false }
        if mode == .syntheticCandidate, symbol.flags.contains(.requiresLexicalExtensionScope) { return false }
        var declaredReceiver: TypeID?
        return LeanParser.indexedOperatorExtension(
            mode, argument: call == nil ? 0 : 1, diagnostics: sema.diagnostics, range: call?.range
        ) { fact in
            switch LeanParser.IndexedExtensionFact(rawValue: fact)! {
            case .isOperatorFunction:
                return symbol.kind == .function && symbol.flags.contains(.operatorFunction)
            case .hasMemberOwner:
                return sema.symbols.memberExtensionOwnerSymbol(for: candidate) != nil
            case .isSynthetic:
                return symbol.flags.contains(.synthetic)
            case .isImported:
                return symbol.flags.contains(.importedLibrary)
            case .hasPropertyParent:
                guard let parent = sema.symbols.parentSymbol(for: candidate) else { return false }
                return sema.symbols.symbol(parent)?.kind == .property
            case .declaresReceiver:
                declaredReceiver = sema.symbols.functionSignature(for: candidate)?.receiverType
                return declaredReceiver != nil
                    && driver.helpers.declaresExtensionReceiver(candidate, sema: sema, interner: ctx.interner)
            case .isHidden:
                return isHiddenByDeprecationOrVersionAnnotation(candidate, symbols: sema.symbols)
            case .isAccessible:
                return ctx.visibilityChecker.isAccessible(
                    symbol, fromFile: ctx.currentFileID, enclosingClass: ctx.enclosingClassSymbol
                )
            case .isReplacedExpect:
                return symbol.flags.contains(.expectDeclaration) && sema.symbols.actualSymbol(for: candidate) != nil
            case .receiverMatches:
                guard let declaredReceiver else { return false }
                return driver.callChecker.extensionSyntheticFallbackReceiverMatches(
                    callSiteReceiver: nonNullReceiver, declaredReceiver: declaredReceiver, sema: sema
                )
            case .isDslBlocked:
                return ctx.isCandidateBlockedByDslMarker(candidate)
            case .isViable:
                guard let call else { return false }
                return !ctx.resolver.probeCall(
                    candidates: [candidate], call: call, expectedType: nil,
                    implicitReceiverType: receiverType, ctx: sema
                ).viableCandidates.isEmpty
            }
        }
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
