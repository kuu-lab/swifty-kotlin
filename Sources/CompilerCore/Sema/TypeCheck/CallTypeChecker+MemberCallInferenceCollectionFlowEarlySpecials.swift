// swiftlint:disable file_length function_body_length cyclomatic_complexity

extension CallTypeChecker.MemberCallCollectionFlowContext {
    func inferIterableDropFamilySpecial(locals: inout LocalBindings) -> TypeID? {
        if isIterableDropFamily {
            let collectionElementType = resolvedCollectionElementType(
                receiverID: receiverID,
                receiverType: receiverType,
                sema: sema,
                interner: interner,
                ctx: ctx)
            guard args.count == 1 else {
                didReturnNil = true
                return nil
            }

            let listSymbol = lookupStdlibSymbol("List", symbols: sema.symbols, interner: interner)
            let resultType = if let listSymbol {
                sema.types.make(.classType(ClassType(
                    classSymbol: listSymbol,
                    args: [.invariant(collectionElementType)],
                    nullability: .nonNull
                )))
            } else {
                sema.types.anyType
            }
            let didBindSource: Bool
            if calleeName == knownNames.drop {
                _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: sema.types.intType)
                didBindSource = bindBundledListSourceFunction(typeArguments: [collectionElementType])
                    || bindBundledIterableSourceFunction(typeArguments: [collectionElementType])
            } else {
                let predicateType = sema.types.make(.functionType(FunctionType(
                    params: [collectionElementType],
                    returnType: sema.types.booleanType
                )))
                if let lambdaExpr = ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                    sema.bindings.markCollectionHOFLambdaExpr(args[0].expr)
                }
                _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: predicateType)
                didBindSource = bindBundledListSourceFunction(typeArguments: [collectionElementType])
                    || bindBundledIterableSourceFunction(typeArguments: [collectionElementType])
                if didBindSource,
                   let lambdaExpr = ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef
                {
                    sema.bindings.unmarkCollectionHOFLambdaExpr(args[0].expr)
                }
            }
            guard didBindSource else {
                didReturnNil = true
                return nil
            }
            sema.bindings.markCollectionExpr(id)

            let finalType = safeCall ? sema.types.makeNullable(resultType) : resultType
            sema.bindings.bindExprType(id, type: finalType)
            return finalType
        }
        return nil
    }

    func inferIterableElementFamilySpecial(locals: inout LocalBindings) -> TypeID? {
        let plan = requireLeanResult(LeanParser.iterableElementPlan(
            calleeName: calleeStr,
            isSequenceReceiver: isSequenceReceiver,
            isCollectionReceiver: isCollectionReceiver,
            isIterableReceiver: isIterableReceiver,
            argumentCount: args.count,
            safeCall: safeCall
        ))
        guard plan.applies else {
            return nil
        }
        let collectionElementType = resolvedCollectionElementType(
            receiverID: receiverID,
            receiverType: receiverType,
            sema: sema,
            interner: interner,
            ctx: ctx)
        guard plan.arityAccepted, args.count == plan.expectedArgumentCount else {
            didReturnNil = true
            return nil
        }
        _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: sema.types.intType)
        if plan.defaultLambdaShape == .intToElement {
            let defaultValueType = sema.types.make(.functionType(FunctionType(
                params: [sema.types.intType],
                returnType: collectionElementType
            )))
            _ = driver.inferExpr(
                args[1].expr,
                ctx: ctx,
                locals: &locals,
                expectedType: defaultValueType
            )
        }
        let didBindSource: Bool
        switch plan.sourceBindPolicy {
        case .listThenIterable:
            didBindSource = bindBundledListSourceFunction(typeArguments: [collectionElementType])
                || bindBundledIterableSourceFunction(typeArguments: [collectionElementType])
        case .none:
            didBindSource = false
        }
        guard didBindSource else {
            didReturnNil = true
            return nil
        }
        if plan.unmarkHOFArgumentsAfterBind {
            for argument in args
            where ast.arena.expr(argument.expr)?.isLambdaOrCallableRef == true {
                sema.bindings.unmarkCollectionHOFLambdaExpr(argument.expr)
            }
        }
        sema.bindings.markCollectionExpr(id)
        let finalType = plan.wrapResultForSafeCall
            ? sema.types.makeNullable(collectionElementType)
            : collectionElementType
        sema.bindings.bindExprType(id, type: finalType)
        return finalType
    }

    func inferMutableListMemberSpecial(locals: inout LocalBindings) -> TypeID? {
        // KSP-1021: MutableList source extensions share names with retained
        // synthetic member fallbacks. Bind the exact source overload before the
        // generic collection/member resolver can select the fallback by name and
        // arity alone. The mutable receiver check also keeps List.asReversed()
        // read-only when the static receiver is only List<T>.
        let isMutableListPredicateName = calleeName == knownNames.removeAll || calleeName == knownNames.retainAll
        let hasMutableListPredicateArgument = args.count == 1
            && (ast.arena.expr(args[0].expr)?.isLambdaOrCallableRef ?? false)
        let isJVMSequencedCollectionMember = driver.compilationContext?.options.emit.isJVM == true
            && (calleeName == knownNames.removeFirst || calleeName == knownNames.removeLast)
        if isMutableListReceiver,
           !isJVMSequencedCollectionMember,
           (!isMutableListPredicateName || hasMutableListPredicateArgument),
           [
               knownNames.asReversed, knownNames.remove, knownNames.removeFirst, knownNames.removeFirstOrNull,
               knownNames.removeLast, knownNames.removeLastOrNull, knownNames.removeAll, knownNames.retainAll,
               knownNames.reverse, knownNames.shuffle,
           ].contains(calleeName)
        {
            let elementType = resolvedCollectionElementType(
                receiverID: receiverID,
                receiverType: receiverType,
                sema: sema,
                interner: interner,
                ctx: ctx)
            let mutableSourceArguments: [TypeID] = [elementType]
            let bound: Bool
            let resultType: TypeID

            switch calleeName {
            case knownNames.asReversed where args.isEmpty:
                bound = bindBundledListSourceFunction(
                    typeArguments: mutableSourceArguments,
                    requireMutableListReceiver: true
                )
                resultType = receiverType
            case knownNames.remove where args.count == 1 && args[0].label == knownNames.indexLabel:
                _ = driver.inferExpr(
                    args[0].expr,
                    ctx: ctx,
                    locals: &locals,
                    expectedType: sema.types.intType
                )
                bound = bindBundledListSourceFunction(
                    typeArguments: mutableSourceArguments,
                    requireMutableListReceiver: true
                )
                resultType = elementType
            case knownNames.removeFirst where args.isEmpty,
                 knownNames.removeLast where args.isEmpty:
                bound = bindBundledListSourceFunction(
                    typeArguments: mutableSourceArguments,
                    requireMutableListReceiver: true
                )
                resultType = elementType
            case knownNames.removeFirstOrNull where args.isEmpty,
                 knownNames.removeLastOrNull where args.isEmpty:
                bound = bindBundledListSourceFunction(
                    typeArguments: mutableSourceArguments,
                    requireMutableListReceiver: true
                )
                resultType = sema.types.makeNullable(elementType)
            case knownNames.removeAll where args.count == 1,
                 knownNames.retainAll where args.count == 1:
                let predicateType = sema.types.make(.functionType(FunctionType(
                    params: [elementType],
                    returnType: sema.types.booleanType
                )))
                if let argExpr = ast.arena.expr(args[0].expr), argExpr.isLambdaOrCallableRef {
                    sema.bindings.markCollectionHOFLambdaExpr(args[0].expr)
                }
                _ = driver.inferExpr(
                    args[0].expr,
                    ctx: ctx,
                    locals: &locals,
                    expectedType: predicateType
                )
                bound = bindBundledListSourceFunction(
                    typeArguments: mutableSourceArguments,
                    matchingParameterType: predicateType,
                    requireMutableListReceiver: true
                )
                if bound, let argExpr = ast.arena.expr(args[0].expr), argExpr.isLambdaOrCallableRef {
                    sema.bindings.unmarkCollectionHOFLambdaExpr(args[0].expr)
                }
                resultType = sema.types.booleanType
            case knownNames.reverse where args.isEmpty:
                bound = bindBundledListSourceFunction(
                    typeArguments: mutableSourceArguments,
                    requireMutableListReceiver: true
                )
                resultType = sema.types.unitType
            case knownNames.shuffle where args.isEmpty || args.count == 1:
                if let randomArg = args.first {
                    _ = driver.inferExpr(randomArg.expr, ctx: ctx, locals: &locals)
                }
                bound = bindBundledListSourceFunction(
                    typeArguments: mutableSourceArguments,
                    requireMutableListReceiver: true
                )
                resultType = sema.types.unitType
            default:
                didReturnNil = true
                return nil
            }

            guard bound else { didReturnNil = true; return nil }
            let finalType = safeCall ? sema.types.makeNullable(resultType) : resultType
            sema.bindings.bindExprType(id, type: finalType)
            return finalType
        }
        return nil
    }

    func inferAsFlowMemberSpecial(locals _: inout LocalBindings) -> TypeID? {
        if calleeName == knownNames.asFlow,
           args.isEmpty,
           !isMapReceiver,
           isCollectionReceiver || isSequenceReceiver
        {
            let elementType = if isCollectionReceiver {
                resolvedCollectionElementType(
                    receiverID: receiverID,
                    receiverType: receiverType,
                    sema: sema,
                    interner: interner,
                    ctx: ctx)
            } else {
                sema.types.anyType
            }
            let asFlowFQName = [
                interner.intern("kotlinx"),
                interner.intern("coroutines"),
                interner.intern("flow"),
                calleeName,
            ]
            if isCollectionReceiver || isSequenceReceiver,
               let chosenCallee = sema.symbols.lookupAll(fqName: asFlowFQName).first(where: { candidate in
                   guard let symbol = sema.symbols.symbol(candidate),
                         symbol.kind == .function,
                         sema.symbols.isSourceBackedSymbol(candidate),
                         let signature = sema.symbols.functionSignature(for: candidate),
                         signature.parameterTypes.isEmpty,
                         let declaredReceiver = signature.receiverType
                   else {
                       return false
                   }
                   return extensionSyntheticFallbackReceiverMatches(
                       callSiteReceiver: receiverType,
                       declaredReceiver: declaredReceiver,
                       sema: sema
                   )
               })
            {
                sema.bindings.bindCall(id, binding: CallBinding(
                    chosenCallee: chosenCallee,
                    substitutedTypeArguments: [elementType],
                    parameterMapping: [:]
                ))
                sema.bindings.bindCallableTarget(id, target: .symbol(chosenCallee))
            }
            sema.bindings.markFlowExpr(id)
            sema.bindings.bindFlowElementType(elementType, forExpr: id)
            let resultType = driver.helpers.makeFlowType(
                elementType: elementType,
                sema: sema,
                interner: interner
            ) ?? sema.types.anyType
            let finalType = safeCall ? sema.types.makeNullable(resultType) : resultType
            sema.bindings.bindExprType(id, type: finalType)
            return finalType
        }
        return nil
    }

    func inferZipMemberSpecial(locals: inout LocalBindings) -> TypeID? {
        if calleeName == knownNames.zip,
           !isSequenceReceiver,
           isCollectionReceiver,
           !isMapReceiver,
           !args.isEmpty
        {
            let collectionElementType = resolvedCollectionElementType(
                receiverID: receiverID,
                receiverType: receiverType,
                sema: sema,
                interner: interner,
                ctx: ctx)
            // The bundled `zip` overloads take `other: Iterable<R>` /
            // `Array<out R>` (plus an optional `(T, R) -> V` transform). A
            // first argument whose type provably has a different shape — e.g.
            // a function type — cannot match them, so this fast path must not
            // shadow a same-named user extension that ordinary overload
            // resolution can still pick (KUU-4108). Lambda and callable
            // references are always function-typed; bail before context-free
            // inference can pin their parameters to a meaningless shape.
            let otherExprNode = ast.arena.expr(args[0].expr)
            if otherExprNode?.isLambdaOrCallableRef == true {
                return nil
            }
            let otherType = sema.bindings.exprTypes[args[0].expr]
                ?? driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals)
            let nonNullOtherType = sema.types.makeNonNullable(otherType)
            let iterableSymbol = sema.symbols.lookupNominal(
                fqName: knownNames.kotlinCollectionsIterableFQName
            )
            if driver.helpers.iterableSupertypeElementType(
                for: nonNullOtherType,
                sema: sema,
                interner: interner
            ) != nil {
                // The source overloads distinguish Iterable<R> from Array<R>.
                // Let ordinary resolution apply the lifted argument constraint
                // instead of binding a same-arity declaration by name.
                didReturnNil = true
                return nil
            }
            let otherMatchesBundledShape = nonNullOtherType == sema.types.anyType
                || checker.typeContainsErrorType(nonNullOtherType, sema: sema)
                || driver.helpers.allNominalSymbols(
                    of: nonNullOtherType,
                    types: sema.types,
                    symbols: sema.symbols,
                    interner: interner
                ).contains { argumentSymbol in
                    iterableSymbol.map {
                        sema.types.isNominalSubtypeSymbol(argumentSymbol, of: $0)
                    } ?? false
                }
                || receiverClassifier.isArrayLikeType(nonNullOtherType)
            if !otherMatchesBundledShape {
                return nil
            }
            if args.count >= 2 {
                let transformExpr = args[1].expr
                let transformIsFunctionLiteral = ast.arena.expr(transformExpr)?.isLambdaOrCallableRef ?? false
                let boundTransformType = sema.bindings.exprTypes[transformExpr]
                    ?? (transformIsFunctionLiteral
                        ? nil
                        : driver.inferExpr(transformExpr, ctx: ctx, locals: &locals))
                let transformMatchesBundledShape: Bool
                if transformIsFunctionLiteral {
                    transformMatchesBundledShape = true
                } else if let boundTransformType {
                    let nonNullTransform = sema.types.makeNonNullable(boundTransformType)
                    if case .functionType = sema.types.kind(of: nonNullTransform) {
                        transformMatchesBundledShape = true
                    } else {
                        transformMatchesBundledShape = nonNullTransform == sema.types.anyType
                            || checker.typeContainsErrorType(nonNullTransform, sema: sema)
                    }
                } else {
                    transformMatchesBundledShape = true
                }
                if !transformMatchesBundledShape {
                    return nil
                }
            }
            let otherElementType = checker.collectionArgumentElementType(otherType, sema: sema, interner: interner)

            let resultElementType: TypeID
            let sourceTypeArguments: [TypeID]
            if args.count >= 2 {
                let lambdaExpectedType = sema.types.make(.functionType(FunctionType(
                    params: [collectionElementType, otherElementType],
                    returnType: sema.types.nullableAnyType,
                    isSuspend: false,
                    nullability: .nonNull
                )))
                if let lambdaExpr = ast.arena.expr(args[1].expr), lambdaExpr.isLambdaOrCallableRef {
                    sema.bindings.markCollectionHOFLambdaExpr(args[1].expr)
                }
                _ = driver.inferExpr(args[1].expr, ctx: ctx, locals: &locals, expectedType: lambdaExpectedType)
                resultElementType = inferredLambdaReturnType(argExpr: args[1].expr, ast: ast, sema: sema)
                sourceTypeArguments = [collectionElementType, otherElementType, resultElementType]
            } else if let pairSymbol = sema.symbols.lookupByShortName(interner.intern("Pair")).first {
                resultElementType = sema.types.make(.classType(ClassType(
                    classSymbol: pairSymbol,
                    args: [.invariant(collectionElementType), .invariant(otherElementType)],
                    nullability: .nonNull
                )))
                sourceTypeArguments = [collectionElementType, otherElementType]
            } else {
                resultElementType = sema.types.anyType
                sourceTypeArguments = [collectionElementType, otherElementType]
            }

            let resultType = if let listSymbol = lookupStdlibSymbol("List", symbols: sema.symbols, interner: interner) {
                sema.types.make(.classType(ClassType(
                    classSymbol: listSymbol,
                    args: [.invariant(resultElementType)],
                    nullability: .nonNull
                )))
            } else {
                sema.types.anyType
            }
            let didBindSource = bindBundledIterableSourceFunction(
                typeArguments: sourceTypeArguments)
            if didBindSource,
               args.count >= 2,
               let lambdaExpr = ast.arena.expr(args[1].expr),
               lambdaExpr.isLambdaOrCallableRef
            {
                sema.bindings.unmarkCollectionHOFLambdaExpr(args[1].expr)
            }
            let finalType = safeCall ? sema.types.makeNullable(resultType) : resultType
            sema.bindings.markCollectionExpr(id)
            sema.bindings.bindExprType(id, type: finalType)
            return finalType
        }
        return nil
    }

    func inferToCollectionSpecial(locals: inout LocalBindings) -> TypeID? {
        if calleeName == knownNames.toCollection,
           args.count == 1,
           !isMapReceiver,
           isCollectionReceiver || isSequenceReceiver
        {
            if hasDeclaredBundledExtensionForRecovery(locals: locals)
                || checker.hasApplicableScopedCollectionExtension(
                    callID: id, named: calleeName, args: args, receiverType: receiverType,
                    safeCall: safeCall, ctx: ctx, locals: locals
                )
            {
                didReturnNil = true
                return nil
            }
            let destinationExpectedType = mutableCollectionDestinationExpectedType(
                argumentExpr: args[0].expr,
                elementType: resolvedCollectionElementType(
                    receiverID: receiverID,
                    receiverType: receiverType,
                    sema: sema,
                    interner: interner,
                    ctx: ctx
                ),
                expectedType: expectedType,
                sema: sema,
                interner: interner,
                ast: ast
            )
            let destinationType = driver.inferExpr(
                args[0].expr,
                ctx: ctx,
                locals: &locals,
                expectedType: destinationExpectedType
            )
            sema.bindings.markCollectionExpr(id)
            let finalType = safeCall ? sema.types.makeNullable(destinationType) : destinationType
            sema.bindings.bindExprType(id, type: finalType)
            return finalType
        }
        return nil
    }

    func inferFilterIsInstanceToSpecial(locals: inout LocalBindings) -> TypeID? {
        if calleeName == knownNames.filterIsInstanceTo,
           args.count == 1,
           !isMapReceiver,
           isCollectionReceiver || isIterableReceiver || isSequenceReceiver
        {
            let destinationExpectedType: TypeID? = if let expectedType,
                                                        case let .classType(expectedClassType) = sema.types.kind(
                                                            of: sema.types.makeNonNullable(expectedType)
                                                        ),
                                                        let expectedClassSymbol = sema.symbols.symbol(expectedClassType.classSymbol),
                                                        expectedClassSymbol.fqName == [
                                                            interner.intern("kotlin"),
                                                            interner.intern("collections"),
                                                            interner.intern("MutableList"),
                                                        ]
            {
                expectedType
            } else {
                nil
            }
            let destinationType = driver.inferExpr(
                args[0].expr,
                ctx: ctx,
                locals: &locals,
                expectedType: destinationExpectedType
            )
            let nonNullableDestinationType = sema.types.makeNonNullable(destinationType)
            let destinationElementType: TypeID = if case let .classType(destinationClassType) = sema.types.kind(of: nonNullableDestinationType),
                                                    let firstArg = destinationClassType.args.first
            {
                switch firstArg {
                case let .invariant(id), let .out(id), let .in(id): id
                case .star: sema.types.anyType
                }
            } else {
                sema.types.anyType
            }
            let isUntypedEmptyMutableListFactory: Bool = if case let .call(calleeID, typeArgs, callArgs, _) = ast.arena.expr(args[0].expr),
                                                           typeArgs.isEmpty,
                                                           callArgs.isEmpty,
                                                           case let .nameRef(calleeName, _) = ast.arena.expr(calleeID)
            {
                calleeName == knownNames.mutableListOf
            } else {
                false
            }
            if destinationElementType == sema.types.nothingType,
               isUntypedEmptyMutableListFactory
            {
                ctx.sema.diagnostics.error(
                    "KSWIFTK-SEMA-INFER",
                    "Cannot infer type parameter 'R' for 'filterIsInstanceTo' from an untyped empty destination.",
                    range: ast.arena.exprRange(args[0].expr) ?? range
                )
                sema.bindings.bindExprType(id, type: sema.types.errorType)
                return sema.types.errorType
            }
            if isSequenceReceiver {
                _ = bindBundledSequenceDestinationSourceFunction(
                    typeArguments: [destinationElementType, nonNullableDestinationType],
                    parameterMapping: [0: 0]
                )
            } else if receiverClassifier.isConcreteListLikeType(receiverType) || isListFactoryReceiver {
                bindBundledListSourceFunction(
                    typeArguments: [destinationElementType, nonNullableDestinationType],
                    parameterMapping: [0: 0]
                )
            } else {
                _ = bindBundledIterableSourceFunction(
                    typeArguments: [destinationElementType, nonNullableDestinationType]
                )
            }
            sema.bindings.markCollectionExpr(id)
            let finalType = safeCall ? sema.types.makeNullable(destinationType) : destinationType
            sema.bindings.bindExprType(id, type: finalType)
            return finalType
        }
        return nil
    }

    func inferFilterNotNullToSpecial(locals: inout LocalBindings) -> TypeID? {

        if calleeName == knownNames.filterNotNullTo,
           args.count == 1,
           !isMapReceiver,
           isCollectionReceiver || isIterableReceiver || isSequenceReceiver
        {
            let destinationExpectedType = mutableCollectionDestinationExpectedType(
                argumentExpr: args[0].expr,
                elementType: sema.types.makeNonNullable(
                    resolvedCollectionElementType(
                        receiverID: receiverID,
                        receiverType: receiverType,
                        sema: sema,
                        interner: interner,
                        ctx: ctx
                    )
                ),
                expectedType: expectedType,
                sema: sema,
                interner: interner,
                ast: ast
            )
            let destinationType = driver.inferExpr(
                args[0].expr,
                ctx: ctx,
                locals: &locals,
                expectedType: destinationExpectedType
            )
            let nonNullableDestinationType = sema.types.makeNonNullable(destinationType)
            let destinationElementType: TypeID = if case let .classType(destinationClassType) = sema.types.kind(of: nonNullableDestinationType),
                                                    let firstArg = destinationClassType.args.first
            {
                switch firstArg {
                case let .invariant(id), let .out(id), let .in(id): id
                case .star: sema.types.anyType
                }
            } else {
                sema.types.anyType
            }
            if !isSequenceReceiver,
               receiverClassifier.isConcreteListLikeType(receiverType) || isListFactoryReceiver
            {
                bindBundledListSourceFunction(
                    typeArguments: [destinationElementType, nonNullableDestinationType],
                    parameterMapping: [0: 0]
                )
            } else if !isSequenceReceiver {
                _ = bindBundledIterableSourceFunction(
                    typeArguments: [destinationElementType, nonNullableDestinationType]
                )
            } else {
                _ = bindBundledSequenceDestinationSourceFunction(
                    typeArguments: [destinationElementType, nonNullableDestinationType],
                    parameterMapping: [0: 0]
                )
            }
            sema.bindings.markCollectionExpr(id)
            let finalType = safeCall ? sema.types.makeNullable(destinationType) : destinationType
            sema.bindings.bindExprType(id, type: finalType)
            return finalType
        }
        return nil
    }

    func inferBinarySearchLambdaSpecial(locals: inout LocalBindings) -> TypeID? {
        if calleeName == knownNames.binarySearch,
           receiverClassifier.isConcreteListLikeType(receiverType),
           args.count == 1,
           let lambdaExpr = ast.arena.expr(args[0].expr),
           lambdaExpr.isLambdaOrCallableRef
        {
            let collectionElementType = resolvedCollectionElementType(
                receiverID: receiverID,
                receiverType: receiverType,
                sema: sema,
                interner: interner,
                ctx: ctx)
            let lambdaExpectedType = sema.types.make(.functionType(FunctionType(
                params: [collectionElementType],
                returnType: sema.types.intType,
                isSuspend: false,
                nullability: .nonNull
            )))
            sema.bindings.markCollectionHOFLambdaExpr(args[0].expr)
            _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: lambdaExpectedType)
            _ = bindBundledListBinarySearchSource()
            let finalType = safeCall ? sema.types.makeNullable(sema.types.intType) : sema.types.intType
            sema.bindings.bindExprType(id, type: finalType)
            return finalType
        }
        return nil
    }

    func inferGenericOnEachSpecial(locals: inout LocalBindings) -> TypeID? {
        if isSourceBackedGenericOnEach {
            guard args.count == 1 else {
                didReturnNil = true
                return nil
            }
            let collectionElementType = resolvedCollectionElementType(
                receiverID: receiverID,
                receiverType: receiverType,
                sema: sema,
                interner: interner,
                ctx: ctx)
            let typeArguments: [TypeID]
            if isMapReceiver,
               let mapClassType = resolveClassType(sema.types.makeNonNullable(receiverType), sema: sema),
               mapClassType.args.count >= 2
            {
                typeArguments = [
                    typeIDFromTypeArg(mapClassType.args[0]),
                    typeIDFromTypeArg(mapClassType.args[1]),
                    sema.types.makeNonNullable(receiverType),
                ]
            } else if !isMapReceiver {
                typeArguments = [collectionElementType, sema.types.makeNonNullable(receiverType)]
            } else {
                didReturnNil = true
                return nil
            }
            let lambdaParameterTypes = calleeStr == "onEachIndexed"
                ? [sema.types.intType, collectionElementType]
                : [collectionElementType]
            let lambdaExpectedType = sema.types.make(.functionType(FunctionType(
                params: lambdaParameterTypes,
                returnType: sema.types.unitType,
                isSuspend: false,
                nullability: .nonNull
            )))
            if let lambdaExpr = ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                sema.bindings.markCollectionHOFLambdaExpr(args[0].expr)
            }
            _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: lambdaExpectedType)
            guard bindBundledGenericOnEachSourceFunction(typeArguments: typeArguments) else {
                didReturnNil = true
                return nil
            }
            if let lambdaExpr = ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                sema.bindings.unmarkCollectionHOFLambdaExpr(args[0].expr)
            }
            let finalType = safeCall ? sema.types.makeNullable(receiverType) : receiverType
            sema.bindings.bindExprType(id, type: finalType)
            return finalType
        }
        return nil
    }
}

// swiftlint:enable cyclomatic_complexity file_length function_body_length

extension CallTypeChecker.MemberCallCollectionFlowContext {
    /// Recovery is only needed where the bundled surface is absent. Use
    /// ordinary scoped candidate discovery for the actual receiver; the
    /// general resolver remains responsible for arguments and diagnostics.
    private func hasDeclaredBundledExtensionForRecovery(locals: LocalBindings) -> Bool {
        guard ctx.builderInference == nil else { return false }
        if case .superRef = ast.arena.expr(receiverID) { return false }
        let lookupType = safeCall ? sema.types.makeNonNullable(receiverType) : receiverType
        func isBundledDeclaration(_ candidate: SymbolID) -> Bool {
            guard sema.symbols.isSourceBackedSymbol(candidate),
                  !sema.symbols.isSyntheticStubSymbol(candidate)
            else { return false }
            if sema.symbols.isImportedStdlibSymbol(candidate) { return true }
            guard let file = ctx.cachedSymbol(candidate)?.declSite?.start.file else { return false }
            return driver.sourceManager?.origin(of: file)?.isBundledStdlib == true
        }
        let candidates = checker.collectExtensionCallCandidates(
            named: calleeName, memberLookupType: lookupType, isSuperCall: false,
            supertypeSymbols: [], ctx: ctx, locals: locals, sema: sema, interner: interner,
            callShapeMatches: isBundledDeclaration,
            requiresInfix: ast.arena.isInfixCall(id)
        )
        return ctx.filterByVisibility(candidates).visible.contains {
            isBundledDeclaration($0) && !ctx.isCandidateBlockedByDslMarker($0)
                && !isHiddenByDeprecationOrVersionAnnotation($0, symbols: sema.symbols)
        }
    }
}
