extension CallTypeChecker {
    /// Natural sorting, eager selector sorting, and Sequence comparator/selector sorting have library declarations. Keep the
    /// old inference path only where the declarations are unavailable, not
    /// when an argument is invalid or a nearer extension has a different
    /// signature.
    func prefersDeclaredSort(
        named calleeName: InternedString,
        receiverID: ExprID,
        receiverType: TypeID,
        ctx: TypeInferenceContext,
        locals: LocalBindings
    ) -> Bool {
        let sema = ctx.sema
        let knownNames = KnownCompilerNames(interner: ctx.interner)
        if calleeName == knownNames.sortBy || calleeName == knownNames.sortByDescending {
            if case .superRef = ctx.ast.arena.expr(receiverID) { return false }
            guard isNominalMutableListForSelectorSort(
                receiverType, sema: sema, interner: ctx.interner, knownNames: knownNames
            ) else { return false }
            let candidates = collectExtensionCallCandidates(
                named: calleeName, memberLookupType: receiverType, isSuperCall: false,
                supertypeSymbols: [], ctx: ctx, locals: locals,
                sema: sema, interner: ctx.interner
            )
            return ctx.filterByVisibility(candidates).visible.contains {
                sema.symbols.isSourceBackedSymbol($0)
                    && !sema.symbols.isSyntheticStubSymbol($0)
                    && !isHiddenByDeprecationOrVersionAnnotation($0, symbols: sema.symbols)
            }
        }
        let isComparatorSort = calleeName == knownNames.sortedWith
        let isSelectorSort = calleeName == knownNames.sortedBy || calleeName == knownNames.sortedByDescending
        guard isComparatorSort || isSelectorSort || calleeName == knownNames.sorted || calleeName == knownNames.sortedDescending else {
            return false
        }
        if case .superRef = ctx.ast.arena.expr(receiverID) { return false }
        let classification = ReceiverClassifier(sema: sema, interner: ctx.interner).classify(
            receiverID: receiverID, receiverType: receiverType, ast: ctx.ast
        )
        guard !classification.isArrayReceiver else { return false }
        let isEagerSelectorSort = isSelectorSort && !classification.isSequenceReceiver
        guard classification.isSequenceReceiver
            || (!isComparatorSort && (classification.isIterableReceiver || classification.isCollectionReceiver))
        else { return false }
        let candidates = collectExtensionCallCandidates(
            named: calleeName, memberLookupType: receiverType, isSuperCall: false,
            supertypeSymbols: [], ctx: ctx, locals: locals,
            sema: sema, interner: ctx.interner
        )
        return ctx.filterByVisibility(candidates).visible.contains {
            sema.symbols.isSourceBackedSymbol($0)
                && (!isEagerSelectorSort || !sema.symbols.isSyntheticStubSymbol($0))
                && !isHiddenByDeprecationOrVersionAnnotation($0, symbols: sema.symbols)
        }
    }

    /// The mutable-list predicate compatibility path infers a Boolean
    /// callback before it can see an ordinary lexical overload. Leave that
    /// contextual inference to the normal resolver when an ordinary lexical
    /// declaration is potentially applicable or the real bundled predicate
    /// owns the receiver. A rejected callback must not revive legacy binding.
    func hasOrdinaryMutableListPredicateExtension(
        _ request: MemberCallInferenceRequest,
        receiverType: TypeID,
        locals: LocalBindings
    ) -> Bool {
        let sema = request.sema
        guard request.calleeName == request.knownNames.removeAll
                || request.calleeName == request.knownNames.retainAll,
              request.ctx.builderInference == nil, request.explicitTypeArgs.isEmpty,
              request.args.count == 1,
              request.ast.arena.expr(request.args[0].expr)?.isLambdaOrCallableRef == true,
              ReceiverClassifier(sema: sema, interner: request.interner)
                .isMutableListCollectionType(sema.types.makeNonNullable(receiverType))
        else { return false }
        if case .superRef = request.ast.arena.expr(request.receiverID) { return false }
        let lookupType = request.safeCall ? sema.types.makeNonNullable(receiverType) : receiverType
        // A named callback may be malformed, but the presence of an ordinary
        // single-callback declaration must not make the legacy path erase the
        // bad label. This positional probe is only an ownership check; the
        // actual resolver still receives the original, unmodified arguments.
        let positionalProbe: MemberCallInferenceRequest? = if let argument = request.args.first,
                                                              argument.label != nil,
                                                              !argument.isSpread {
            MemberCallInferenceRequest(
                id: request.id, receiverID: request.receiverID, calleeName: request.calleeName,
                args: [CallArgument(isTrailingLambda: argument.isTrailingLambda, expr: argument.expr)],
                range: request.range, ctx: request.ctx, expectedType: request.expectedType,
                explicitTypeArgs: request.explicitTypeArgs, safeCall: request.safeCall
            )
        } else { nil }
        let inputAnnotations: [TypeID?]? = if case let .lambdaLiteral(parameters, _, _, _) =
            request.ast.arena.expr(request.args[0].expr),
            request.ast.arena.lambdaParamTypeRefs(for: request.args[0].expr)?.contains(where: { $0 != nil }) == true
        {
            driver.exprChecker.resolveLambdaParamAnnotations(
                request.args[0].expr, ctx: request.ctx, paramCount: parameters.count
            )
        } else { nil }
        func hasCompatibleShape(_ candidate: SymbolID, probe: MemberCallInferenceRequest) -> Bool {
            guard extensionCandidateMatchesCallShape(
                candidate, request: probe, argumentTypes: [sema.types.anyType],
                receiverType: lookupType
            ) else { return false }
            guard let inputAnnotations,
                  let signature = sema.symbols.functionSignature(for: candidate),
                  let raw = lambdaParameterTypeForArgument(
                      at: 0, args: probe.args, callRange: probe.range, in: signature, ctx: probe.ctx
                  ),
                  case let .functionType(function) = sema.types.kind(of: sema.types.makeNonNullable(
                      applyReceiverClassTypeArgs(
                          to: raw, signature: signature, candidate: candidate,
                          receiverType: lookupType, sema: sema
                      )
                  )),
                  inputAnnotations.count == function.params.count
            else { return true }
            return zip(function.params, inputAnnotations).allSatisfy { expected, annotation in
                sema.types.typeContainsAnyTypeParam(expected)
                    || (annotation.map { sema.types.isSubtype(expected, $0) } ?? true)
            }
        }
        func matches(_ candidate: SymbolID) -> Bool {
            guard let symbol = request.ctx.cachedSymbol(candidate),
                  sema.symbols.isSourceBackedSymbol(candidate),
                  !sema.symbols.isSyntheticStubSymbol(candidate),
                  !request.ctx.isCandidateBlockedByDslMarker(candidate),
                  !isHiddenByDeprecationOrVersionAnnotation(candidate, symbols: sema.symbols)
            else { return false }
            let isBundled = sema.symbols.isImportedStdlibSymbol(candidate)
                || symbol.declSite.map {
                    driver.sourceManager?.origin(of: $0.start.file)?.isBundledStdlib == true
                } == true
            if isBundled,
               symbol.fqName == request.knownNames.kotlinCollectionsPackage + [request.calleeName],
               let signature = sema.symbols.functionSignature(for: candidate),
               signature.receiverType != nil,
               signature.returnType == sema.types.booleanType,
               signature.parameterTypes.count == 1,
               case let .functionType(callback) = sema.types.kind(of: signature.parameterTypes[0]),
               !callback.isSuspend, callback.receiver == nil,
               callback.params.count == 1, callback.returnType == sema.types.booleanType
            {
                // The scoped lookup checks the declared receiver. Do not also
                // require callback applicability: invalid labels/arity/types
                // need the resolver's diagnostic, not a legacy binding.
                return true
            }
            let isOrdinary = if let site = symbol.declSite {
                driver.sourceManager?.origin(of: site.start.file) == .user
            } else {
                symbol.flags.contains(.importedLibrary)
                    && !sema.symbols.isImportedStdlibSymbol(candidate)
                    && sema.symbols.externalLinkName(for: candidate)?.isEmpty == false
            }
            guard isOrdinary else { return false }
            if hasCompatibleShape(candidate, probe: request) { return true }
            guard let positionalProbe,
                  let signature = sema.symbols.functionSignature(for: candidate),
                  signature.parameterTypes.count == 1,
                  case .functionType = sema.types.kind(of: sema.types.makeNonNullable(signature.parameterTypes[0]))
            else { return false }
            return hasCompatibleShape(candidate, probe: positionalProbe)
        }
        let candidates = collectExtensionCallCandidates(
            named: request.calleeName, memberLookupType: lookupType,
            isSuperCall: false, supertypeSymbols: [], ctx: request.ctx,
            locals: locals, sema: sema, interner: request.interner,
            callShapeMatches: matches, requiresInfix: request.ast.arena.isInfixCall(request.id)
        )
        return request.ctx.filterByVisibility(candidates).visible.contains(where: matches)
    }

    /// The caller supplies its already-visible candidate tier. Do not turn
    /// "there is a source declaration somewhere" into permission to bypass
    /// either scope lookup or legacy recovery for incomplete overloads.
    func collectionDeclarationPrecedesFallback(
        candidates: [SymbolID],
        request: MemberCallInferenceRequest,
        lookupReceiverType: TypeID,
        memberLookupType: TypeID,
        includesNominalListMembers: Bool = false
    ) -> Bool {
        // Imported stdlib metadata can report even serialized synthetic
        // records as source-backed. Preserve the current classification at
        // both entry points until their provenance can be distinguished.
        guard candidates.contains(where: { request.sema.symbols.isSourceBackedSymbol($0) }) else {
            return false
        }
        // A lexical aggregate extension in the already-selected candidate
        // tier owns its parameters and result, even for a contextual lambda.
        if (request.calleeName == request.knownNames.count || request.calleeName == request.knownNames.sumOf),
           candidates.contains(where: { candidate in
               guard let symbol = request.sema.symbols.symbol(candidate),
                     isScopeExtensionCandidate(candidate, ctx: request.ctx) || symbol.flags.contains(.localFunction),
                     request.sema.symbols.functionSignature(for: candidate)?.receiverType != nil,
                     let site = symbol.declSite,
                     driver.sourceManager?.origin(of: site.start.file) == .user
               else { return false }
               return !request.sema.symbols.isSyntheticStubSymbol(candidate)
           }) {
            return true
        }
        if (request.calleeName == request.knownNames.sortBy
            || request.calleeName == request.knownNames.sortByDescending),
           isNominalMutableListForSelectorSort(
               lookupReceiverType, sema: request.sema,
               interner: request.interner, knownNames: request.knownNames
           ),
           candidates.contains(where: {
               request.sema.symbols.isSourceBackedSymbol($0)
                   && !request.sema.symbols.isSyntheticStubSymbol($0)
           })
        {
            return true
        }
        let hasTrailingLambdaArg = request.args.last.map {
            request.ast.arena.expr($0.expr)?.isLambdaOrCallableRef ?? false
        } ?? false
        let memberNameText = request.interner.resolve(request.calleeName)
        let isMutableMapIteratorSource = memberNameText == "iterator"
            && ReceiverClassifier(sema: request.sema, interner: request.interner).isMutableMapType(memberLookupType)
        let isUniqueIteratorSource = memberNameText == "iterator" && candidates.count == 1
        let isListSourceBackedMember: Bool = {
            guard includesNominalListMembers, ["get", "indexOf", "lastIndexOf"].contains(memberNameText),
                  let listOwner = request.sema.symbols.lookupNominal(fqName: request.knownNames.kotlinCollectionsListFQName)
            else { return false }
            return driver.helpers.allNominalSymbols(of: memberLookupType, types: request.sema.types, symbols: request.sema.symbols).contains {
                request.sema.types.isNominalSubtypeSymbol($0, of: listOwner)
            }
        }()
        let isArrayReceiver = isArrayLikeReceiver(
            receiverID: request.receiverID, sema: request.sema, interner: request.interner
        )
        let isArraySourceBackedMember = isArrayReceiver && !collectArraySourceBackedCandidates(
            named: request.calleeName, receiverType: memberLookupType, ctx: request.ctx,
            sema: request.sema, interner: request.interner
        ).isEmpty
        if isArraySourceBackedMember { return true }

        // A selector-taking sort must use candidate applicability, including
        // argument labels and user extension scope, rather than the HOF's
        // positional binding to the first bundled declaration.
        if (request.calleeName == request.knownNames.sortedBy
            || request.calleeName == request.knownNames.sortedByDescending),
           candidates.contains(where: {
               request.sema.symbols.isSourceBackedSymbol($0)
                   && !request.sema.symbols.isSyntheticStubSymbol($0)
           }) {
            let classification = ReceiverClassifier(sema: request.sema, interner: request.interner).classify(
                receiverID: request.receiverID, receiverType: lookupReceiverType, ast: request.ast
            )
            if !classification.isSequenceReceiver, !classification.isArrayReceiver,
               classification.isIterableReceiver || classification.isCollectionReceiver {
                return true
            }
        }

        let isCollectionMigrationName = request.knownNames.sourceBackedCollectionMemberNames.contains(request.calleeName)
        // Transform overloads still need the legacy HOF path until the normal
        // solver can retain the callback's result element type.
        if isCollectionMigrationName && hasTrailingLambdaArg { return false }

        let isArrayJoinToString = isArrayReceiver && memberNameText == "joinToString"
        return isCollectionMigrationName
            || (request.calleeName == request.knownNames.zip
                && isSequenceLikeType(lookupReceiverType, sema: request.sema, interner: request.interner))
            || (request.knownNames.sourceBackedTrailingLambdaMemberNames.contains(request.calleeName)
                && !isArrayJoinToString)
            || isMutableMapIteratorSource
            || isUniqueIteratorSource
            || isListSourceBackedMember
    }

    private func isNominalMutableListForSelectorSort(
        _ receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner,
        knownNames: KnownCompilerNames
    ) -> Bool {
        guard let owner = sema.symbols.lookupNominal(fqName: knownNames.kotlinCollectionsMutableListFQName) else {
            return false
        }
        return driver.helpers.allNominalSymbols(
            of: receiverType, types: sema.types, symbols: sema.symbols, interner: interner
        ).contains { sema.types.isNominalSubtypeSymbol($0, of: owner) }
    }

    func hasApplicableScopedCollectionExtension(
        callID: ExprID,
        named name: InternedString,
        args: [CallArgument],
        receiverType: TypeID,
        safeCall: Bool,
        ctx: TypeInferenceContext,
        locals: LocalBindings,
        resolvedExplicitTypeArgs: [TypeID] = [],
        requiresUpperBoundReceiver: Bool = false,
        includesBundledDeclarations: Bool = false,
        allowsTypedFunctionArguments: Bool = false,
        preinferredArgumentExpr: ExprID? = nil
    ) -> Bool {
        let range: SourceRange
        switch ctx.ast.arena.expr(callID) {
        case let .memberCall(receiver, _, typeArgs, _, site),
             let .safeMemberCall(receiver, _, typeArgs, _, site):
            guard !ctx.ast.arena.isInfixCall(callID) else { return false }
            if !typeArgs.isEmpty {
                // The request has already resolved these explicit arguments.
                // A receiver-only call needs no contextual argument inference;
                // the ordinary probe can validate its exact generic list.
                guard args.isEmpty, ctx.builderInference == nil,
                      resolvedExplicitTypeArgs.count == typeArgs.count,
                      resolvedExplicitTypeArgs.allSatisfy({
                          $0 != TypeID.invalid && !typeContainsErrorType($0, sema: ctx.sema)
                      })
                else { return false }
            } else if !resolvedExplicitTypeArgs.isEmpty {
                return false
            }
            if case .superRef = ctx.ast.arena.expr(receiver) { return false }
            range = site
        default:
            return false
        }
        let sema = ctx.sema
        // Let the resolver map named arguments, defaults and varargs, but
        // do not infer new argument types to decide whether to skip recovery.
        var inputs: [CallArg] = []
        if !args.isEmpty {
            guard ctx.builderInference == nil else { return false }
            let thisName = KnownCompilerNames(interner: ctx.interner).thisName
            for arg in args {
                guard !arg.isSpread, !arg.isTrailingLambda else { return false }
                let argumentType: TypeID
                switch ctx.ast.arena.expr(arg.expr) {
                case .stringLiteral:
                    argumentType = sema.types.stringType
                case .boolLiteral:
                    argumentType = sema.types.booleanType
                case .charLiteral:
                    argumentType = sema.types.charType
                case let .nameRef(argumentName, _):
                    guard argumentName != thisName,
                          let local = locals[argumentName], local.isInitialized, !local.isMutable,
                          !locals.delegatedLocalSymbols.contains(local.symbol),
                          let symbol = ctx.cachedSymbol(local.symbol),
                          symbol.kind == .local || symbol.kind == .valueParameter,
                          !typeContainsErrorType(local.type, sema: sema),
                          !ctx.resolver.containsTypeVariable(
                              local.type, typeVarBySymbol: [:], typeSystem: sema.types
                          )
                    else { return false }
                    if !allowsTypedFunctionArguments,
                       case .functionType = sema.types.kind(of: sema.types.makeNonNullable(local.type))
                    {
                        return false
                    }
                    argumentType = local.type
                default:
                    // Only the caller's already inferred concrete argument may
                    // enter this non-mutating applicability probe. Do not infer
                    // an arbitrary expression here or guess contextual types.
                    guard arg.expr == preinferredArgumentExpr,
                          let bound = sema.bindings.exprTypes[arg.expr],
                          bound != sema.types.anyType, bound != sema.types.nullableAnyType,
                          !typeContainsErrorType(bound, sema: sema),
                          !typeMentionsTypeParameter(bound, sema: sema)
                    else { return false }
                    if !allowsTypedFunctionArguments,
                       case .functionType = sema.types.kind(of: sema.types.makeNonNullable(bound))
                    {
                        return false
                    }
                    argumentType = bound
                }
                inputs.append(CallArg.source(arg, type: argumentType, callRange: range, ast: ctx.ast))
            }
        }
        let candidates = ctx.filterByVisibility(ctx.scope.lookupMergingChain(name)).visible.filter { candidate in
            sema.symbols.isSourceBackedSymbol(candidate)
                && !sema.symbols.isSyntheticStubSymbol(candidate)
                && !ctx.isCandidateBlockedByDslMarker(candidate)
                && !isHiddenByDeprecationOrVersionAnnotation(candidate, symbols: sema.symbols)
                && isScopeExtensionCandidate(candidate, ctx: ctx)
        }
        // The catalog can classify a bounded receiver from its upper bound,
        // but it cannot apply the chosen declaration's generic constraints.
        // Leave applicable receiver-only calls on such receivers to the resolver.
        let prefersDeclaredReceiverOnlyCall = if case .typeParam = sema.types.kind(of: receiverType) {
            args.isEmpty
        } else {
            false
        }
        let acceptsBundledDeclarations = includesBundledDeclarations || prefersDeclaredReceiverOnlyCall
        func isOrdinaryDeclaration(_ candidate: SymbolID) -> Bool {
            guard let symbol = ctx.cachedSymbol(candidate) else { return false }
            if let source = symbol.declSite {
                let origin = driver.sourceManager?.origin(of: source.start.file)
                if origin == .user || (acceptsBundledDeclarations && origin?.isBundledStdlib == true) {
                    return true
                }
            }
            return symbol.flags.contains(.importedLibrary)
                && (!sema.symbols.isImportedStdlibSymbol(candidate) || acceptsBundledDeclarations)
                && sema.symbols.externalLinkName(for: candidate)?.isEmpty == false
        }
        guard candidates.contains(where: isOrdinaryDeclaration) else { return false }
        let call = CallExpr(
            range: range, calleeName: name, args: inputs,
            explicitTypeArgs: resolvedExplicitTypeArgs
        )
        let probeReceiverBounds = safeCall && prefersDeclaredReceiverOnlyCall
            ? nonNullReceiverBoundsForCall(receiverType, sema: sema)
            : receiverType
        let probeReceiverType = safeCall ? sema.types.makeNonNullable(probeReceiverBounds) : probeReceiverBounds
        let viable = Set(ctx.resolver.probeCall(
            candidates: candidates, call: call, expectedType: nil,
            implicitReceiverType: probeReceiverType, ctx: sema
        ).viableCandidates.map(\.symbol))
        let nearest = ctx.valueScopeLookup(name, matching: viable.contains).matches
        if requiresUpperBoundReceiver,
           isSoleOwnGenericReceiverExtension(nearest, sema: sema) {
            // Preserve a selected extension's actual generic receiver; its
            // return can depend on T rather than the upper bound.
            return false
        }
        return !nearest.isEmpty && nearest.allSatisfy(isOrdinaryDeclaration)
    }
}
