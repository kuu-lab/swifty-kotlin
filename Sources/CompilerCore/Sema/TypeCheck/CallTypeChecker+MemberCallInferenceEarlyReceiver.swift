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

    /// A known scalar is not a transform, and a mismatched arity may belong
    /// to a lexical overload. Do not fabricate a flatMap result for these
    /// shapes when bundled collection declarations are available.
    func requiresDeclaredCollectionFlatMapShape(
        args: [CallArgument], receiverType: TypeID, ctx: TypeInferenceContext
    ) -> Bool {
        let sema = ctx.sema
        let names = KnownCompilerNames(interner: ctx.interner)
        let nominalReceiver = resolveClassTypeSymbol(sema.types.makeNonNullable(receiverType), sema: sema)
        let isNominalSet = nominalReceiver?.classType.args.count == 1
            && nominalReceiver?.symbol.fqName == names.kotlinCollectionsSetFQName
        let isNominalList = nominalReceiver?.classType.args.count == 1
            && nominalReceiver?.symbol.fqName == names.kotlinCollectionsListFQName
        guard receiverClassifier(sema: sema, interner: ctx.interner).isConcreteListLikeType(receiverType)
            || isNominalSet
        else { return false }
        let candidates = sema.symbols.lookupAll(fqName: [
            ctx.interner.intern("kotlin"), ctx.interner.intern("collections"), names.flatMap,
        ])
        if args.count == 1 {
            guard let actual = sema.bindings.exprType(for: args[0].expr) else { return false }
            switch sema.types.kind(of: sema.types.makeNonNullable(actual)) {
            case .primitive:
                break
            case let .functionType(transform) where (isNominalSet || isNominalList)
                && ctx.ast.arena.expr(args[0].expr)?.isLambdaOrCallableRef == false:
                // Typed flattenable values need actual parameter and result
                // applicability, not a synthesized callback selection.
                let sequenceFQName = [
                    ctx.interner.intern("kotlin"), ctx.interner.intern("sequences"),
                    ctx.interner.intern("Sequence"),
                ]
                guard let actualReturn = resolveClassTypeSymbol(transform.returnType, sema: sema)?.symbol.fqName
                else { return false }
                let requiredReturn: [InternedString]
                let isNamedTransform: Bool = if case .nameRef = ctx.ast.arena.expr(args[0].expr) {
                    true
                } else {
                    false
                }
                if actualReturn == sequenceFQName && (isNominalSet || (isNominalList && isNamedTransform)) {
                    requiredReturn = sequenceFQName
                } else if isNamedTransform,
                          actualReturn == names.kotlinCollectionsIterableFQName
                              || actualReturn == names.kotlinCollectionsListFQName
                {
                    // Nominal List extends Collection/Iterable.
                    requiredReturn = names.kotlinCollectionsIterableFQName
                } else {
                    return false
                }
                return candidates.contains { candidate in
                    guard sema.symbols.isSourceBackedSymbol(candidate),
                          !sema.symbols.isSyntheticStubSymbol(candidate),
                          let signature = sema.symbols.functionSignature(for: candidate),
                          let receiver = signature.receiverType,
                          resolveClassTypeSymbol(receiver, sema: sema)?.symbol.fqName == names.kotlinCollectionsIterableFQName,
                          signature.parameterTypes.count == 1,
                          case let .functionType(parameter) = sema.types.kind(of: signature.parameterTypes[0])
                    else { return false }
                    return resolveClassTypeSymbol(parameter.returnType, sema: sema)?.symbol.fqName == requiredReturn
                }
            default:
                return false
            }
        }
        return candidates.contains {
            sema.symbols.isSourceBackedSymbol($0) && !sema.symbols.isSyntheticStubSymbol($0)
        }
    }

    func tryInferMemberCallEarlyReceiverSpecials(
        _ request: MemberCallInferenceRequest,
        receiverType: TypeID,
        locals: inout LocalBindings
    ) -> TypeID? {
        let flatMapMemberName = request.interner.resolve(request.calleeName)
        if (flatMapMemberName == "flatMap" || flatMapMemberName == "flatMapIndexed"),
           request.args.count == 1,
           isSequenceLikeType(receiverType, sema: request.sema, interner: request.interner)
        {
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
            let lambdaParameterTypes: [TypeID] = flatMapMemberName == "flatMapIndexed"
                ? [request.sema.types.intType, receiverElementType]
                : [receiverElementType]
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
            let flattenedElementType = flatMapTransformElementType(
                lambdaArgExpr: request.args[0].expr,
                returnType: lambdaBodyType,
                ast: request.ast,
                sema: request.sema,
                interner: request.interner
            )
            if let sourceCallee = sourceBackedSequenceFlatMapOverload(
                named: flatMapMemberName,
                lambdaBodyType: lambdaBodyType,
                sema: request.sema,
                interner: request.interner
            ) {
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
            } else if let owner = driver.helpers.nominalSymbol(
                of: request.sema.types.makeNonNullable(receiverType),
                types: request.sema.types
            ),
                let ownerSymbol = request.sema.symbols.symbol(owner)
            {
                let memberFQName = ownerSymbol.fqName + [request.calleeName]
                if let fallbackCallee = request.sema.symbols.lookupAll(fqName: memberFQName).first(where: { candidate in
                    guard let symbol = request.sema.symbols.symbol(candidate),
                          symbol.kind == .function,
                          request.sema.symbols.parentSymbol(for: candidate) == owner,
                          let signature = request.sema.symbols.functionSignature(for: candidate)
                    else {
                        return false
                    }
                    return signature.parameterTypes.count == 1
                }) {
                    request.sema.bindings.bindCall(
                        request.id,
                        binding: CallBinding(
                            chosenCallee: fallbackCallee,
                            substitutedTypeArguments: [],
                            parameterMapping: [0: 0]
                        )
                    )
                    request.sema.bindings.bindCallableTarget(request.id, target: .symbol(fallbackCallee))
                }
            }
            request.sema.bindings.markCollectionExpr(request.id)
            let resultType = makeSyntheticSequenceType(
                symbols: request.sema.symbols,
                types: request.sema.types,
                interner: request.interner,
                elementType: flattenedElementType
            )
            let finalType = request.safeCall ? request.sema.types.makeNullable(resultType) : resultType
            request.sema.bindings.bindExprType(request.id, type: finalType)
            return finalType
        }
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
                if requiresDeclaredCollectionFlatMapShape(
                    args: request.args, receiverType: receiverType, ctx: request.ctx
                ) {
                    return nil
                }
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

    private func sourceBackedSequenceFlatMapOverload(
        named memberName: String,
        lambdaBodyType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> SymbolID? {
        sourceBackedFlatMapOverload(
            named: memberName,
            family: .sequence,
            lambdaBodyType: lambdaBodyType,
            sema: sema,
            interner: interner
        )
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
