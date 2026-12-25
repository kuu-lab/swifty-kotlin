// swiftlint:disable function_body_length cyclomatic_complexity

extension CallTypeChecker {
    func inferFlatMapTransformArgument(
        _ argumentExpr: ExprID,
        parameterTypes: [TypeID],
        expectedCallResultType: TypeID?,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings
    ) {
        let sema = ctx.sema
        let interner = ctx.interner
        var expectedElementType: TypeID?
        var expectedIsSequence = false
        var iterableCandidate: TypeID?
        var sequenceCandidate: TypeID?
        if let expectedCallResultType {
            let nonNullExpected = sema.types.makeNonNullable(expectedCallResultType)
            let elementType = extractIterableOrSequenceElementType(
                nonNullExpected, sema: sema, interner: interner
            )
            if elementType != sema.types.anyType {
                expectedElementType = elementType
                expectedIsSequence = isSequenceLikeType(
                    nonNullExpected, sema: sema, interner: interner
                )
                iterableCandidate = lookupStdlibSymbol(
                    "Iterable", symbols: sema.symbols, interner: interner
                ).map {
                    sema.types.make(.classType(ClassType(
                        classSymbol: $0,
                        args: [.invariant(elementType)],
                        nullability: .nonNull
                    )))
                }
                sequenceCandidate = lookupStdlibSymbol(
                    "Sequence", symbols: sema.symbols, interner: interner
                ).map {
                    sema.types.make(.classType(ClassType(
                        classSymbol: $0,
                        args: [.invariant(elementType)],
                        nullability: .nonNull
                    )))
                }
            }
        }
        let candidates = LeanMemberTransformInference.flatMapCandidates(
            expectedUseful: expectedElementType != nil,
            expectedSequence: expectedIsSequence,
            iterableAvailable: iterableCandidate != nil,
            sequenceAvailable: sequenceCandidate != nil
        ).map { candidate -> (type: TypeID, isFallback: Bool) in
            switch candidate {
            case .flatMapSequenceNonNull:
                guard let sequenceCandidate else {
                    preconditionFailure("Lean selected an unavailable Sequence candidate")
                }
                return (sequenceCandidate, false)
            case .flatMapIterableNonNull:
                guard let iterableCandidate else {
                    preconditionFailure("Lean selected an unavailable Iterable candidate")
                }
                return (iterableCandidate, false)
            case .flatMapAny:
                return (sema.types.anyType, true)
            case .firstNotNullNullableExpected, .firstNotNullFallback:
                preconditionFailure("Lean returned a firstNotNull candidate for flatMap")
            }
        }
        inferTransformArgument(
            argumentExpr,
            parameterTypes: parameterTypes,
            candidates: candidates,
            ctx: ctx,
            locals: &locals
        )
    }

    private func inferTransformArgument(
        _ argumentExpr: ExprID,
        parameterTypes: [TypeID],
        candidates: [(type: TypeID, isFallback: Bool)],
        ctx: TypeInferenceContext,
        locals: inout LocalBindings
    ) {
        let sema = ctx.sema
        guard candidates.last?.isFallback == true else {
            preconditionFailure("Lean member transform plan omitted its fallback candidate")
        }
        for candidate in candidates {
            let checkpoint = sema.diagnostics.checkpoint()
            var attemptLocals = locals
            let functionType = sema.types.make(.functionType(FunctionType(
                params: parameterTypes,
                returnType: candidate.type,
                isSuspend: false,
                nullability: .nonNull
            )))
            _ = driver.inferExpr(
                argumentExpr, ctx: ctx, locals: &attemptLocals, expectedType: functionType
            )
            let emittedError = sema.diagnostics.diagnostics
                .dropFirst(checkpoint)
                .contains { $0.severity == .error }
            if LeanMemberTransformInference.attemptAction(
                emittedError: emittedError,
                isFallback: candidate.isFallback
            ) == .accept {
                locals = attemptLocals
                return
            }
            sema.diagnostics.rollback(to: checkpoint)
        }
    }

    /// Early flatMap inference can infer a callback before it has selected a
    /// declaration. Never let that positional recovery invent a mapping for
    /// an unknown label or substitute its inferred arguments for explicit
    /// generic arguments that the ordinary solver must validate.
    func requiresDeclaredFlatMapCallShape(
        _ request: MemberCallInferenceRequest,
        receiverType: TypeID,
        locals: LocalBindings
    ) -> Bool {
        guard request.calleeName == request.knownNames.flatMap,
              !request.args.isEmpty || request.ast.arena.isExplicitCall(request.id)
        else { return false }
        // A typed callback already provides sufficient information for the
        // ordinary resolver to establish applicability without eagerly
        // inferring a contextual lambda. A stable function value can also
        // use the actual bundled declaration instead of positional recovery.
        let hasTypedCallback = if request.args.count == 1,
                                  case let .nameRef(name, _) = request.ast.arena.expr(request.args[0].expr),
                                  let local = locals[name],
                                  case .functionType = request.sema.types.kind(of: request.sema.types.makeNonNullable(local.type))
        {
            true
        } else {
            false
        }
        if hasApplicableScopedCollectionExtension(
            callID: request.id, named: request.calleeName, args: request.args,
            receiverType: receiverType, safeCall: request.safeCall, ctx: request.ctx,
            locals: locals, includesBundledDeclarations: hasTypedCallback, allowsTypedFunctionArguments: true
        ) {
            return true
        }
        // A source extension in the ordinary lexical tier must also own
        // contextual lambda inference. Compare only candidate call shape
        // here; let the normal resolver diagnose the selected lambda body.
        let hasContextualLambda = if request.ctx.builderInference == nil, request.args.count == 1,
                                      case .lambdaLiteral = request.ast.arena.expr(request.args[0].expr)
        {
            true
        } else { false }
        if hasContextualLambda {
            let receiver = request.safeCall
                ? request.sema.types.makeNonNullable(receiverType) : receiverType
            var candidates = request.ctx.scope.lookupMergingChain(request.calleeName)
            if let local = locals[request.calleeName] {
                candidates.append(local.symbol)
            }
            if request.ctx.filterByVisibility(candidates).visible.contains(where: { candidate in
                guard let symbol = request.sema.symbols.symbol(candidate),
                      let site = symbol.declSite,
                      driver.sourceManager?.origin(of: site.start.file) == .user,
                      !request.ctx.isCandidateBlockedByDslMarker(candidate),
                      !isHiddenByDeprecationOrVersionAnnotation(candidate, symbols: request.sema.symbols),
                      let declaredReceiver = request.sema.symbols.functionSignature(for: candidate)?.receiverType,
                      extensionSyntheticFallbackReceiverMatches(
                          callSiteReceiver: receiver, declaredReceiver: declaredReceiver, sema: request.sema
                      )
                else { return false }
                return extensionCandidateMatchesCallShape(
                    candidate, request: request, argumentTypes: [request.sema.types.anyType],
                    receiverType: receiver
                )
            }) {
                return true
            }
        }
        let potentiallyNullableReceiver = if case .typeParam = request.sema.types.kind(of: receiverType) {
            request.sema.types.canHoldNull(receiverType)
        } else {
            request.sema.types.nullability(of: receiverType) == .nullable
        }
        let directNullableReceiver = !request.safeCall && potentiallyNullableReceiver
        guard request.args.count != 1
                  || request.args.contains(where: { $0.label != nil || $0.isSpread })
                  || !request.explicitTypeArgs.isEmpty || directNullableReceiver || hasContextualLambda
        else { return false }
        // Probe only declaration existence for the nullable receiver's
        // non-null view. The subsequent ordinary call keeps the actual
        // nullable receiver and decides extension applicability.
        let receiver = if directNullableReceiver {
            request.sema.types.makeNonNullable(nonNullReceiverBoundsForCall(receiverType, sema: request.sema))
        } else if request.safeCall {
            request.sema.types.makeNonNullable(receiverType)
        } else {
            receiverType
        }
        let candidates = request.sema.symbols.lookupAll(
            fqName: request.knownNames.kotlinCollectionsPackage + [request.calleeName]
        ).compactMap { candidate -> (symbol: SymbolID, signature: FunctionSignature)? in
            guard request.sema.symbols.isSourceBackedSymbol(candidate),
                  let signature = request.sema.symbols.functionSignature(for: candidate),
                  let declaredReceiver = signature.receiverType,
                  extensionSyntheticFallbackReceiverMatches(
                      callSiteReceiver: receiver, declaredReceiver: declaredReceiver, sema: request.sema
                  )
            else { return nil }
            return (candidate, signature)
        }
        guard !candidates.isEmpty else { return false }
        if !request.explicitTypeArgs.isEmpty || directNullableReceiver {
            return true
        }
        if hasContextualLambda {
            let owners = candidates.compactMap { candidate in
                candidate.signature.receiverType.flatMap {
                    driver.helpers.nominalSymbol(of: $0, types: request.sema.types)
                }
            }
            // Ordinary lambda-return refinement is already sufficient within
            // one receiver-owner tier. Keep recovery for competing receiver
            // owners until refinement can revisit the less-specific tier.
            if owners.count == candidates.count, Set(owners).count == 1,
               candidates.count == 1 || candidates.contains(where: { candidate in
                   request.sema.symbols.annotations(for: candidate.symbol).contains {
                       KnownCompilerAnnotation.overloadResolutionByLambdaReturnType.matches($0.annotationFQName)
                   }
               })
            {
                return true
            }
        }
        return !candidates.contains { candidate in
            parameterMappingForCallArguments(request.args, in: candidate.signature, callRange: request.range, ctx: request.ctx) != nil
        }
    }

    func tryInferMemberCallEarlyReceiverSpecials(
        _ request: MemberCallInferenceRequest,
        receiverType: TypeID,
        locals: inout LocalBindings
    ) -> TypeID? {
        let flatMapMemberName = request.interner.resolve(request.calleeName)
        if flatMapMemberName == "flatMap",
           request.args.count == 1,
           !isSequenceLikeType(receiverType, sema: request.sema, interner: request.interner)
        {
            let classifier = receiverClassifier(sema: request.sema, interner: request.interner)
            let receiverIsListLike = classifier.isListLikeType(receiverType)
            // `flatMap` is only claimed for Collection-family receivers —
            // `Collection<T>`/`MutableCollection<T>` are routed into the
            // collection fast path which never binds `flatMap`, while plain
            // `Iterable<T>` receivers already resolve the right bundled
            // overload through regular overload resolution (claiming them
            // here would degrade the recorded lambda type to `(T) -> Any`).
            let claimableReceiver: Bool
            if receiverIsListLike {
                claimableReceiver = true
            } else {
                claimableReceiver = flatMapMemberName == "flatMap"
                    && classifier.isCollectionLikeType(receiverType)
                    && !classifier.isMapLikeCollectionType(receiverType)
                    && !classifier.isSetLikeType(receiverType)
                    && !classifier.isArrayLikeType(receiverType)
            }
            if claimableReceiver {
                let receiverElementType: TypeID = if case let .classType(classType) = request.sema.types.kind(
                    of: request.sema.types.makeNonNullable(receiverType)
                ), let firstArg = classType.args.first {
                    switch firstArg {
                    case let .invariant(type), let .in(type), let .out(type):
                        type
                    case .star:
                        request.sema.types.anyType
                    }
                } else {
                    request.sema.types.anyType
                }
                let lambdaParameterTypes = [receiverElementType]
                if let lambdaExpr = request.ast.arena.expr(request.args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                    request.sema.bindings.markCollectionHOFLambdaExpr(request.args[0].expr)
                }
                inferFlatMapTransformArgument(
                    request.args[0].expr,
                    parameterTypes: lambdaParameterTypes,
                    expectedCallResultType: request.expectedType,
                    ctx: request.ctx,
                    locals: &locals
                )
                let lambdaBodyType = inferredLambdaReturnType(
                    argExpr: request.args[0].expr,
                    ast: request.ast,
                    sema: request.sema
                )
                let transformIsFlattenable = flatMapTransformIsFlattenable(
                    lambdaArgExpr: request.args[0].expr,
                    returnType: lambdaBodyType,
                    ast: request.ast,
                    sema: request.sema,
                    interner: request.interner
                )
                let claimCall = if receiverIsListLike {
                    transformIsFlattenable
                        && !classifier.isConcreteListLikeType(lambdaBodyType)
                } else {
                    transformIsFlattenable
                }
                if claimCall,
                   let sourceCallee = sourceBackedIterableFlatMapOverload(
                       named: flatMapMemberName,
                       lambdaBodyType: lambdaBodyType,
                       sema: request.sema,
                       interner: request.interner
                   )
                {
                    let flattenedElementType = flatMapTransformElementType(
                        lambdaArgExpr: request.args[0].expr,
                        returnType: lambdaBodyType,
                        ast: request.ast,
                        sema: request.sema,
                        interner: request.interner
                    )
                    request.sema.bindings.bindCall(
                        request.id,
                        binding: CallBinding(
                            chosenCallee: sourceCallee,
                            substitutedTypeArguments: [receiverElementType, flattenedElementType],
                            parameterMapping: [0: 0]
                        )
                    )
                    request.sema.bindings.bindCallableTarget(request.id, target: .symbol(sourceCallee))
                    if let lambdaExpr = request.ast.arena.expr(request.args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                        request.sema.bindings.unmarkCollectionHOFLambdaExpr(request.args[0].expr)
                    }
                    let resultType: TypeID = if let listSymbol = lookupStdlibSymbol(
                        "List",
                        symbols: request.sema.symbols,
                        interner: request.interner
                    ) {
                        request.sema.types.make(.classType(ClassType(
                            classSymbol: listSymbol,
                            args: [.invariant(flattenedElementType)],
                            nullability: .nonNull
                        )))
                    } else {
                        request.sema.types.anyType
                    }
                    let finalType = request.safeCall ? request.sema.types.makeNullable(resultType) : resultType
                    request.sema.bindings.bindExprType(request.id, type: finalType)
                    return finalType
                }
                if let lambdaExpr = request.ast.arena.expr(request.args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                    request.sema.bindings.unmarkCollectionHOFLambdaExpr(request.args[0].expr)
                }
            }
        }
        if let result = tryInferKClassReceiverMemberCall(
            request.id, receiverType: receiverType, calleeName: request.calleeName, args: request.args,
            range: request.range, ctx: request.ctx,
            expectedType: request.expectedType, locals: &locals
        ) {
            return result
        }

        if request.args.isEmpty,
           case let .nameRef(receiverName, _) = request.ast.arena.expr(request.receiverID),
           locals[receiverName] == nil,
           !receiverQualifierIsTypeAlias(receiverID: request.receiverID, ctx: request.ctx),
           let ownerSymbol = request.sema.bindings.identifierSymbol(for: request.receiverID),
           let owner = request.sema.symbols.symbol(ownerSymbol),
           owner.kind == .class || owner.kind == .interface || owner.kind == .enumClass,
           let staticMember = resolveClassNameMemberValue(
               ownerNominalSymbol: ownerSymbol,
               memberName: request.calleeName,
               sema: request.sema
           ),
           !(request.ast.arena.isExplicitCall(request.id)
               && request.sema.symbols.symbol(staticMember.symbol)?.kind == .object)
        {
            if let memberSymbol = request.sema.symbols.symbol(staticMember.symbol),
               !request.ctx.visibilityChecker.isAccessible(
                   memberSymbol,
                   fromFile: request.ctx.currentFileID,
                   enclosingClass: request.ctx.enclosingClassSymbol
               )
            {
                driver.helpers.emitVisibilityError(
                    for: memberSymbol,
                    name: request.interner.resolve(request.calleeName),
                    range: request.range,
                    diagnostics: request.ctx.sema.diagnostics
                )
                return driver.helpers.bindAndReturnErrorType(request.id, sema: request.sema)
            }
            request.sema.bindings.bindIdentifier(request.id, symbol: staticMember.symbol)
            request.sema.bindings.bindExprType(request.id, type: staticMember.type)
            return staticMember.type
        }
        return nil
    }

    private func sourceBackedIterableFlatMapOverload(
        named memberName: String,
        lambdaBodyType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> SymbolID? {
        sourceBackedFlatMapOverload(
            named: memberName,
            family: .iterable,
            lambdaBodyType: lambdaBodyType,
            sema: sema,
            interner: interner
        )
    }

    private func sourceBackedFlatMapOverload(
        named memberName: String,
        family: LeanSourceBackedFlatMapOverloadPlanner.Family,
        lambdaBodyType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> SymbolID? {
        let namespace = switch family {
        case .sequence: "sequences"
        case .iterable: "collections"
        }
        let fqName = [
            interner.intern("kotlin"),
            interner.intern(namespace),
            interner.intern(memberName),
        ]
        let iterableFQName = [
            interner.intern("kotlin"),
            interner.intern("collections"),
            interner.intern("Iterable"),
        ]
        let classifier = receiverClassifier(sema: sema, interner: interner)
        let candidates = sema.symbols.lookupAll(fqName: fqName).map { candidate in
            let symbol = sema.symbols.symbol(candidate)
            let signature = sema.symbols.functionSignature(for: candidate)
            let transformFunctionType: FunctionType? = signature?.parameterTypes.first.flatMap { parameterType in
                guard case let .functionType(functionType) = sema.types.kind(of: parameterType) else {
                    return nil
                }
                return functionType
            }
            let receiverIsIterable: Bool = if let receiverType = signature?.receiverType,
                let (_, receiverSymbol) = resolveClassTypeSymbol(receiverType, sema: sema)
            {
                receiverSymbol.fqName == iterableFQName
            } else {
                false
            }
            return LeanSourceBackedFlatMapOverloadPlanner.Candidate(
                symbol: candidate,
                isFunction: symbol?.kind == .function,
                isSourceBacked: sema.symbols.isSourceBackedSymbol(candidate),
                hasSignature: signature != nil,
                parameterCount: signature?.parameterTypes.count ?? 0,
                hasReceiver: signature?.receiverType != nil,
                receiverIsIterable: receiverIsIterable,
                hasTransformFunction: transformFunctionType != nil,
                transformReturnsSequence: transformFunctionType.map {
                    classifier.isSequenceLikeType($0.returnType)
                } ?? false
            )
        }
        return LeanSourceBackedFlatMapOverloadPlanner.select(
            family: family,
            lambdaReturnsSequence: classifier.isSequenceLikeType(lambdaBodyType),
            candidates: candidates
        )
    }

    private func flatMapTransformIsFlattenable(
        lambdaArgExpr: ExprID,
        returnType: TypeID,
        ast: ASTModule,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        if isSequenceLikeType(returnType, sema: sema, interner: interner) {
            return true
        }
        if nominalRangeElementType(for: returnType, sema: sema, interner: interner) != nil {
            return true
        }
        if case let .lambdaLiteral(_, bodyExpr, _, _) = ast.arena.expr(lambdaArgExpr),
           sema.bindings.isRangeExpr(bodyExpr)
        {
            return true
        }
        return receiverClassifier(sema: sema, interner: interner).isIterableLikeType(returnType)
    }

    private func flatMapTransformElementType(
        lambdaArgExpr: ExprID,
        returnType: TypeID,
        ast: ASTModule,
        sema: SemaModule,
        interner: StringInterner
    ) -> TypeID {
        if let nominalElement = nominalRangeElementType(
            for: returnType, sema: sema, interner: interner
        ) {
            return nominalElement
        }
        let extracted = getCollectionElementType(returnType, sema: sema, interner: interner)
        if extracted != sema.types.anyType {
            return extracted
        }
        if case let .lambdaLiteral(_, bodyExpr, _, _) = ast.arena.expr(lambdaArgExpr),
           sema.bindings.isRangeExpr(bodyExpr)
        {
            return driver.helpers.rangeExprActualElementType(
                for: bodyExpr, bodyType: returnType, sema: sema, interner: interner
            )
        }
        return extracted
    }
}
