// swiftlint:disable file_length function_body_length cyclomatic_complexity

extension CallTypeChecker {
    func selectRegularMemberCallReceiverAndFallbacks(
        _ request: MemberCallInferenceRequest,
        candidates: [SymbolID],
        argTypes: [TypeID],
        isClassNameReceiver: Bool,
        isSuperCall: Bool,
        companionReceiverType: TypeID?,
        rangeSourceMemberLookupType: TypeID?,
        rangeExtensionLookupType: TypeID?,
        callableReferenceFunctionType: TypeID?,
        lookupReceiverType: TypeID,
        memberLookupType: TypeID,
        locals: inout LocalBindings
    ) -> (effectiveReceiverType: TypeID, earlyReturnType: TypeID?) {

        let mutableMapSuperReceiverType: TypeID? = {
            guard isSuperCall,
                  [request.interner.intern("put"), request.knownNames.putAll, request.knownNames.remove, request.knownNames.clear].contains(request.calleeName),
                  let currentType = request.ctx.implicitReceiverType,
                  case let .classType(current) = request.sema.types.kind(of: currentType),
                  case let .classType(superclass) = request.sema.types.kind(of: lookupReceiverType),
                  let mutableMap = request.sema.symbols.lookup(fqName: request.knownNames.kotlinCollectionsMutableMapFQName),
                  request.sema.types.isNominalSubtypeSymbol(superclass.classSymbol, of: mutableMap),
                  let arguments = request.sema.types.liftedNominalSupertypeArgs(
                      from: current.classSymbol, childArgs: current.args, to: superclass.classSymbol
                  )
            else { return nil }
            return request.sema.types.make(.classType(ClassType(classSymbol: superclass.classSymbol, args: arguments)))
        }()
        let callableReferenceExtensionReceiverType: TypeID? = {
            guard let callableReferenceFunctionType,
                  candidates.contains(where: { candidate in
                      guard let signature = request.sema.symbols.functionSignature(for: candidate),
                            let receiver = signature.receiverType
                      else {
                          return false
                      }
                      switch request.sema.types.kind(of: request.sema.types.makeNonNullable(receiver)) {
                      case .functionType:
                          return true
                      case let .typeParam(parameter):
                          return signature.typeParameterSymbols.contains(parameter.symbol)

                      default:
                          return false
                      }
                  })
            else {
                return nil
            }
            return callableReferenceFunctionType
        }()
        let resolvedLookupReceiverType = resolvedBuilderInferenceType(lookupReceiverType, ctx: request.ctx)
        let channelBoundReceiverType = request.calleeName == request.knownNames.receive
            ? ReceiverClassifier(sema: request.sema, interner: request.interner).channelUpperBoundType(of: lookupReceiverType)
            : nil
        let effectiveReceiverType = companionReceiverType
            ?? mutableMapSuperReceiverType
            ?? rangeSourceMemberLookupType
            ?? rangeExtensionLookupType
            ?? callableReferenceExtensionReceiverType
            ?? channelBoundReceiverType
            ?? resolvedLookupReceiverType
        let bulkReceiverFQName = request.sema.requiresResolvedLibraryCalls
            ? request.knownNames.kotlinCollectionsMutableCollectionFQName : request.knownNames.kotlinCollectionsMutableSetFQName
        let isMutableBulkCall = (request.calleeName == request.knownNames.addAll || request.sema.requiresResolvedLibraryCalls && request.calleeName == request.knownNames.removeAll)
            && request.sema.symbols.lookup(fqName: bulkReceiverFQName).map { owner in
                driver.helpers.allNominalSymbols(of: lookupReceiverType, types: request.sema.types, symbols: request.sema.symbols).contains {
                    request.sema.types.isNominalSubtypeSymbol($0, of: owner)
                }
            } == true
        let bulkExtensionCandidates = isMutableBulkCall ? collectExtensionCallCandidates(
            named: request.calleeName,
            memberLookupType: memberLookupType,
            isSuperCall: isSuperCall,
            supertypeSymbols: [],
            ctx: request.ctx,
            locals: locals,
            sema: request.sema,
            interner: request.interner
        ) : []
        let (visibleBulkExtensions, _) = request.ctx.filterByVisibility(bulkExtensionCandidates)
        let hasUserBulkCandidate = isMutableBulkCall && (candidates + visibleBulkExtensions).contains { candidate in
            guard let symbol = request.sema.symbols.symbol(candidate),
                  request.sema.symbols.isSourceBackedSymbol(candidate),
                  !symbol.fqName.starts(with: request.knownNames.kotlinCollectionsPackage),
                  let signature = request.sema.symbols.functionSignature(for: candidate),
                  signature.parameterTypes.count == 1,
                  let declaredReceiver = signature.receiverType
            else { return false }
            let receiverSymbols = driver.helpers.allNominalSymbols(
                of: lookupReceiverType, types: request.sema.types, symbols: request.sema.symbols
            )
            let declaredReceiverSymbols = driver.helpers.allNominalSymbols(
                of: declaredReceiver, types: request.sema.types, symbols: request.sema.symbols
            )
            return receiverSymbols.contains { actual in
                declaredReceiverSymbols.contains { declared in
                    request.sema.types.isNominalSubtypeSymbol(actual, of: declared)
                }
            }
        }
        let hasSourceBackedCandidate = hasUserBulkCandidate || collectionDeclarationPrecedesFallback(
            candidates: candidates, request: request, lookupReceiverType: lookupReceiverType,
            memberLookupType: memberLookupType, includesNominalListMembers: true
        )
        let hasClosedBoundedExtension: Bool
        if !isSuperCall,
           let lookupType = boundedCollectionExtensionLookupType(request, receiverType: lookupReceiverType)
        {
            hasClosedBoundedExtension = candidates.contains {
                isClosedBoundedCollectionExtension($0, receiverType: lookupType, request: request)
            }
        } else {
            hasClosedBoundedExtension = false
        }
        // A compatibility stub whose parameters cannot map this named call
        // must not preempt a genuinely applicable ordinary extension. Reuse
        // the existing migration authority and scope/applicability probe;
        // the normal member-to-extension resolution still owns the binding,
        // substitution, ambiguity and declaration diagnostics.
        let hasApplicableNamedSourceExtension = !hasSourceBackedCandidate
            && !hasClosedBoundedExtension
            && !isClassNameReceiver && !isSuperCall
            && request.knownNames.sourceBackedCollectionMemberNames.contains(request.calleeName)
            && request.args.count == 1
            && request.args[0].label != nil
            && !request.args[0].isSpread && !request.args[0].isTrailingLambda
            && !candidates.isEmpty
            && candidates.allSatisfy { candidate in
                guard request.sema.symbols.isSyntheticStubSymbol(candidate),
                      let signature = request.sema.symbols.functionSignature(for: candidate)
                else { return false }
                return parameterMappingForCallArguments(
                    request.args, in: signature, callRange: request.range, ctx: request.ctx
                ) == nil
            }
            && hasApplicableScopedCollectionExtension(
                callID: request.id, named: request.calleeName, args: request.args,
                receiverType: lookupReceiverType, safeCall: request.safeCall,
                ctx: request.ctx, locals: locals,
                resolvedExplicitTypeArgs: request.explicitTypeArgs,
                includesBundledDeclarations: true,
                preinferredArgumentExpr: request.args[0].expr
            )
        if !hasSourceBackedCandidate, !hasClosedBoundedExtension, !hasApplicableNamedSourceExtension,
           let fallbackType = tryCollectionMemberFallback(
            request.id,
            calleeName: request.calleeName,
            isClassNameReceiver: isClassNameReceiver,
            safeCall: request.safeCall,
            receiverID: request.receiverID,
            args: request.args,
            explicitTypeArgs: request.explicitTypeArgs,
            ctx: request.ctx,
            expectedType: request.expectedType,
            locals: &locals
        ) {
            return (effectiveReceiverType, fallbackType)
        }

        if let fallbackType = tryBindComparatorMemberFallback(
            request.id,
            calleeName: request.calleeName,
            safeCall: request.safeCall,
            receiverType: lookupReceiverType,
            args: request.args,
            ctx: request.ctx,
            locals: &locals
        ) {
            return (effectiveReceiverType, fallbackType)
        }
        // Scope/import priority precedes function-vs-property priority. Do this
        // before lambda preparation, which would otherwise infer a package
        // property's block as the implicitly imported T.apply receiver lambda.
        if !isClassNameReceiver, !isSuperCall,
           let functionPriority = candidates.map({ callableInvocationScopePriority($0, named: request.calleeName, ctx: request.ctx) }).min(),
           functionPriority > 0,
           let propertyType = tryInferCallableMemberPropertyInvocation(
               request, memberLookupType: memberLookupType, argTypes: argTypes,
               isClassNameReceiver: false, locals: &locals,
               maximumPropertyPriority: functionPriority - 1
           ) {
            return (effectiveReceiverType, propertyType)
        }

        return (effectiveReceiverType, nil)
    }

    func nonNullReceiverBoundsForCall(_ receiverType: TypeID, sema: SemaModule) -> TypeID {
        func bounds(for parameter: TypeParamType) -> [TypeID] {
            parameter.capture.map { [$0.upper] }
                ?? sema.symbols.typeParameterUpperBounds(for: parameter.symbol)
        }
        let upperBounds: [TypeID] = switch sema.types.kind(of: receiverType) {
        case let .typeParam(parameter):
            bounds(for: parameter)
        case let .intersection(parts):
            parts.flatMap { part -> [TypeID] in
                guard case let .typeParam(parameter) = sema.types.kind(of: part) else {
                    return []
                }
                return bounds(for: parameter)
            }
        default:
            []
        }
        guard !upperBounds.isEmpty else { return receiverType }
        let nonNullBounds = upperBounds.map(sema.types.makeNonNullable)
        return nonNullBounds.count == 1
            ? nonNullBounds[0]
            : sema.types.make(.intersection(nonNullBounds))
    }

    func isSoleOwnGenericReceiverExtension(_ candidates: [SymbolID], sema: SemaModule) -> Bool {
        guard candidates.count == 1,
              let signature = sema.symbols.functionSignature(for: candidates[0]),
              signature.classTypeParameterCount == 0,
              let receiver = signature.receiverType,
              case let .typeParam(parameter) = sema.types.kind(of: receiver)
        else { return false }
        return signature.typeParameterSymbols.contains(parameter.symbol)
    }

    /// Open a projected type argument once for a nominal (T) -> T callback.
    /// The context, the lambda body and ordinary overload resolution must use
    /// the same type. The original receiver is still used when binding the
    /// result, where reads are approximated to the projection's upper bound.
    private func openingProjectedCallbackReceiver(
        _ receiver: TypeID, request: MemberCallInferenceRequest, candidates: [SymbolID]
    ) -> TypeID {
        let types = request.types
        guard !request.args.isEmpty, candidates.count == 1, let candidate = candidates.first,
              case let .classType(owner) = types.kind(of: receiver),
              owner.args.contains(where: { argument in
                  switch argument {
                  case .out, .star: true
                  case .invariant, .in: false
                  }
              }),
              let receiverDeclaration = request.receiverDeclaration,
              request.symbols.parentSymbol(for: candidate) == owner.classSymbol,
              request.symbols.symbol(candidate)?.kind == .function,
              request.symbols.memberExtensionOwnerSymbol(for: candidate) == nil,
              let signature = request.symbols.functionSignature(for: candidate),
              signature.classTypeParameterCount > 0,
              let mapping = parameterMappingForCallArguments(
                  request.args, in: signature, callRange: request.range, ctx: request.ctx
              )
        else { return receiver }

        let parameters = types.allTypeParameterSymbols(for: owner.classSymbol)
        var arguments = types.allTypeArguments(for: owner)
        var opened = false
        for (index, parameterIndex) in mapping {
            guard case .lambdaLiteral = request.ast.arena.expr(request.args[index].expr),
                  let parameter = types.projectedCallbackParameter(in: signature.parameterTypes[parameterIndex]),
                  let slot = parameters.firstIndex(of: parameter), arguments.indices.contains(slot)
            else { continue }
            let upper: TypeID
            switch arguments[slot] {
            case let .out(type): upper = type
            case .star:
                upper = types.effectiveUpperBound(of: types.declaredUpperBounds(
                    forNominal: owner.classSymbol, parameter: parameter,
                    parameterIndex: slot, includeEnclosingParameters: true
                ))
            case .invariant, .in: continue
            }
            let origin = CapturedTypeOrigin(
                receiverType: receiver, receiverDeclaration: receiverDeclaration,
                parameter: parameter, argumentIndex: slot, role: .openedCallbackReceiver
            )
            let capture = types.makeCapturedType(
                parameter: parameter, lower: types.nothingType, upper: upper,
                writeForbidden: true, origin: origin
            )
            arguments[slot] = .invariant(capture)
            opened = true
        }
        guard opened else { return receiver }
        return types.make(.classType(types.classType(
            for: owner.classSymbol, arguments: arguments, nullability: owner.nullability
        )))
    }

    func prepareAndResolveRegularMemberCall(
        _ request: MemberCallInferenceRequest,
        candidates: [SymbolID],
        argTypes: [TypeID],
        conditionalProbeErrors: [ExprID: Set<Diagnostic>],
        effectiveReceiverType: TypeID,
        callableReferenceFunctionType: TypeID?,
        isClassNameReceiver: Bool,
        isSuperCall: Bool,
        companionReceiverType: TypeID?,
        isLongRangeLiteralContainsCall: Bool,
        isULongRangeLiteralContainsCall: Bool,
        typeAliasConstructor: TypeAliasConstructorContext?,
        locals: inout LocalBindings
    ) -> (candidates: [SymbolID], preparedArgs: PreparedCallArguments, resolved: ResolvedCall, earlyReturnType: TypeID?) {
        let effectiveReceiverType = openingProjectedCallbackReceiver(
            effectiveReceiverType, request: request, candidates: candidates
        )
        var candidates = candidates

        let hasNonNullFlowFact = if let reference = request.ctx.dataFlow.resolveStableReference(
            request.receiverID, locals: locals, ast: request.ast, sema: request.sema, interner: request.interner
        ), reference.isStable,
           let flow = request.ctx.flowState.includingMembers(from: locals)[reference.symbol]
        {
            flow.isStable && flow.nullability == .nonNull
        } else {
            false
        }
        let receiverTypeForResolution: TypeID = {
            guard request.safeCall || hasNonNullFlowFact else { return effectiveReceiverType }

            // A sole generic extension binds its own receiver type parameter
            // to the actual non-null receiver, not to that receiver's upper
            // bound. Widening here can incorrectly turn C<T>? into C<Bound>?.
            if request.safeCall,
               case .typeParam = request.sema.types.kind(of: effectiveReceiverType),
               isSoleOwnGenericReceiverExtension(candidates, sema: request.sema)
            {
                return request.sema.types.makeNonNullable(effectiveReceiverType)
            }

            return nonNullReceiverBoundsForCall(effectiveReceiverType, sema: request.sema)
        }()

        let primitiveDispatchReceiverAnchor: SymbolID? = if request.ast.arena.isInfixCall(request.id),
           case .primitive = request.sema.types.kind(of: request.sema.types.makeNonNullable(receiverTypeForResolution))
        {
            // Use the same nominal anchor as ordinary primitive member lookup
            // when resolving the declared infix overload.
            driver.helpers.allNominalSymbols(
                of: receiverTypeForResolution, types: request.sema.types,
                symbols: request.sema.symbols, interner: request.interner
            ).first
        } else {
            nil
        }

        var cachedNonLambdaArgTypes: [Int: TypeID] = [:]
        for (index, argument) in request.args.enumerated() {
            guard let argumentExpr = request.ast.arena.expr(argument.expr) else {
                continue
            }
            switch argumentExpr {
            case .lambdaLiteral, .callableRef:
                continue
            default:
                cachedNonLambdaArgTypes[index] = argTypes[index]
            }
        }
        var argumentExpectedTypeOverrides: [Int: TypeID] = [:]
        if isLongRangeLiteralContainsCall {
            argumentExpectedTypeOverrides[0] = request.sema.types.longType
        } else if isULongRangeLiteralContainsCall {
            argumentExpectedTypeOverrides[0] = request.sema.types.ulongType
        }
        let directArgumentExpectedTypeOverrides = argumentExpectedTypeOverrides
        let argumentContextTypeArgs = typeAliasConstructor.map {
            aliasConstructorArgumentContextTypes($0, explicitTypeArgs: request.explicitTypeArgs, sema: request.sema)
        } ?? request.explicitTypeArgs
        var lambdaContextOverrides: [Int: TypeInferenceContext] = [:]
        let expectedTypeHintIndices = prepareCallExprArgumentContexts(
            args: request.args,
            callRange: request.range,
            ctx: request.ctx,
            expectedType: request.expectedType,
            explicitTypeArgs: argumentContextTypeArgs,
            calleeName: request.calleeName,
            candidates: candidates,
            locals: locals,
            preInferredArgumentTypes: cachedNonLambdaArgTypes,
            withContextExpectedLambdaType: nil,
            receiverType: effectiveReceiverType,
            isSafeMemberCall: request.safeCall,
            expectedTypeOverrides: &argumentExpectedTypeOverrides,
            lambdaContextOverrides: &lambdaContextOverrides
        )
        let preparedArgs = prepareCallArguments(
            args: request.args,
            callRange: request.range,
            candidates: candidates,
            preInferredNonLambdaArgTypes: cachedNonLambdaArgTypes,
            expectedTypeOverrides: argumentExpectedTypeOverrides,
            expectedTypeHintIndices: expectedTypeHintIndices,
            contextualCallResultType: request.ctx.isCallResultDiscarded && request.ctx.isUnitCoercionContext
                ? request.sema.types.unitType : request.expectedType,
            explicitTypeArgs: argumentContextTypeArgs,
            receiverType: effectiveReceiverType,
            lambdaContextOverrides: lambdaContextOverrides,
            isSafeMemberCall: request.safeCall,
            ctx: request.ctx,
            locals: &locals
        )
        candidates = preferLegacyRegexStringBridge(
            candidates, request: request, argTypes: argTypes, preparedArgs: preparedArgs
        )
        let isDeferredAwait = candidates.contains {
            request.sema.symbols.externalLinkName(for: $0) == "kk_kxmini_async_await"
        }
        let resolutionExpectedType = isDeferredAwait ? nil : request.expectedType
        let resolutionTypeArgs: [TypeID]
        if request.explicitTypeArgs.isEmpty, candidates.count == 1,
           let candidate = candidates.first,
           request.sema.symbols.symbol(candidate)?.fqName == ["kotlin", "reflect", "full", "findAnnotation"].map(request.interner.intern),
           let unwrappedExpectedType = request.expectedType,
           let bound = request.sema.symbols.functionSignature(for: candidate)?.typeParameterUpperBounds.first ?? nil {
            let expectedArgument = request.sema.types.makeNonNullable(unwrappedExpectedType)
            resolutionTypeArgs = [request.sema.types.isSubtype(bound, expectedArgument) ? bound : expectedArgument]
        } else {
            resolutionTypeArgs = request.explicitTypeArgs
        }
        let hasCandidatesBeforeNestedFiltering = !candidates.isEmpty
        let candidateSpecificNestedCallTypes = candidateSpecificNestedCallArgumentTypes(
            candidates: candidates,
            args: request.args,
            originalArgumentTypes: preparedArgs.argTypes,
            originalExpectedTypeOverrides: argumentExpectedTypeOverrides,
            explicitTypeArgs: resolutionTypeArgs,
            implicitReceiverType: receiverTypeForResolution,
            callRange: request.range,
            lambdaLiteralIndices: preparedArgs.lambdaLiteralIndices,
            ctx: request.ctx,
            locals: locals
        )
        if let candidateSpecificNestedCallTypes {
            candidates.removeAll {
                candidateSpecificNestedCallTypes.inapplicableCandidates.contains($0)
            }
        }
        var selectedNestedCallTypes = candidateSpecificNestedCallTypes
        func usesArraySortByScopeTiers(_ extensions: [SymbolID]) -> Bool {
            request.calleeName == request.knownNames.sortBy
                && isArrayLikeReceiver(receiverID: request.receiverID, sema: request.sema, interner: request.interner)
                && extensions.allSatisfy { request.sema.symbols.functionSignature(for: $0)?.receiverType != nil }
        }
        var resolved = resolveCallRespectingLambdaReturnType(
            candidates: candidates,
            args: request.args,
            argTypes: preparedArgs.argTypes,
            range: request.range,
            calleeName: request.calleeName,
            explicitTypeArgs: resolutionTypeArgs,
            typeAliasConstructor: typeAliasConstructor,
            expectedType: resolutionExpectedType,
            implicitReceiverType: receiverTypeForResolution,
            candidateArgumentTypes: candidateSpecificNestedCallTypes?.argumentTypesByCandidate ?? [:],
            lambdaLiteralIndices: preparedArgs.lambdaLiteralIndices,
            inputOnlyLambdaIndices: preparedArgs.inputOnlyLambdaIndices,
            blockedLambdaRefinement: preparedArgs.blockedLambdaRefinement,
            hasUnresolvableImplicitLambdaParameter: preparedArgs.hasUnresolvableImplicitLambdaParameter,
            respectCallableScopeTiers: usesArraySortByScopeTiers(candidates),
            primitiveDispatchReceiverAnchor: primitiveDispatchReceiverAnchor,
            ctx: request.ctx
        )
        if let diagnostic = resolved.diagnostic,
           diagnostic.code == "KSWIFTK-SEMA-0003"
        {
            let hasUnresolvedMemberInput = containsUnresolvedMemberDiagnostic(
                in: [request.receiverID] + request.args.map(\.expr),
                ast: request.ast,
                sema: request.sema
            )
            if !hasUnresolvedMemberInput {
                request.ctx.sema.diagnostics.emit(diagnostic)
            }
            return (candidates, preparedArgs, resolved, driver.helpers.bindAndReturnErrorType(request.id, sema: request.sema))
        }
        if resolved.diagnostic != nil,
           (!isClassNameReceiver || companionReceiverType != nil),
           !isSuperCall,
           !request.args.contains(where: { request.ast.arena.expr($0.expr)?.isLambdaOrCallableRef == true }),
           hasCandidatesBeforeNestedFiltering
        {
            // A callable reference is projected to KFunction for nominal
            // member lookup, but it is still a function value when trying
            // a scoped extension after the member proves inapplicable.
            let receiverForExtensionLookup = request.sema.types.makeNonNullable(
                callableReferenceFunctionType ?? effectiveReceiverType
            )
            func receiverMatchingExtensions(_ scopeCandidates: [SymbolID]) -> [SymbolID] {
                scopeCandidates.filter { candidate in
                    guard let symbol = request.ctx.cachedSymbol(candidate),
                          symbol.kind == .function,
                          !request.ast.arena.isInfixCall(request.id) || symbol.flags.contains(.infixFunction),
                          let signature = request.sema.symbols.functionSignature(for: candidate),
                          let declaredReceiver = signature.receiverType,
                          !isHiddenByDeprecationOrVersionAnnotation(candidate, symbols: request.sema.symbols)
                    else { return false }
                    let isUser = symbol.declSite.map {
                        driver.sourceManager?.origin(of: $0.start.file) == .user
                    } ?? false
                    guard isUser || request.sema.symbols.isSourceBackedSymbol(candidate),
                          request.ctx.visibilityChecker.isAccessible(
                              symbol,
                              fromFile: request.ctx.currentFileID,
                              enclosingClass: request.ctx.enclosingClassSymbol
                          )
                    else { return false }
                    return extensionSyntheticFallbackReceiverMatches(
                        callSiteReceiver: receiverForExtensionLookup,
                        declaredReceiver: declaredReceiver,
                        sema: request.sema
                    )
                }
            }
            var extensionCandidates: [SymbolID] = []
            if preparedArgs.lambdaLiteralIndices.isEmpty,
               preparedArgs.inputOnlyLambdaIndices.isEmpty,
               !preparedArgs.blockedLambdaRefinement,
               !preparedArgs.hasUnresolvableImplicitLambdaParameter,
               !request.args.contains(where: { argument in
                   argument.isSpread || argument.isTrailingLambda
                       || request.ast.arena.isAnonymousFunction(argument.expr)
                       || isInferableNestedCallExpr(argument.expr, ast: request.ast)
               }),
               !preparedArgs.argTypes.contains(where: { typeContainsErrorType($0, sema: request.sema) })
            {
                let visible = receiverMatchingExtensions(
                    request.ctx.scope.lookupMergingChain(request.calleeName)
                ).filter {
                    isScopeExtensionCandidate($0, ctx: request.ctx)
                        && !request.ctx.isCandidateBlockedByDslMarker($0)
                }
                let call = preparedResolverCall(
                    candidates: visible, args: request.args, argTypes: preparedArgs.argTypes,
                    range: request.range, calleeName: request.calleeName,
                    explicitTypeArgs: request.explicitTypeArgs, ctx: request.ctx
                )
                let viable = Set(request.ctx.resolver.probeCall(
                    candidates: visible, call: call, expectedType: nil,
                    implicitReceiverType: receiverTypeForResolution, ctx: request.sema
                ).viableCandidates.map(\.symbol))
                extensionCandidates = request.ctx.valueScopeLookup(
                    request.calleeName, matching: viable.contains
                ).matches
            }
            let hasOrdinaryExtensionTier = !extensionCandidates.isEmpty
            if !hasOrdinaryExtensionTier {
                extensionCandidates = receiverMatchingExtensions(request.ctx.scope.lookup(request.calleeName))
                if extensionCandidates.isEmpty || request.ctx.resolver.probeCall(
                    candidates: extensionCandidates,
                    call: CallExpr(range: request.range, calleeName: request.calleeName, args: zip(request.args, preparedArgs.argTypes).map { argument, type in
                        CallArg.source(argument, type: type, callRange: request.range, ast: request.ctx.ast)
                    }, elvisLhsExpectedTypeHint: request.ctx.isElvisBranchExpectedTypeHint,
                       elvisRhsCallResultTypeHint: request.ctx.elvisRhsCallResultTypeHint),
                    expectedType: request.expectedType,
                    implicitReceiverType: receiverForExtensionLookup,
                    ctx: request.ctx.sema
                ).viableCandidates.isEmpty {
                    extensionCandidates = receiverMatchingExtensions(request.ctx.scope.lookupMergingChain(request.calleeName))
                }
            }
            if !extensionCandidates.isEmpty {
                var extensionExpectedTypeOverrides = directArgumentExpectedTypeOverrides
                var extensionExpectedTypeHintIndices: Set<Int> = []
                prepareUnambiguousNestedCallExpectedTypes(
                    args: request.args,
                    callRange: request.range,
                    candidates: extensionCandidates,
                    preInferredArgumentTypes: cachedNonLambdaArgTypes,
                    ctx: request.ctx,
                    locals: locals,
                    receiverType: receiverForExtensionLookup,
                    expectedType: request.expectedType,
                    expectedTypeOverrides: &extensionExpectedTypeOverrides,
                    expectedTypeHintIndices: &extensionExpectedTypeHintIndices
                )
                let extensionArgs = prepareCallArguments(
                    args: request.args,
                    callRange: request.range,
                    candidates: extensionCandidates,
                    preInferredNonLambdaArgTypes: cachedNonLambdaArgTypes,
                    expectedTypeOverrides: extensionExpectedTypeOverrides,
                    expectedTypeHintIndices: extensionExpectedTypeHintIndices,
                    contextualCallResultType: request.ctx.isCallResultDiscarded && request.ctx.isUnitCoercionContext
                        ? request.sema.types.unitType : request.expectedType,
                    explicitTypeArgs: request.explicitTypeArgs,
                    receiverType: callableReferenceFunctionType ?? effectiveReceiverType,
                    isSafeMemberCall: request.safeCall,
                    ctx: request.ctx,
                    locals: &locals
                )
                let extensionNestedCallTypes = candidateSpecificNestedCallArgumentTypes(
                    candidates: extensionCandidates,
                    args: request.args,
                    originalArgumentTypes: extensionArgs.argTypes,
                    originalExpectedTypeOverrides: extensionExpectedTypeOverrides,
                    explicitTypeArgs: request.explicitTypeArgs,
                    implicitReceiverType: callableReferenceFunctionType ?? receiverTypeForResolution,
                    callRange: request.range,
                    lambdaLiteralIndices: extensionArgs.lambdaLiteralIndices,
                    ctx: request.ctx,
                    locals: locals
                )
                if let extensionNestedCallTypes {
                    extensionCandidates.removeAll {
                        extensionNestedCallTypes.inapplicableCandidates.contains($0)
                    }
                }
                let retried = resolveCallRespectingLambdaReturnType(
                    candidates: extensionCandidates,
                    args: request.args,
                    argTypes: extensionArgs.argTypes,
                    range: request.range,
                    calleeName: request.calleeName,
                    explicitTypeArgs: request.explicitTypeArgs,
                    expectedType: request.expectedType,
                    implicitReceiverType: callableReferenceFunctionType ?? receiverTypeForResolution,
                    candidateArgumentTypes: extensionNestedCallTypes?.argumentTypesByCandidate ?? [:],
                    lambdaLiteralIndices: preparedArgs.lambdaLiteralIndices,
                    inputOnlyLambdaIndices: preparedArgs.inputOnlyLambdaIndices,
                    blockedLambdaRefinement: preparedArgs.blockedLambdaRefinement,
                    hasUnresolvableImplicitLambdaParameter: preparedArgs.hasUnresolvableImplicitLambdaParameter,
                    respectCallableScopeTiers: usesArraySortByScopeTiers(extensionCandidates),
                    primitiveDispatchReceiverAnchor: primitiveDispatchReceiverAnchor,
                    ctx: request.ctx
                )
                if let diagnostic = retried.diagnostic {
                    // An applicable lexical tier owns the error as well as
                    // successful calls. A legacy retry cannot resolve away
                    // ambiguity or a mismatched expected result in that tier.
                    if (callableReferenceFunctionType != nil && diagnostic.code == "KSWIFTK-SEMA-0003")
                        || hasOrdinaryExtensionTier
                    {
                        request.sema.diagnostics.emit(diagnostic)
                        return (
                            extensionCandidates, extensionArgs, retried,
                            driver.helpers.bindAndReturnErrorType(request.id, sema: request.sema)
                        )
                    }
                } else {
                    candidates = extensionCandidates
                    resolved = retried
                    selectedNestedCallTypes = extensionNestedCallTypes
                }
            }
        }

        if resolved.diagnostic == nil, let chosen = resolved.chosenCallee {
            let expectedTypes = selectedNestedCallExpectedTypes(
                selectedNestedCallTypes, resolved: resolved, args: request.args, ctx: request.ctx
            )
            for (index, expectedArgumentType) in expectedTypes.sorted(by: { $0.key < $1.key }) {
                recheckSelectedNestedArgumentDiagnostics(
                    in: request.ast.arena.exprRange(request.args[index].expr), sema: request.sema
                ) {
                    driver.inferExpr(
                        request.args[index].expr, ctx: request.ctx, locals: &locals,
                        expectedType: expectedArgumentType
                    )
                }
            }
            if !conditionalProbeErrors.isEmpty,
               let signature = request.sema.symbols.functionSignature(for: chosen)
            {
                let sema = request.sema
                let variables = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
                for (index, argument) in request.args.enumerated() {
                    guard let firstPassErrors = conditionalProbeErrors[argument.expr],
                          let parameter = resolved.parameterMapping[index],
                          let parameterType = contextualCallArgumentType(
                              argument, parameterIndex: parameter, in: signature, ctx: request.ctx
                          )
                    else { continue }
                    let expectedType = sema.types.substituteTypeParameters(
                        in: parameterType, substitution: resolved.substitutedTypeArguments, typeVarBySymbol: variables
                    )
                    guard !typeContainsErrorType(expectedType, sema: sema),
                          !request.ctx.resolver.containsTypeVariable(expectedType, typeVarBySymbol: variables, typeSystem: sema.types)
                    else { continue }
                    recheckSelectedNestedArgumentDiagnostics(
                        in: request.ast.arena.exprRange(argument.expr), sema: sema, firstPassErrors: firstPassErrors
                    ) {
                        var argumentContext = request.ctx
                        argumentContext.callArgumentExprBeingInferred = argument.expr
                        return driver.inferExpr(
                            argument.expr, ctx: argumentContext, locals: &locals, expectedType: expectedType
                        )
                    }
                }
            }
        }

        return (candidates, preparedArgs, resolved, nil)
    }
}
// swiftlint:enable cyclomatic_complexity file_length function_body_length
