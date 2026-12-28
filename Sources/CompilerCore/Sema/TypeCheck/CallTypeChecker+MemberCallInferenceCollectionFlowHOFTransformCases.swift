// swiftlint:disable file_length function_body_length cyclomatic_complexity

extension CallTypeChecker.MemberCallCollectionFlowContext {
    func inferCollectionHOFTransformCases(locals: inout LocalBindings) -> TypeID? {
        // Sequence overloads must be resolved from their declarations.
        // Keep Collection/Iterable fallback behavior until their own migration.
        if isSequenceReceiver, calleeName == knownNames.flatMap || calleeName == knownNames.flatMapIndexed {
            didReturnNil = true
            return nil
        }
        if calleeName == knownNames.flatMap,
           checker.requiresDeclaredCollectionFlatMapShape(args: args, receiverType: receiverType, ctx: ctx)
        {
            didReturnNil = true
            return nil
        }
        switch calleeName {
        case knownNames.forEach, knownNames.flatMap,
             knownNames.flatMapIndexed, knownNames.count,
             knownNames.sum, knownNames.average:
            if checker.requiresDeclaredCollectionCallbackShape(
                named: calleeName, args: args, receiverType: receiverType, ctx: ctx
            ) {
                didReturnNil = true
                return nil
            }
            // Collection<T> and MutableCollection<T> inherit the zero-argument Iterable numeric aggregates.
            // Nonempty calls and known nonnumeric elements need ordinary applicability.
            if (calleeName == knownNames.sum || calleeName == knownNames.average),
               isCollectionReceiver, !isListReceiver, !isSetReceiver,
               !isSequenceReceiver, !isMapReceiver, !isArrayReceiver, !isRangeReceiver,
               let (receiver, owner) = resolveClassTypeSymbol(receiverType, sema: sema),
               receiver.args.count == 1,
               (owner.fqName == knownNames.kotlinCollectionsCollectionFQName
                   || owner.fqName == knownNames.kotlinCollectionsMutableCollectionFQName),
               (!args.isEmpty || (
                   collectionElementType != sema.types.anyType
                       && collectionElementType != sema.types.nullableAnyType
                       && !checker.typeContainsErrorType(collectionElementType, sema: sema)
                       && !checker.typeMentionsTypeParameter(collectionElementType, sema: sema)
                       && checker.collectionSumResultType(elementType: collectionElementType, sema: sema) == nil
               )),
               sema.symbols.lookupAll(fqName: knownNames.kotlinCollectionsPackage + [calleeName]).contains(where: { candidate in
                   guard sema.symbols.isSourceBackedSymbol(candidate),
                         !sema.symbols.isSyntheticStubSymbol(candidate),
                         let signature = sema.symbols.functionSignature(for: candidate),
                         signature.parameterTypes.isEmpty,
                         let declaredReceiver = signature.receiverType
                   else { return false }
                   return resolveClassTypeSymbol(declaredReceiver, sema: sema)?.symbol.fqName == knownNames.kotlinCollectionsIterableFQName
               })
            {
                didReturnNil = true
                return nil
            }
            if args.isEmpty {
                // A known nonnumeric List element type cannot use the legacy
                // numeric result assumption. Let actual declarations reject
                // the receiver or select an applicable lexical overload.
                // Keep the bootstrap and erased-Any compatibility path.
                if (calleeName == knownNames.sum || calleeName == knownNames.average),
                   receiverClassifier.isConcreteListLikeType(receiverType),
                   collectionElementType != sema.types.anyType,
                   collectionElementType != sema.types.nullableAnyType,
                   !checker.typeContainsErrorType(collectionElementType, sema: sema),
                   !checker.typeMentionsTypeParameter(collectionElementType, sema: sema),
                   checker.collectionSumResultType(elementType: collectionElementType, sema: sema) == nil,
                   sema.symbols.lookupAll(fqName: [
                       interner.intern("kotlin"), interner.intern("collections"), calleeName,
                   ]).contains(where: { sema.symbols.isSourceBackedSymbol($0) })
                {
                    didReturnNil = true
                    return nil
                }
                switch calleeName {
                case knownNames.count: resultType = sema.types.intType
                case knownNames.sum:
                    // A type-parameter receiver still needs an applicable library overload.
                    if case .typeParam = sema.types.kind(of: sema.types.makeNonNullable(receiverType)) {
                        didReturnNil = true
                        return nil
                    }
                    resultType = (isSequenceReceiver
                        ? bindBundledSequenceSumSource(locals: &locals)
                        : bindBundledIterableSumSource())
                        ?? checker.collectionSumResultType(elementType: collectionElementType, sema: sema)
                        ?? sema.types.intType
                case knownNames.average:
                    if case .typeParam = sema.types.kind(of: sema.types.makeNonNullable(receiverType)) {
                        didReturnNil = true
                        return nil
                    }
                    resultType = sema.types.doubleType
                default: resultType = sema.types.anyType
                }
                if calleeName == knownNames.sum, !isSequenceReceiver, !isRangeReceiver {
                    if receiverClassifier.isConcreteListLikeType(receiverType) {
                        let bound = bindBundledListSourceFunction(
                            typeArguments: [],
                            receiverElementType: collectionElementType
                        )
                        // KSP-994 regression: `Deferred<T>.await()` can't recover `T`
                        // statically (Deferred has no class-level type parameter; see
                        // CallTypeChecker+CoroutineBuilderReturnType.swift), so a
                        // `List<Deferred<T>>` mapped through `.map { it.await() }`
                        // erases its element type to `Any` here. None of the
                        // monomorphic `sum()` overloads declare an `Any` element, so
                        // the call above never binds and would otherwise reach
                        // codegen as an unresolved `sum` callee (link failure).
                        // Fall back to the pre-migration assumption that an unknown
                        // element type is `Int`, matching historical behavior.
                        if !bound, collectionElementType == sema.types.anyType {
                            _ = bindBundledListSourceFunction(
                                typeArguments: [],
                                receiverElementType: sema.types.intType
                            )
                        } else if !bound {
                            _ = bindBundledIterableSumSource()
                        }
                    } else {
                        _ = bindBundledIterableSumSource()
                    }
                }
                if calleeName == knownNames.average, !isSequenceReceiver {
                    let didBindAverageSource = if bindBundledListSourceFunction(
                        typeArguments: [],
                        receiverElementType: collectionElementType
                    ) {
                        true
                    } else {
                        bindBundledIterableSourceFunction(
                            typeArguments: [collectionElementType],
                            receiverElementType: collectionElementType
                        )
                    }
                    if !didBindAverageSource,
                       isIterableReceiver,
                       !isArrayReceiver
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
                }
            } else {
                // Source-backed numeric aggregates take no value arguments.
                // Use ordinary resolution for nonempty calls (including
                // lambda arguments) so lexical overloads are not swallowed.
                if (calleeName == knownNames.sum || calleeName == knownNames.average),
                   receiverClassifier.isConcreteListLikeType(receiverType),
                   sema.symbols.lookupAll(fqName: [
                       interner.intern("kotlin"), interner.intern("collections"), calleeName,
                   ]).contains(where: {
                       sema.symbols.isSourceBackedSymbol($0) && !sema.symbols.isSyntheticStubSymbol($0)
                   })
                {
                    didReturnNil = true
                    return nil
                }
                let lambdaReturnType: TypeID = switch calleeName {
                case knownNames.filter: sema.types.booleanType
                case knownNames.forEach: sema.types.unitType
                case knownNames.count: sema.types.booleanType
                default: sema.types.anyType
                }
                let lambdaParameterTypes: [TypeID] = switch calleeName {
                case knownNames.flatMapIndexed:
                    [sema.types.intType, collectionElementType]
                default:
                    [collectionElementType]
                }
                let lambdaExpectedType = sema.types.make(.functionType(FunctionType(
                    params: lambdaParameterTypes,
                    returnType: lambdaReturnType
                )))
                if let lambdaExpr = ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                    sema.bindings.markCollectionHOFLambdaExpr(args[0].expr)
                }
                if calleeName == knownNames.flatMap || calleeName == knownNames.flatMapIndexed {
                    checker.inferFlatMapTransformArgument(
                        args[0].expr,
                        parameterTypes: lambdaParameterTypes,
                        expectedCallResultType: expectedType,
                        ctx: ctx,
                        locals: &locals
                    )
                } else {
                    _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: lambdaExpectedType)
                }

                if calleeName == knownNames.flatMap,
                   checker.requiresDeclaredCollectionFlatMapShape(args: args, receiverType: receiverType, ctx: ctx)
                {
                    didReturnNil = true
                    return nil
                }
                switch calleeName {
                case knownNames.forEach:
                    resultType = sema.types.unitType
                    if bindBundledIterableSourceFunction(
                        typeArguments: [collectionElementType],
                        allowNominalIterableReceiver: true,
                        allowCollectionReceiver: !isListReceiver && !isSetReceiver,
                        allowConcreteForEachReceiver: true),
                       let lambdaExpr = ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef
                    {
                        sema.bindings.unmarkCollectionHOFLambdaExpr(args[0].expr)
                    }
                case knownNames.flatMap:
                    let lambdaBodyType = inferredLambdaReturnType(
                        argExpr: args[0].expr, ast: ast, sema: sema
                    )
                    if receiverClassifier.isConcreteListLikeType(receiverType),
                       checker.flatMapTransformHasKnownIncompatibleReturn(
                           lambdaArgExpr: args[0].expr, returnType: lambdaBodyType,
                           ast: ast, sema: sema, interner: interner
                       )
                    {
                        sema.bindings.unmarkCollectionHOFLambdaExpr(args[0].expr)
                        didReturnNil = true
                        return nil
                    }
                    let innerElementType = flatMapTransformElementType(
                        lambdaArgExpr: args[0].expr,
                        returnType: lambdaBodyType
                    )
                    if isSequenceReceiver {
                        resultType = makeSyntheticSequenceType(
                            symbols: sema.symbols,
                            types: sema.types,
                            interner: interner,
                            elementType: innerElementType
                        )
                    } else if let listSymbol = lookupStdlibSymbol("List", symbols: sema.symbols, interner: interner) {
                        resultType = sema.types.make(.classType(ClassType(
                            classSymbol: listSymbol,
                            args: [.invariant(innerElementType)],
                            nullability: .nonNull
                        )))
                    } else {
                        resultType = sema.types.anyType
                    }
                    let boundIterableSource = bindBundledIterableFlatMapSourceFunction(
                        collectionElementType: collectionElementType,
                        resultElementType: innerElementType,
                        returnsSequence: receiverClassifier.isSequenceLikeType(lambdaBodyType),
                        allowConcreteListReceiver: transformReturnsNonListFlattenable(
                            lambdaBodyType,
                            lambdaArgExpr: args[0].expr
                        )
                    )
                    if !boundIterableSource,
                       bindBundledListSourceFunction(typeArguments: [collectionElementType, innerElementType])
                    {
                        if let lambdaExpr = ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                            sema.bindings.unmarkCollectionHOFLambdaExpr(args[0].expr)
                        }
                    }
                case knownNames.flatMapIndexed:
                    if let lambdaExpr = ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                        sema.bindings.markCollectionHOFLambdaExpr(args[0].expr)
                    }
                    checker.inferFlatMapTransformArgument(
                        args[0].expr,
                        parameterTypes: [sema.types.intType, collectionElementType],
                        expectedCallResultType: expectedType,
                        ctx: ctx,
                        locals: &locals
                    )
                    let lambdaBodyType = inferredLambdaReturnType(
                        argExpr: args[0].expr, ast: ast, sema: sema
                    )
                    let innerElementType = flatMapTransformElementType(
                        lambdaArgExpr: args[0].expr,
                        returnType: lambdaBodyType
                    )
                    if isSequenceReceiver {
                        resultType = makeSyntheticSequenceType(
                            symbols: sema.symbols,
                            types: sema.types,
                            interner: interner,
                            elementType: innerElementType
                        )
                    } else if let listSymbol = lookupStdlibSymbol("List", symbols: sema.symbols, interner: interner) {
                        resultType = sema.types.make(.classType(ClassType(
                            classSymbol: listSymbol,
                            args: [.invariant(innerElementType)],
                            nullability: .nonNull
                        )))
                    } else {
                        resultType = sema.types.anyType
                    }
                    let boundIterableSource = bindBundledIterableFlatMapSourceFunction(
                        collectionElementType: collectionElementType,
                        resultElementType: innerElementType,
                        returnsSequence: receiverClassifier.isSequenceLikeType(lambdaBodyType)
                    )
                    if !boundIterableSource,
                       bindBundledListSourceFunction(typeArguments: [collectionElementType, innerElementType])
                    {
                        if let lambdaExpr = ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                            sema.bindings.unmarkCollectionHOFLambdaExpr(args[0].expr)
                        }
                    }
                case knownNames.count: resultType = sema.types.intType
                default: resultType = sema.types.anyType
                }

                if calleeName == knownNames.count {
                    let didBindListSource = bindBundledListSourceFunction(
                        typeArguments: [collectionElementType]
                    )
                    if didBindListSource {
                        if args.count == 1, let lambdaExpr = ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                            sema.bindings.unmarkCollectionHOFLambdaExpr(args[0].expr)
                        }
                    }
                }

                if isMapReceiver {
                    _ = bindBundledMapSourceFunction(locals: &locals)
                }
            }

            default:
                break
        }
        return nil
    }
}

// swiftlint:enable cyclomatic_complexity file_length function_body_length
