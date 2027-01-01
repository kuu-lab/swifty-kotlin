extension CallTypeChecker {
    /// Keep nominal members in their existing tier. Group member extensions
    /// by their first matching implicit receiver, preserving candidate order.
    func implicitMemberCandidateGroups(
        _ candidates: [SymbolID],
        nominalReceiverType: TypeID,
        ctx: TypeInferenceContext
    ) -> (
        regular: [SymbolID],
        ordered: [(symbols: [SymbolID], receiverType: TypeID, extensionSymbol: SymbolID?)]
    ) {
        let sema = ctx.sema
        var regular: [SymbolID] = []
        var extensionGroupIndices: [TypeID: Int] = [:]
        var extensions: [(
            symbols: [SymbolID], receiverType: TypeID, extensionSymbol: SymbolID?
        )] = []
        for candidate in candidates {
            guard let signature = sema.symbols.functionSignature(for: candidate),
                  sema.symbols.memberExtensionOwnerSymbol(for: candidate) != nil,
                  let declaredReceiver = signature.receiverType
            else {
                regular.append(candidate)
                continue
            }
            guard let picked = ctx.implicitReceiverMemberLookupEntries().first(where: { entry in
                implicitMemberExtensionReceiverMatches(entry.type, declared: declaredReceiver, sema: sema)
            })
            else { continue }
            if let groupIndex = extensionGroupIndices[picked.type] {
                extensions[groupIndex].symbols.append(candidate)
            } else {
                extensionGroupIndices[picked.type] = extensions.count
                extensions.append(([candidate], picked.type, picked.symbol))
            }
        }
        let nominal = regular.isEmpty ? [] : [(regular, nominalReceiverType, nil as SymbolID?)]
        return (regular, nominal + extensions)
    }

    func implicitReceiverEntryNullabilityCompatible(
        callSiteReceiver: TypeID,
        declaredReceiver: TypeID,
        sema: SemaModule
    ) -> Bool {
        var facts = LeanImplicitReceiverCompatFacts()
        facts.callSiteNullability = LeanNullabilityTag(sema.types.nullability(of: callSiteReceiver))
        var stage = LeanImplicitReceiverCompatStage.initial
        var upperBounds: [TypeID] = []
        var boundIndex = 0
        while true {
            switch LeanParser.implicitReceiverCompatAction(facts: facts, stage: stage) {
            case .compatible:
                return true
            case .incompatible:
                return false
            case .needSubtype:
                guard stage == .initial else {
                    preconditionFailure("Lean requested the subtype oracle out of order")
                }
                facts.subtypeMatch = sema.types.isSubtype(callSiteReceiver, declaredReceiver)
                stage = .subtype
            case .needTypeParamShape:
                guard stage == .subtype else {
                    preconditionFailure("Lean requested the type-parameter shape oracle out of order")
                }
                if case let .typeParam(parameter) = sema.types.kind(
                    of: sema.types.makeNonNullable(declaredReceiver)
                ) {
                    facts.declaredIsTypeParam = true
                    upperBounds = sema.symbols.typeParameterUpperBounds(for: parameter.symbol)
                    boundIndex = 0
                }
                stage = .typeParamShape
            case .needBoundNullability:
                guard stage == .typeParamShape || stage == .bounds, facts.declaredIsTypeParam else {
                    preconditionFailure("Lean requested the upper-bound oracle out of order")
                }
                if boundIndex < upperBounds.count {
                    facts.boundNullability = LeanNullabilityTag(sema.types.nullability(of: upperBounds[boundIndex]))
                    facts.boundsExhausted = false
                    boundIndex += 1
                } else {
                    facts.boundsExhausted = true
                }
                stage = .bounds
            }
        }
    }

    func isUnsafeNullableImplicitReceiverCall(
        _ candidate: SymbolID,
        supplyingReceiverType: TypeID,
        argCount: Int,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        var facts = LeanUnsafeImplicitReceiverCallFacts()
        facts.supplyingNullability = LeanNullabilityTag(sema.types.nullability(of: supplyingReceiverType))
        facts.argCount = UInt64(max(argCount, 0))
        var stage = LeanUnsafeImplicitReceiverCallStage.initial
        var declaredReceiver: TypeID?
        while true {
            switch LeanParser.unsafeImplicitReceiverCallAction(facts: facts, stage: stage) {
            case .safe:
                return false
            case .unsafeCall:
                return true
            case .needSignature:
                guard stage == .initial else {
                    preconditionFailure("Lean requested the signature oracle out of order")
                }
                let signature = sema.symbols.functionSignature(for: candidate)
                facts.hasSignature = signature != nil
                declaredReceiver = signature?.receiverType
                facts.hasDeclaredReceiver = declaredReceiver != nil
                stage = .afterSignature
            case .needCompatibility:
                guard stage == .afterSignature, let declaredReceiver else {
                    preconditionFailure("Lean requested the compatibility oracle out of order")
                }
                facts.compatible = implicitReceiverEntryNullabilityCompatible(
                    callSiteReceiver: supplyingReceiverType,
                    declaredReceiver: declaredReceiver,
                    sema: sema
                )
                if !facts.compatible {
                    facts.isMemberExtension = sema.symbols.memberExtensionOwnerSymbol(for: candidate) != nil
                    if let name = sema.symbols.symbol(candidate)?.name {
                        facts.hasName = true
                        let knownNames = KnownCompilerNames(interner: interner)
                        switch name {
                        case knownNames.toString:
                            facts.nameClass = .toString
                        case knownNames.hashCode:
                            facts.nameClass = .hashCode
                        case knownNames.equals:
                            facts.nameClass = .equals
                        default:
                            facts.nameClass = .other
                        }
                    }
                }
                stage = .afterCompat
            }
        }
    }

    func implicitMemberExtensionReceiverMatches(_ actual: TypeID, declared: TypeID, sema: SemaModule) -> Bool {
        guard implicitReceiverEntryNullabilityCompatible(
            callSiteReceiver: actual,
            declaredReceiver: declared,
            sema: sema
        ) else {
            return false
        }
        let actual = sema.types.makeNonNullable(actual)
        let declared = sema.types.makeNonNullable(declared)
        if sema.types.isSubtype(actual, declared) { return true }
        guard case let .typeParam(parameter) = sema.types.kind(of: declared) else { return false }
        let variables = sema.types.makeTypeVarBySymbol([parameter.symbol])
        guard let variable = variables[parameter.symbol] else { return false }
        return sema.symbols.typeParameterUpperBounds(for: parameter.symbol).allSatisfy { bound in
            let bound = sema.types.substituteTypeParameters(
                in: bound, substitution: [variable: actual], typeVarBySymbol: variables
            )
            return sema.types.isSubtype(actual, sema.types.makeNonNullable(bound))
        }
    }
    func scopeCallCandidatesConsideringImplicitReceivers(
        named name: InternedString,
        args: [CallArgument],
        range: SourceRange,
        ctx: TypeInferenceContext
    ) -> [SymbolID] {
        let samePackage = ctx.currentASTFile?.packageFQName
        func isNonCallableProperty(_ candidate: SymbolID) -> Bool {
            guard let symbol = ctx.cachedSymbol(candidate), symbol.kind == .property,
                  let type = ctx.sema.symbols.propertyType(for: candidate)
            else { return false }
            if case .functionType = ctx.sema.types.kind(of: ctx.sema.types.makeNonNullable(type)) {
                return false
            }
            return driver.helpers.collectMemberFunctionCandidates(
                named: ctx.interner.intern("invoke"), receiverType: type, sema: ctx.sema, interner: ctx.interner
            ).isEmpty
        }
        let callableCandidates = ctx.scope.lookup(name, matching: { candidate in
            guard let symbol = ctx.cachedSymbol(candidate),
                  !ctx.isExpectDeclarationSupersededByActual(candidate),
                  !ctx.isImportedSymbolShadowedBySource(candidate)
            else { return false }
            if symbol.kind == .property {
                if isNonCallableProperty(candidate) { return false }
                if let samePackage, Array(symbol.fqName.dropLast()) == samePackage {
                    return false
                }
            }
            return true
        })
        let candidates = scopeCallCandidatesWithExplicitImportOverloads(
            named: name,
            candidates: callableCandidates,
            ctx: ctx
        )
        guard !candidates.isEmpty else { return candidates }
        func matchesReceiver(_ candidate: SymbolID, receiverType: TypeID) -> Bool {
            guard let receiver = ctx.sema.symbols.functionSignature(for: candidate)?.receiverType
            else { return false }
            return extensionReceiverMatchesDuringBuilderInference(
                callSiteReceiver: receiverType,
                declaredReceiver: receiver,
                ctx: ctx
            )
        }
        guard candidates.allSatisfy({ ctx.sema.symbols.functionSignature(for: $0)?.receiverType != nil }) else {
            return candidates
        }
        let scopeExtensionsOnly = candidates.allSatisfy { isScopeExtensionCandidate($0, ctx: ctx) }
        let contextualCallableIndices = args.indices.filter {
            ctx.ast.arena.expr(args[$0].expr)?.isLambdaOrCallableRef == true
        }
        func permitsContextualCallable(_ candidate: SymbolID) -> Bool {
            guard scopeExtensionsOnly, !contextualCallableIndices.isEmpty,
                  let signature = ctx.sema.symbols.functionSignature(for: candidate),
                  let mapping = parameterMappingForCallArguments(args, in: signature, callRange: range, ctx: ctx)
            else { return true }
            // A lambda literal or callable reference cannot have a scalar argument type. Reject
            // only this closed impossibility before choosing a receiver tier;
            // leave Any, function, SAM and unresolved/generic contexts to the
            // ordinary inference and applicability machinery.
            return !contextualCallableIndices.contains { index in
                guard let parameter = mapping[index], signature.parameterTypes.indices.contains(parameter),
                      !args[index].isSpread,
                      !(signature.valueParameterIsVararg.indices.contains(parameter)
                        && signature.valueParameterIsVararg[parameter])
                else { return false }
                switch ctx.sema.types.kind(of: signature.parameterTypes[parameter]) {
                case .primitive, .stringStruct: return true
                default: return false
                }
            }
        }
        for entry in ctx.implicitReceiverMemberLookupEntries() {
            let applicable = candidates.filter {
                matchesReceiver($0, receiverType: entry.type) && permitsContextualCallable($0)
            }
            if !applicable.isEmpty {
                return applicable
            }
            if scopeExtensionsOnly {
                let matchingScopeCandidates = ctx.scope.lookup(name, matching: { candidate in
                    isScopeExtensionCandidate(candidate, ctx: ctx)
                        && matchesReceiver(candidate, receiverType: entry.type)
                        && permitsContextualCallable(candidate)
                })
                if !matchingScopeCandidates.isEmpty {
                    return matchingScopeCandidates
                }
            }
        }
        return candidates
    }

    private func scopeCallCandidatesWithExplicitImportOverloads(
        named name: InternedString,
        candidates: [SymbolID],
        ctx: TypeInferenceContext
    ) -> [SymbolID] {
        let sema = ctx.sema
        guard let file = ctx.currentASTFile else {
            return candidates
        }
        guard candidates.contains(where: { candidate in
            guard let symbol = sema.symbols.symbol(candidate),
                  symbol.kind == .function,
                  !symbol.flags.contains(.localFunction),
                  Array(symbol.fqName.dropLast()) == file.packageFQName,
                  let signature = sema.symbols.functionSignature(for: candidate)
            else { return false }
            return signature.receiverType == nil
        }) else { return candidates }

        let existing = Set(candidates)
        return candidates + explicitImportFunctionsWithoutReceiver(named: name, ctx: ctx)
            .filter { !existing.contains($0) }
    }

    /// Collect explicit imports in source order, including alias spelling,
    /// without adding an extension or changing the caller's lexical tier.
    func explicitImportFunctionsWithoutReceiver(
        named name: InternedString,
        ctx: TypeInferenceContext
    ) -> [SymbolID] {
        guard let file = ctx.currentASTFile else { return [] }
        var result: [SymbolID] = []
        var seen = Set<SymbolID>()
        for importDecl in file.imports where !importDecl.isWildcard && (importDecl.alias ?? importDecl.path.last) == name {
            for candidate in ctx.sema.symbols.lookupAll(fqName: importDecl.path)
            where seen.insert(candidate).inserted {
                guard ctx.sema.symbols.symbol(candidate)?.kind == .function,
                      !ctx.isExpectDeclarationSupersededByActual(candidate),
                      let signature = ctx.sema.symbols.functionSignature(for: candidate),
                      signature.receiverType == nil
                else { continue }
                result.append(candidate)
            }
        }
        return result
    }

    func isScopeExtensionCandidate(_ candidate: SymbolID, ctx: TypeInferenceContext) -> Bool {
        guard let symbol = ctx.sema.symbols.symbol(candidate),
              symbol.kind == .function,
              ctx.sema.symbols.functionSignature(for: candidate)?.receiverType != nil,
              ctx.sema.symbols.memberExtensionOwnerSymbol(for: candidate) == nil
        else { return false }
        if let parentID = ctx.sema.symbols.parentSymbol(for: candidate),
           let parent = ctx.sema.symbols.symbol(parentID),
           parent.kind != .package
        {
            return symbol.fqName != parent.fqName + [symbol.name]
        }
        return true
    }

    func implicitReceiverLambdaContextCandidates(
        _ candidates: [SymbolID],
        args: [CallArgument],
        explicitTypeArgs: [TypeID],
        receiverType: TypeID?,
        ctx: TypeInferenceContext
    ) -> [SymbolID] {
        guard let receiverType, args.count == 1,
              case let .lambdaLiteral(params, _, _, _) = ctx.ast.arena.expr(args[0].expr),
              ctx.ast.arena.lambdaParamTypeRefs(for: args[0].expr)?.contains(where: { $0 != nil }) != true
        else { return candidates }
        let sema = ctx.sema
        var extensions: [SymbolID] = []
        for candidate in candidates {
            guard let signature = sema.symbols.functionSignature(for: candidate) else { return candidates }
            if signature.receiverType == nil {
                continue
            }
            guard callCandidateDeclaredReceiver(candidate, matchesTowerEntryType: receiverType, ctx: ctx),
                  signature.parameterTypes.count == 1,
                  case let .functionType(function) = sema.types.kind(of: signature.parameterTypes[0]),
                  params.isEmpty ? function.params.count <= 1 : function.params.count == params.count,
                  explicitTypeArgs.isEmpty || explicitTypeArgs.count == signature.typeParameterSymbols.count,
                  args[0].label == nil || signature.valueParameterSymbols.first.flatMap({
                      sema.symbols.symbol($0)?.name
                  }) == args[0].label
            else { return candidates }
            extensions.append(candidate)
        }
        return extensions.isEmpty ? candidates : extensions
    }

    func callCandidateDeclaredReceiver(
        _ candidate: SymbolID,
        matchesTowerEntryType entryType: TypeID,
        ctx: TypeInferenceContext
    ) -> Bool {
        guard let declaredReceiver = ctx.sema.symbols.functionSignature(for: candidate)?.receiverType
        else { return false }
        if ctx.sema.symbols.memberExtensionOwnerSymbol(for: candidate) != nil {
            return implicitMemberExtensionReceiverMatches(entryType, declared: declaredReceiver, sema: ctx.sema)
                || deferredBuilderReceiverConstraints(
                    callSiteReceiver: entryType, declaredReceiver: declaredReceiver, ctx: ctx
                ) != nil
        }
        return extensionReceiverMatchesDuringBuilderInference(
            callSiteReceiver: entryType,
            declaredReceiver: declaredReceiver,
            ctx: ctx
        )
    }

    func isCallCandidateBlockedByDslHiddenReceivers(
        _ candidate: SymbolID,
        tower: ImplicitReceiverLookupTower,
        ctx: TypeInferenceContext
    ) -> Bool {
        guard !tower.hiddenReceiverTypes.isEmpty,
              ctx.sema.symbols.functionSignature(for: candidate)?.receiverType != nil
        else { return false }
        var sawMatchingEntry = false
        for entry in tower.entries
        where callCandidateDeclaredReceiver(candidate, matchesTowerEntryType: entry.type, ctx: ctx) {
            guard tower.hiddenReceiverTypes.contains(entry.type) else { return false }
            sawMatchingEntry = true
        }
        return sawMatchingEntry
    }

    func resolveOuterImplicitReceiverExtensionCall(
        candidates: [SymbolID],
        args: [CallArgument],
        preparedArgs: PreparedCallArguments,
        range: SourceRange,
        calleeName: InternedString,
        explicitTypeArgs: [TypeID],
        expectedType: TypeID?,
        ctx: TypeInferenceContext
    ) -> (resolved: ResolvedCall, receiverSymbol: SymbolID)? {
        let extensions = candidates.filter { isScopeExtensionCandidate($0, ctx: ctx) }
        guard !extensions.isEmpty else { return nil }
        let tower = ctx.implicitReceiverLookupTower()
        for receiver in tower.entries {
            guard let symbol = receiver.symbol,
                  !tower.hiddenReceiverTypes.contains(receiver.type)
            else { continue }
            let resolved = resolveCallRespectingLambdaReturnType(
                candidates: extensions,
                args: args,
                argTypes: preparedArgs.argTypes,
                range: range,
                calleeName: calleeName,
                explicitTypeArgs: explicitTypeArgs,
                expectedType: expectedType,
                implicitReceiverType: receiver.type,
                lambdaLiteralIndices: preparedArgs.lambdaLiteralIndices,
                inputOnlyLambdaIndices: preparedArgs.inputOnlyLambdaIndices,
                blockedLambdaRefinement: preparedArgs.blockedLambdaRefinement,
                hasUnresolvableImplicitLambdaParameter: preparedArgs.hasUnresolvableImplicitLambdaParameter,
                ctx: ctx
            )
            // Ambiguity at a nearer receiver must not fall through to a farther one.
            if resolved.chosenCallee != nil || resolved.diagnostic?.code == "KSWIFTK-SEMA-0003" {
                return (resolved, symbol)
            }
        }
        return nil
    }

    func preferImplicitReceiverPredicateCandidates(
        _ candidates: [SymbolID],
        fallbackCandidates: [SymbolID] = [],
        args: [CallArgument],
        receiverType: TypeID,
        ctx: TypeInferenceContext
    ) -> [SymbolID] {
        let sema = ctx.sema
        let nonNullReceiver = sema.types.makeNonNullable(receiverType)
        let lambdaIndices = args.indices.filter { index in
            ctx.ast.arena.expr(args[index].expr)?.isLambdaOrCallableRef == true
        }
        guard !lambdaIndices.isEmpty else { return candidates }

        func acceptsLambdas(_ candidate: SymbolID) -> Bool {
            guard let signature = sema.symbols.functionSignature(for: candidate) else {
                return false
            }
            return lambdaIndices.allSatisfy { index in
                guard let parameterType = parameterTypeForArgument(at: index, in: signature) else {
                    return false
                }
                return if case .functionType = sema.types.kind(of: sema.types.makeNonNullable(parameterType)) {
                    true
                } else {
                    false
                }
            }
        }

        func preferredCandidates(in candidates: [SymbolID]) -> [SymbolID]? {
            let receiverCandidates = candidates.filter { candidate in
                guard let receiver = sema.symbols.functionSignature(for: candidate)?.receiverType else {
                    return false
                }
                return extensionSyntheticFallbackReceiverMatches(
                    callSiteReceiver: nonNullReceiver,
                    declaredReceiver: receiver,
                    sema: sema
                )
            }
            let predicateCandidates = receiverCandidates.filter(acceptsLambdas)
            guard !predicateCandidates.isEmpty else { return nil }
            return preferMostSpecificMemberReceiverCandidates(
                predicateCandidates,
                receiverType: nonNullReceiver,
                sema: sema,
                interner: ctx.interner
            )
        }

        if let preferred = preferredCandidates(in: candidates) {
            return preferred
        }

        let hasFunctionTypedLambdaParameter = candidates.contains(where: acceptsLambdas)
        guard !hasFunctionTypedLambdaParameter,
              let preferred = preferredCandidates(in: fallbackCandidates)
        else {
            return candidates
        }
        return preferred
    }

    func tryBindImplicitReceiverCollectionMemberCall(
        _ id: ExprID,
        calleeName: InternedString,
        args: [CallArgument],
        range: SourceRange,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings,
        expectedType: TypeID?,
        explicitTypeArgs: [TypeID]
    ) -> TypeID? {
        let sema = ctx.sema
        guard let receiverType = ctx.implicitReceiverType else { return nil }
        guard locals[calleeName] == nil else { return nil }
        let nonNullReceiver = sema.types.makeNonNullable(receiverType)
        let name = ctx.interner.resolve(calleeName)
        guard name == "remove" || name == "iterator" || name == "contains" else { return nil }
        guard !args.contains(where: { ctx.ast.arena.expr($0.expr)?.isLambdaOrCallableRef == true }) else {
            return nil
        }
        let receiverClassifier = ReceiverClassifier(sema: sema, interner: ctx.interner)
        guard name == "contains" || receiverClassifier.isCollectionLikeType(nonNullReceiver) else { return nil }

        var candidates = driver.helpers.collectMemberFunctionCandidates(
            named: calleeName,
            receiverType: nonNullReceiver,
            sema: sema,
            interner: ctx.interner
        )
        // This compatibility probe must not reintroduce a declaration the
        // ordinary receiver scope already excludes by visibility.
        candidates = ctx.filterByVisibility(
            candidates, protectedAccessReceiverType: receiverType, usageRange: range
        ).visible
        guard !candidates.isEmpty else { return nil }
        let usesMutableCollectionIterator = name == "iterator"
            && (
                receiverClassifier.isMutableListCollectionType(nonNullReceiver)
                    || receiverClassifier.isMutableSetType(nonNullReceiver)
                    || receiverClassifier.isMutableCollectionType(nonNullReceiver)
            )
        var mutableIteratorSymbol: SymbolID?
        func resolvedMutableIteratorSymbol() -> SymbolID? {
            mutableIteratorSymbol = mutableIteratorSymbol ?? lookupCollectionIteratorInterface(fqName: [
                ctx.interner.intern("kotlin"),
                ctx.interner.intern("collections"),
                ctx.interner.intern("MutableIterator"),
            ], symbols: sema.symbols)
            return mutableIteratorSymbol
        }
        // The ordinary member collector already compares covariant inherited
        // returns. Do not replace a uniquely selected, source-owned mutable
        // iterator declaration with the older read-only bridge and then
        // fabricate a mutable result type.
        let needsLegacyMutableIteratorResult: Bool = {
            guard usesMutableCollectionIterator else { return false }
            guard args.isEmpty, explicitTypeArgs.isEmpty, candidates.count == 1,
                  let candidate = candidates.first,
                  sema.symbols.isSourceBackedSymbol(candidate),
                  !sema.symbols.isSyntheticStubSymbol(candidate),
                  !isScopeExtensionCandidate(candidate, ctx: ctx),
                  sema.symbols.memberExtensionOwnerSymbol(for: candidate) == nil,
                  let signature = sema.symbols.functionSignature(for: candidate),
                  signature.parameterTypes.isEmpty,
                  case let .classType(result) = sema.types.kind(of: signature.returnType),
                  result.nullability == .nonNull, result.args.count == 1,
                  let mutableIterator = resolvedMutableIteratorSymbol()
            else { return true }
            return result.classSymbol != mutableIterator
        }()
        if needsLegacyMutableIteratorResult {
            let runtimeIteratorCandidates = sema.symbols.lookupByShortName(calleeName).filter { candidate in
                guard sema.symbols.externalLinkName(for: candidate) == "kk_list_iterator",
                      let receiver = sema.symbols.functionSignature(for: candidate)?.receiverType
                else {
                    return false
                }
                return extensionSyntheticFallbackReceiverMatches(
                    callSiteReceiver: nonNullReceiver,
                    declaredReceiver: receiver,
                    sema: sema
                )
            }
            if let runtimeIteratorCandidate = runtimeIteratorCandidates.first {
                candidates = [runtimeIteratorCandidate]
            }
        }

        let preparedArgs = prepareCallArguments(
            args: args,
            callRange: range,
            candidates: candidates,
            explicitTypeArgs: explicitTypeArgs,
            receiverType: nonNullReceiver,
            ctx: ctx,
            locals: &locals
        )
        let resolved = resolveCallRespectingLambdaReturnType(
            candidates: candidates,
            args: args,
            argTypes: preparedArgs.argTypes,
            range: range,
            calleeName: calleeName,
            explicitTypeArgs: explicitTypeArgs,
            expectedType: overloadResolutionExpectedType(from: expectedType, sema: sema),
            implicitReceiverType: receiverType,
            lambdaLiteralIndices: preparedArgs.lambdaLiteralIndices,
            inputOnlyLambdaIndices: preparedArgs.inputOnlyLambdaIndices,
            blockedLambdaRefinement: preparedArgs.blockedLambdaRefinement,
            hasUnresolvableImplicitLambdaParameter: preparedArgs.hasUnresolvableImplicitLambdaParameter,
            ctx: ctx
        )
        guard resolved.diagnostic == nil,
              let chosen = resolved.chosenCallee
        else { return nil }

        driver.helpers.checkDeprecation(
            for: chosen,
            sema: sema,
            interner: ctx.interner,
            range: range,
            diagnostics: ctx.sema.diagnostics
        )
        driver.helpers.checkOptIn(
            for: chosen,
            ctx: ctx,
            range: range,
            diagnostics: ctx.sema.diagnostics
        )
        let boundResultType = bindCallAndResolveReturnType(id, chosen: chosen, resolved: resolved, sema: sema)
        var resultType = boundResultType
        if needsLegacyMutableIteratorResult,
           let mutableIteratorSymbol = resolvedMutableIteratorSymbol() {
            let elementType = getCollectionElementType(
                nonNullReceiver,
                sema: sema,
                interner: ctx.interner
            )
            resultType = sema.types.make(.classType(ClassType(
                classSymbol: mutableIteratorSymbol,
                args: [.out(elementType)],
                nullability: .nonNull
            )))
        }
        sema.bindings.markImplicitReceiverMember(id, name: calleeName)
        markCoroutineScopeImplicitReceiverCallIfNeeded(
            id,
            chosenCallee: chosen,
            receiverType: receiverType,
            ctx: ctx
        )
        sema.bindings.bindExprType(id, type: resultType)
        return resultType
    }

    func tryBindImplicitReceiverSyntheticExtensionCall(
        _ id: ExprID,
        calleeName: InternedString,
        receiverType: TypeID,
        args: [CallArgument],
        range: SourceRange,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings,
        expectedType: TypeID?,
        explicitTypeArgs: [TypeID]
    ) -> TypeID? {
        let sema = ctx.sema
        let nonNullReceiver = sema.types.makeNonNullable(receiverType)
        var seen: Set<SymbolID> = []

        func matches(_ candidate: SymbolID, requireSynthetic: Bool) -> Bool {
            guard seen.insert(candidate).inserted,
                  let symbol = ctx.cachedSymbol(candidate),
                  symbol.kind == .function,
                  requireSynthetic == false || symbol.flags.contains(.synthetic),
                  requireSynthetic == false || !symbol.flags.contains(.importedLibrary),
                  let signature = sema.symbols.functionSignature(for: candidate),
                  let receiver = signature.receiverType
            else { return false }
            if let parentID = sema.symbols.parentSymbol(for: candidate),
               let parent = sema.symbols.symbol(parentID),
               parent.kind == .property
            {
                return false
            }
            // Match against the original receiver type, not its non-null
            // core: a nullable implicit receiver must not satisfy a non-null
            // extension declaration (KUU-4501).
            return extensionSyntheticFallbackReceiverMatches(
                callSiteReceiver: receiverType,
                declaredReceiver: receiver,
                sema: sema
            )
        }

        // Ordinary name lookup stops at the innermost scope tier that binds
        // the name, so a same-named extension declared in the current package
        // hides every outer-tier (star/default-import) extension on the same
        // implicit receiver — e.g. `Instant.plus(Duration)` from
        // `kotlin.time.*` behind a package-level `Instant.plus(TimeBased)`
        // (KUU-4276). This recovery runs only after scope-candidate
        // resolution already failed, so merge the whole scope chain and let
        // overload resolution pick the applicable outer-tier declaration,
        // mirroring the explicit-receiver extension fallback.
        var candidates = ctx.scope.lookupMergingChain(calleeName).filter {
            !ctx.isExpectDeclarationSupersededByActual($0)
                && !ctx.isImportedSymbolShadowedBySource($0)
                && matches($0, requireSynthetic: false)
        }
        let visibleExtensions = ctx.scope.lookupMergingChain(calleeName).filter { candidate in
            guard isScopeExtensionCandidate(candidate, ctx: ctx),
                  let symbol = ctx.cachedSymbol(candidate),
                  ctx.visibilityChecker.isAccessible(
                      symbol, fromFile: ctx.currentFileID, enclosingClass: ctx.enclosingClassSymbol
                  ),
                  let receiver = sema.symbols.functionSignature(for: candidate)?.receiverType
            else { return false }
            return extensionSyntheticFallbackReceiverMatches(
                callSiteReceiver: receiverType, declaredReceiver: receiver, sema: sema
            )
        }
        candidates.append(contentsOf: visibleExtensions.filter {
            matches($0, requireSynthetic: false)
        })
        candidates.append(contentsOf: sema.symbols.lookupByShortName(calleeName).filter {
            matches($0, requireSynthetic: true)
        })
        let bundledCandidates = collectBundledStdlibExtensionCandidates(
            named: calleeName,
            receiverType: nonNullReceiver,
            sourceFile: ctx.currentASTFile,
            sema: sema,
            interner: ctx.interner
        )
        if !bundledCandidates.isEmpty {
            candidates = bundledCandidates
        }
        candidates = ctx.filterByVisibility(candidates).visible
        guard !candidates.isEmpty else { return nil }

        let argTypes = args.map { argument in
            driver.inferExpr(argument.expr, ctx: ctx, locals: &locals)
        }
        let importedReceivers = importedObjectDispatchReceiverOwners(
            named: calleeName, candidates: candidates, ctx: ctx
        )
        let resolutionExpectedType = overloadResolutionExpectedType(from: expectedType, sema: sema)
        var ordinaryCall: CallExpr?
        if !importedReceivers.isEmpty,
           !argTypes.contains(where: { typeContainsErrorType($0, sema: sema) }),
           !args.contains(where: { argument in
               argument.isSpread || argument.isTrailingLambda
                   || isLambdaOrCallableRefArg(argument.expr, ast: ctx.ast)
                   || ctx.ast.arena.isAnonymousFunction(argument.expr)
                   || isInferableNestedCallExpr(argument.expr, ast: ctx.ast)
           })
        {
            let visible = candidates.filter { !ctx.isCandidateBlockedByDslMarker($0) }
            let prepared = preparedResolverCall(
                candidates: visible, args: args, argTypes: argTypes, range: range,
                calleeName: calleeName, explicitTypeArgs: explicitTypeArgs, ctx: ctx
            )
            // The imported object supplies dispatch, not the extension receiver.
            // Rank scopes before applying result expectations without inferring
            // or committing argument bindings again.
            let viable = Set(ctx.resolver.probeCall(
                candidates: visible, call: prepared, expectedType: nil,
                implicitReceiverType: receiverType, ctx: sema
            ).viableCandidates.map(\.symbol))
            let nearest = ctx.valueScopeLookup(calleeName, matching: viable.contains).matches
            if !nearest.isEmpty {
                candidates = nearest
                ordinaryCall = prepared
            }
        }
        let nestedEvidence: CandidateSpecificNestedCallArgumentTypes?
        if args.indices.contains(where: { index in
            isInferableNestedCallExpr(args[index].expr, ast: ctx.ast)
                && (argTypes[index] == sema.types.errorType
                    || typeContainsErrorType(argTypes[index], sema: sema))
        }) {
            // The member tier's failed argument hints do not apply after
            // falling through to an extension's distinct parameter types.
            // Probe the extension's own context before accepting an error
            // argument during recovery.
            nestedEvidence = candidateSpecificNestedCallArgumentTypes(
                candidates: candidates, args: args, originalArgumentTypes: argTypes,
                originalExpectedTypeOverrides: [:], explicitTypeArgs: explicitTypeArgs,
                implicitReceiverType: receiverType, callRange: range,
                lambdaLiteralIndices: Set(args.indices.filter {
                    isLambdaOrCallableRefArg(args[$0].expr, ast: ctx.ast)
                }),
                ctx: ctx, locals: locals
            )
        } else {
            nestedEvidence = nil
        }
        // A failed contextual attempt must not drop any of the original
        // failure diagnostics or replace the fallback's ordinary recovery.
        let usableEvidence = nestedEvidence.flatMap { evidence in
            evidence.argumentTypesByCandidate.values.contains { !$0.isEmpty } ? evidence : nil
        }
        let resolutionCandidates = usableEvidence.map { evidence in
            candidates.filter { !evidence.inapplicableCandidates.contains($0) }
        } ?? candidates
        // Keep compatibility inference when no ordinary lexical tier applies,
        // particularly for contextual arguments.
        let call = ordinaryCall ?? CallExpr(
            range: range, calleeName: calleeName,
            args: zip(args, argTypes).map { argument, type in
                let literal = integerLiteralValues(argument.expr, ast: ctx.ast)
                return CallArg.source(
                    argument, type: type, callRange: range, ast: ctx.ast,
                    signedIntegerLiteral: literal.signed, unsignedIntegerLiteral: literal.unsigned
                )
            },
            explicitTypeArgs: explicitTypeArgs,
            dispatchReceiverTypes: ctx.implicitReceiverMemberLookupEntries().map(\.type)
        )
        let resolved = ctx.resolver.resolveCall(
            candidates: resolutionCandidates, call: call, expectedType: resolutionExpectedType,
            implicitReceiverType: receiverType,
            candidateArgumentTypes: usableEvidence?.argumentTypesByCandidate ?? [:],
            preserveMemberExtensionAmbiguity: ordinaryCall != nil, ctx: sema
        )
        if let diagnostic = resolved.diagnostic {
            if sema.types.nullability(of: receiverType) == .nullable,
               ctx.resolver.resolveCall(
                   candidates: candidates,
                   call: call,
                   expectedType: nil,
                   implicitReceiverType: nonNullReceiver,
                   ctx: ctx.sema
               ).chosenCallee != nil
            {
                ctx.sema.diagnostics.error(
                    "KSWIFTK-SEMA-0026",
                    "Only safe (?.) or non-null asserted (!!.) calls are allowed on a nullable receiver.",
                    range: range
                )
            } else {
                ctx.sema.diagnostics.emit(diagnostic)
            }
            sema.bindings.bindExprType(id, type: sema.types.errorType)
            return sema.types.errorType
        }
        guard let chosen = resolved.chosenCallee else { return nil }

        if let argumentTypes = usableEvidence?.argumentTypesByCandidate[chosen] {
            let expectedTypes = selectedNestedCallExpectedTypes(
                usableEvidence, resolved: resolved, args: args, ctx: ctx
            )
            for (index, expected) in expectedTypes.sorted(by: { $0.key < $1.key })
            where argumentTypes[index] != nil
                || usableEvidence?.deferredNominalExpectedTypesByCandidate[chosen]?[index] != nil {
                recheckSelectedNestedArgumentDiagnostics(
                    in: ctx.ast.arena.exprRange(args[index].expr), sema: sema
                ) {
                    var argumentContext = ctx
                    argumentContext.callArgumentExprBeingInferred = args[index].expr
                    return driver.inferExpr(
                        args[index].expr, ctx: argumentContext, locals: &locals, expectedType: expected
                    )
                }
            }
        }

        contextualizeResolvedIntegerArguments(args: args, resolved: resolved, ctx: ctx, locals: &locals)
        driver.helpers.checkDeprecation(
            for: chosen, sema: sema, interner: ctx.interner,
            range: range, diagnostics: ctx.sema.diagnostics
        )
        driver.helpers.checkOptIn(
            for: chosen, ctx: ctx, range: range, diagnostics: ctx.sema.diagnostics
        )
        let resultType = bindCallAndResolveReturnType(
            id, chosen: chosen, resolved: resolved, sema: sema,
            dispatchReceiverSymbol: ordinaryCall == nil ? nil : importedReceivers[chosen]
        )
        sema.bindings.markImplicitReceiverMember(id, name: calleeName)
        markCoroutineScopeImplicitReceiverCallIfNeeded(
            id,
            chosenCallee: chosen,
            receiverType: receiverType,
            ctx: ctx
        )
        sema.bindings.bindExprType(id, type: resultType)
        return resultType
    }

    func tryBindImplicitReceiverMemberCallForInapplicableScopeCandidates(
        _ id: ExprID,
        calleeName: InternedString,
        args: [CallArgument],
        argTypes: [TypeID],
        range: SourceRange,
        explicitTypeArgs: [TypeID],
        expectedType: TypeID?,
        scopeCandidates: [SymbolID],
        ctx: TypeInferenceContext
    ) -> TypeID? {
        let sema = ctx.sema
        guard let implicitReceiverType = ctx.implicitReceiverType,
              !scopeCandidates.isEmpty,
              args.count == argTypes.count
        else { return nil }
        let nonNullReceiver = sema.types.makeNonNullable(implicitReceiverType)
        let scopeExtensions = Set(scopeCandidates.filter { isScopeExtensionCandidate($0, ctx: ctx) })

        var receiverChain: [(type: TypeID, symbol: SymbolID?)] = [
            (type: implicitReceiverType, symbol: nil)
        ]
        for outerReceiver in ctx.outerReceiverTypes.reversed() {
            let outerNonNullReceiver = sema.types.makeNonNullable(outerReceiver.type)
            guard let outerReceiverSymbol = outerReceiver.symbol,
                  outerNonNullReceiver != nonNullReceiver
            else {
                continue
            }
            receiverChain.append((type: outerReceiver.type, symbol: outerReceiverSymbol))
        }

        for receiver in receiverChain {
            let memberCandidates = driver.helpers.collectMemberFunctionCandidates(
                named: calleeName,
                receiverType: sema.types.makeNonNullable(receiver.type),
                sema: sema,
                interner: ctx.interner
            ).filter { !scopeExtensions.contains($0) }
            guard !memberCandidates.isEmpty else { continue }
            let groups = implicitMemberCandidateGroups(
                memberCandidates, nominalReceiverType: sema.types.makeNonNullable(receiver.type), ctx: ctx
            )
            let regularMemberCandidates = groups.regular
            let orderedGroups = groups.ordered
            let resolvedArgs = zip(args, argTypes).map { argument, type in
                CallArg.source(argument, type: type, callRange: range, ast: ctx.ast)
            }
            for group in orderedGroups {
                let resolved = ctx.resolver.resolveCall(
                    candidates: group.symbols,
                    call: CallExpr(
                        range: range,
                        calleeName: calleeName,
                        args: resolvedArgs,
                        explicitTypeArgs: explicitTypeArgs,
                        dispatchReceiverTypes: ctx.implicitReceiverMemberLookupEntries().map(\.type)
                    ),
                    expectedType: expectedType,
                    implicitReceiverType: group.receiverType,
                    ctx: ctx.sema
                )
                guard resolved.diagnostic == nil,
                      let chosen = resolved.chosenCallee,
                      !regularMemberCandidates.contains(chosen)
                          || !isUnsafeNullableImplicitReceiverCall(
                              chosen,
                              supplyingReceiverType: receiver.type,
                              argCount: args.count,
                              sema: sema,
                              interner: ctx.interner
                          )
                else { continue }

                if implicitNominalCallUsesHiddenDslReceiver(chosen, suppliedReceiver: group.receiverType, ctx: ctx) {
                    return reportHiddenImplicitDslCall(id, name: calleeName, range: range, ctx: ctx)
                }
                let resultType = bindCallAndResolveReturnType(id, chosen: chosen, resolved: resolved, sema: sema)
                sema.bindings.markImplicitReceiverMember(id, name: calleeName)
                if let receiverSymbol = receiver.symbol {
                    sema.bindings.markImplicitReceiverOuterReceiver(id, symbol: receiverSymbol)
                }
                if let extensionSymbol = group.extensionSymbol {
                    sema.bindings.markImplicitExtensionReceiver(id, symbol: extensionSymbol)
                }
                markCoroutineScopeImplicitReceiverCallIfNeeded(
                    id,
                    chosenCallee: chosen,
                    receiverType: receiver.type,
                    ctx: ctx
                )
                sema.bindings.bindExprType(id, type: resultType)
                return resultType
            }
        }
        return nil
    }
}
