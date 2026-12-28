// swiftlint:disable file_length function_body_length cyclomatic_complexity

extension CallTypeChecker.MemberCallCollectionFlowContext {
    private func requiresDeclaredCollectionSelectorAggregateShape() -> Bool {
        let isNominalSet: Bool = {
            guard let (classType, symbol) = resolveClassTypeSymbol(receiverType, sema: sema)
            else { return false }
            return classType.args.count == 1 && symbol.fqName == knownNames.kotlinCollectionsSetFQName
        }()
        guard receiverClassifier.isConcreteListLikeType(receiverType) || isNominalSet
        else { return false }
        // sumOf has return-type overloads needing existing selector inference.
        // For sumBy/sumByDouble the declared selector signature suffices for
        // non-lambda values. All three must resolve unusual arity normally.
        if args.count == 1,
           calleeName == knownNames.sumOf || ast.arena.expr(args[0].expr)?.isLambdaOrCallableRef == true
        {
            return false
        }
        return sema.symbols.lookupAll(fqName: [
            interner.intern("kotlin"), interner.intern("collections"), calleeName,
        ]).contains {
            sema.symbols.isSourceBackedSymbol($0) && !sema.symbols.isSyntheticStubSymbol($0)
        }
    }

    func inferCollectionHOFSumAndMiscCases(locals: inout LocalBindings) -> TypeID? {
        switch calleeName {
        case knownNames.zipWithNext:
            if args.isEmpty {
                // The declared pair overload has one receiver type parameter.
                // Resolve explicit arguments against that declaration rather
                // than silently yielding Any and losing the selected symbol.
                guard explicitTypeArgs.isEmpty else {
                    didReturnNil = true
                    return nil
                }
                if let pairSymbol = sema.symbols.lookupByShortName(interner.intern("Pair")).first {
                    let pairType = sema.types.make(.classType(ClassType(
                        classSymbol: pairSymbol,
                        args: [.invariant(collectionElementType), .invariant(collectionElementType)],
                        nullability: .nonNull
                    )))
                    if isSequenceReceiver {
                        resultType = makeSyntheticSequenceType(
                            symbols: sema.symbols,
                            types: sema.types,
                            interner: interner,
                            elementType: pairType
                        )
                        _ = bindBundledSequenceSourceIfAvailable(
                            resultType: resultType,
                            overrideTypeArguments: [collectionElementType]
                        , locals: &locals)
                    } else if let listSymbol = sema.symbols.lookupByShortName(interner.intern("List")).first {
                        resultType = sema.types.make(.classType(ClassType(
                            classSymbol: listSymbol,
                            args: [.invariant(pairType)],
                            nullability: .nonNull
                        )))
                    } else {
                        resultType = sema.types.anyType
                    }
                } else {
                    resultType = sema.types.anyType
                }
                if !isSequenceReceiver, !isRangeReceiver {
                    _ = bindBundledIterableSourceFunction(
                        typeArguments: [collectionElementType],
                        enforceTypeParameterCount: true,
                        matchingReceiverElementType: collectionElementType,
                        allowNominalIterableReceiver: true,
                        allowCollectionReceiver: true
                    )
                }
            } else {
                // Neither stdlib overload takes multiple value arguments.
                // A lexical overload may, so ordinary resolution must decide.
                guard args.count == 1 else {
                    didReturnNil = true
                    return nil
                }
                guard explicitTypeArgs.count <= 1 else {
                    // The declared transform overload has both receiver and
                    // result type parameters. A named function value needs
                    // ordinary applicability, not a fabricated Any result.
                    if explicitTypeArgs.count == 2,
                       case .nameRef = ast.arena.expr(args[0].expr),
                       hasDeclaredZipTransformOverload()
                    {
                        didReturnNil = true
                        return nil
                    }
                    sema.bindings.bindExprType(id, type: sema.types.anyType)
                    return sema.types.anyType
                }
                let lambdaReturnType = resolvedExplicitTypeArgument(at: 0, in: explicitTypeArgs) ?? sema.types.nullableAnyType
                let lambdaExpectedType = sema.types.make(.functionType(FunctionType(
                    params: [collectionElementType, collectionElementType],
                    returnType: lambdaReturnType
                )))
                if let lambdaExpr = ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                    sema.bindings.markCollectionHOFLambdaExpr(args[0].expr)
                }
                let actualArgumentType = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: lambdaExpectedType)
                // A known primitive cannot be a binary transform. An already
                // typed named function value also needs ordinary applicability
                // for parameter types/arity and lexical overloads. Contextual
                // literals and references keep their existing inference path.
                let requiresDeclaredValueApplicability: Bool = switch sema.types.kind(
                    of: sema.types.makeNonNullable(actualArgumentType)
                ) {
                case .primitive:
                    true
                case .functionType:
                    if case .nameRef = ast.arena.expr(args[0].expr) { true } else { false }
                default:
                    false
                }
                if explicitTypeArgs.isEmpty,
                   requiresDeclaredValueApplicability,
                   hasDeclaredZipTransformOverload(allowNominalSet: true)
                {
                    didReturnNil = true
                    return nil
                }
                let bodyType = resolvedExplicitTypeArgument(at: 0, in: explicitTypeArgs)
                    ?? inferredLambdaReturnType(argExpr: args[0].expr, ast: ast, sema: sema)
                if isSequenceReceiver {
                    resultType = makeSyntheticSequenceType(
                        symbols: sema.symbols,
                        types: sema.types,
                        interner: interner,
                        elementType: bodyType
                    )
                } else if let listSymbol = sema.symbols.lookupByShortName(interner.intern("List")).first {
                    resultType = sema.types.make(.classType(ClassType(
                        classSymbol: listSymbol,
                        args: [.invariant(bodyType)],
                        nullability: .nonNull
                    )))
                } else {
                    resultType = sema.types.anyType
                }
                let didBindIterableSource = !isSequenceReceiver && bindBundledIterableSourceFunction(
                    typeArguments: [collectionElementType, bodyType],
                    enforceTypeParameterCount: true,
                    matchingReceiverElementType: collectionElementType,
                    allowNominalIterableReceiver: true,
                    allowCollectionReceiver: true)
                if didBindIterableSource,
                   let lambdaExpr = ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef
                {
                    sema.bindings.unmarkCollectionHOFLambdaExpr(args[0].expr)
                }
            }

        case knownNames.sumOf:
            if requiresDeclaredCollectionSelectorAggregateShape() {
                didReturnNil = true
                return nil
            }
            // Collection<T>, MutableCollection<T>, and MutableSet<T> inherit the Iterable sumOf overloads.
            // Scalar literals and stable function values of the wrong arity need ordinary applicability.
            // Preserve contextual and unary typed selector inference.
            let selectorHandoff: (required: Bool, namedFunction: SymbolID?) = if args.count != 1 {
                (true, nil)
            } else {
                switch ast.arena.expr(args[0].expr) {
                case .intLiteral, .boolLiteral: (true, nil)
                case let .nameRef(argumentName, _):
                    if isCollectionReceiver, !isSequenceReceiver, !isMapReceiver, !isArrayReceiver, !isRangeReceiver,
                       explicitTypeArgs.isEmpty, ctx.builderInference == nil,
                       argumentName != knownNames.thisName,
                       let local = locals[argumentName], local.isInitialized, !local.isMutable,
                       !locals.delegatedLocalSymbols.contains(local.symbol),
                       case let .functionType(function) = sema.types.kind(of: local.type),
                       function.nullability == .nonNull, !function.isSuspend, !function.isCallableReference,
                       function.receiver == nil, function.contextReceivers.isEmpty, function.throws.isEmpty,
                       function.params.count != 1
                    {
                        (true, local.symbol)
                    } else {
                        (false, nil)
                    }
                default: (false, nil)
                }
            }
            let requiresDeclaredSelector = selectorHandoff.required
            let isSingleNonContextualSelectorArgument = args.count == 1 && requiresDeclaredSelector
            if requiresDeclaredSelector, isCollectionReceiver, (!isListReceiver || isSingleNonContextualSelectorArgument),
               (!isSetReceiver || receiverClassification.isMutableSetReceiver || isSingleNonContextualSelectorArgument),
               !isSequenceReceiver, !isMapReceiver, !isArrayReceiver, !isRangeReceiver,
               let (receiver, owner) = resolveClassTypeSymbol(receiverType, sema: sema),
               receiver.args.count == 1,
               ((!isSetReceiver
                   && (owner.fqName == knownNames.kotlinCollectionsCollectionFQName
                       || owner.fqName == knownNames.kotlinCollectionsMutableCollectionFQName
                       || (isSingleNonContextualSelectorArgument
                           && (owner.fqName == knownNames.kotlinCollectionsListFQName
                               || owner.fqName == knownNames.kotlinCollectionsMutableListFQName))))
                   || (isSetReceiver
                       && (owner.fqName == knownNames.kotlinCollectionsMutableSetFQName
                           || (isSingleNonContextualSelectorArgument && owner.fqName == knownNames.kotlinCollectionsSetFQName)))),
               (selectorHandoff.namedFunction.map { symbolID in
                   guard let symbol = ctx.cachedSymbol(symbolID) else { return false }
                   return symbol.kind == .local || symbol.kind == .valueParameter
               } ?? true),
               sema.symbols.lookupAll(fqName: knownNames.kotlinCollectionsPackage + [calleeName]).contains(where: { candidate in
                   guard sema.symbols.isSourceBackedSymbol(candidate),
                         !sema.symbols.isSyntheticStubSymbol(candidate),
                         let signature = sema.symbols.functionSignature(for: candidate),
                         let declaredReceiver = signature.receiverType,
                         resolveClassTypeSymbol(declaredReceiver, sema: sema)?.symbol.fqName == knownNames.kotlinCollectionsIterableFQName,
                         signature.parameterTypes.count == 1,
                         case .functionType = sema.types.kind(of: signature.parameterTypes[0])
                   else { return false }
                   return true
               })
            {
                didReturnNil = true
                return nil
            }
            guard args.count == 1 else {
                sema.bindings.bindExprType(id, type: sema.types.anyType)
                return sema.types.anyType
            }
            if let iterableSumOfType = bindBundledIterableSumOfSource(locals: &locals) {
                resultType = iterableSumOfType
                break
            }
            let isListSumOf = receiverClassifier.isConcreteListLikeType(receiverType) || isListFactoryReceiver
            let isSequenceSumOf = isSequenceReceiver
            let lambdaExpectedType = sema.types.make(.functionType(FunctionType(
                params: [collectionElementType],
                returnType: (isListSumOf || isSequenceSumOf) ? sema.types.anyType : sema.types.intType
            )))
            if let lambdaExpr = ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                sema.bindings.markCollectionHOFLambdaExpr(args[0].expr)
            }
            _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: lambdaExpectedType)
            let selectorType = (isListSumOf || isSequenceSumOf)
                ? inferredLambdaReturnType(argExpr: args[0].expr, ast: ast, sema: sema)
                : sema.types.intType
            // BUG-256 sibling: List<T>.sumOf only has Int/Long/Double
            // concrete overloads (ListAggregateHOF.kt); UInt/ULong
            // selectors have no concrete List overload and must fall
            // back to the generic Iterable<T>.sumOf family below
            // instead of being silently arity-matched onto the wrong
            // (Int) overload.
            let supportedListSumOfType = selectorType == sema.types.intType
                || selectorType == sema.types.longType
                || selectorType == sema.types.doubleType
            let selectorHasIterableSumOfOverload = supportedListSumOfType
                || selectorType == sema.types.uintType
                || selectorType == sema.types.ulongType
            if isSequenceReceiver {
                guard let sequenceSumOfType = bindSequenceSumOfSourceForSelectorType(
                    selectorReturnType: selectorType
                ) else {
                    ctx.sema.diagnostics.error(
                        "KSWIFTK-SEMA-0024",
                        "No viable overload found for call.",
                        range: ast.arena.exprRange(id)
                    )
                    let failedType = safeCall
                        ? sema.types.makeNullable(sema.types.errorType)
                        : sema.types.errorType
                    sema.bindings.bindExprType(id, type: failedType)
                    return failedType
                }
                resultType = sequenceSumOfType
                if case .lambdaLiteral = ast.arena.expr(args[0].expr) {
                    sema.bindings.bindExprType(
                        args[0].expr,
                        type: sema.types.make(.functionType(FunctionType(
                            params: [collectionElementType],
                            returnType: selectorType,
                            isSuspend: false,
                            nullability: .nonNull
                        )))
                    )
                }
                if let lambdaExpr = ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                    sema.bindings.unmarkCollectionHOFLambdaExpr(args[0].expr)
                }
            } else {
                // KUU-1358: upstream exposes only the
                // Int/Long/Double/UInt/ULong selector overloads, so a
                // selector return type outside that family (Float,
                // String, Any, ...) has no viable overload and upstream
                // rejects the call. Arity-matching the first (Int)
                // List.sumOf overload instead silently accumulated the
                // boxed selector result as Int bits and printed garbage.
                if isListSumOf,
                   !selectorHasIterableSumOfOverload,
                   selectorType != sema.types.errorType
                {
                    ctx.sema.diagnostics.error(
                        "KSWIFTK-SEMA-0024",
                        "No viable overload found for call.",
                        range: ast.arena.exprRange(id)
                    )
                    let failedType = safeCall
                        ? sema.types.makeNullable(sema.types.errorType)
                        : sema.types.errorType
                    sema.bindings.bindExprType(id, type: failedType)
                    return failedType
                }
                resultType = isListSumOf && selectorHasIterableSumOfOverload
                    ? selectorType
                    : sema.types.intType
                if isListSumOf,
                   selectorHasIterableSumOfOverload,
                   case .lambdaLiteral = ast.arena.expr(args[0].expr)
                {
                    // The temporary Any return type above supplies the lambda's
                    // input type while its body is inferred. Restore the
                    // concrete selector type before KIR lowering so the closure
                    // ABI remains raw for primitive results such as Double.
                    sema.bindings.bindExprType(
                        args[0].expr,
                        type: sema.types.make(.functionType(FunctionType(
                            params: [collectionElementType],
                            returnType: selectorType,
                            isSuspend: false,
                            nullability: .nonNull
                        )))
                    )
                }
                var didBindSource = bindBundledListSourceFunction(
                    typeArguments: [collectionElementType],
                    matchingParameterType: isListSumOf && selectorHasIterableSumOfOverload
                        ? sema.types.make(.functionType(FunctionType(
                            params: [collectionElementType],
                            returnType: selectorType
                        )))
                        : nil
                )
                if !didBindSource,
                   isListSumOf,
                   !supportedListSumOfType,
                   selectorHasIterableSumOfOverload,
                   bindIterableSumOfSourceForSelectorType(
                       collectionElementType: collectionElementType,
                       selectorReturnType: selectorType
                   ) != nil
                {
                    didBindSource = true
                }
                if didBindSource,
                   let lambdaExpr = ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef
                {
                    sema.bindings.unmarkCollectionHOFLambdaExpr(args[0].expr)
                }
            }

        case knownNames.mapTo, knownNames.mapIndexedTo, knownNames.mapNotNullTo, knownNames.flatMapTo, knownNames.flatMapIndexedTo:
            guard args.count == 2 else {
                ctx.sema.diagnostics.error(
                    "KSWIFTK-SEMA-0024",
                    "\(calleeStr)() expects 2 arguments (destination and a lambda), but \(args.count) were supplied.",
                    range: ast.arena.exprRange(id)
                )
                return driver.helpers.bindAndReturnErrorType(id, sema: sema)
            }
            let destinationType = sema.bindings.exprTypes[args[0].expr] ?? sema.types.anyType
            let isIndexed = calleeName == knownNames.mapIndexedTo || calleeName == knownNames.flatMapIndexedTo
            let isMapNotNullTo = calleeName == knownNames.mapNotNullTo
            let lambdaExpectedType = sema.types.make(.functionType(FunctionType(
                params: isIndexed ? [sema.types.intType, collectionElementType] : [collectionElementType],
                returnType: isMapNotNullTo ? sema.types.nullableAnyType : sema.types.anyType
            )))
            if let lambdaExpr = ast.arena.expr(args[1].expr), lambdaExpr.isLambdaOrCallableRef {
                sema.bindings.markCollectionHOFLambdaExpr(args[1].expr)
            }
            _ = driver.inferExpr(args[1].expr, ctx: ctx, locals: &locals, expectedType: lambdaExpectedType)
            let rawReturnType = inferredLambdaReturnType(argExpr: args[1].expr, ast: ast, sema: sema)
            let resultElementType: TypeID
            if calleeName == knownNames.flatMapTo || calleeName == knownNames.flatMapIndexedTo {
                resultElementType = extractListElementType(rawReturnType, sema: sema, interner: interner)
            } else if isMapNotNullTo {
                resultElementType = sema.types.makeNonNullable(rawReturnType)
            } else {
                resultElementType = rawReturnType
            }
            resultType = destinationType
            if bindBundledListSourceFunction(typeArguments: [collectionElementType, resultElementType, destinationType]) {
                if let lambdaExpr = ast.arena.expr(args[1].expr), lambdaExpr.isLambdaOrCallableRef {
                    sema.bindings.unmarkCollectionHOFLambdaExpr(args[1].expr)
                }
            }

        // The original single-switch `default:` assigned `anyType`. Because the
        // switch is split across three methods, a callee handled by an earlier
        // segment must not fall into this default and clobber `resultType`.
        // Unhandled callees are normalized in inferCollectionHOFSpecial after
        // all segments run.
        default:
            break
        }
        return nil
    }

    private func hasDeclaredZipTransformOverload(allowNominalSet: Bool = false) -> Bool {
        guard let (receiverClass, receiverSymbol) = resolveClassTypeSymbol(receiverType, sema: sema),
              receiverClass.args.count == 1
        else { return false }
        let kotlin = interner.intern("kotlin")
        let sequencePackage = interner.intern("sequences")
        let sequenceFQName = [kotlin, sequencePackage, interner.intern("Sequence")]
        let isNominalSequence = receiverSymbol.fqName == sequenceFQName
        let isNominalList = receiverSymbol.fqName == knownNames.kotlinCollectionsListFQName
        let isNominalSet = allowNominalSet && receiverSymbol.fqName == knownNames.kotlinCollectionsSetFQName
        guard isNominalList || isNominalSequence || isNominalSet else { return false }
        let package = isNominalSequence ? sequencePackage : interner.intern("collections")
        return sema.symbols.lookupAll(fqName: [kotlin, package, calleeName]).contains { candidate in
            guard sema.symbols.isSourceBackedSymbol(candidate),
                  !sema.symbols.isSyntheticStubSymbol(candidate),
                  let signature = sema.symbols.functionSignature(for: candidate),
                  signature.typeParameterSymbols.count == 2,
                  signature.parameterTypes.count == 1,
                  case let .functionType(transform) = sema.types.kind(of: signature.parameterTypes[0])
            else { return false }
            return transform.params.count == 2
        }
    }
}

// swiftlint:enable cyclomatic_complexity file_length function_body_length
