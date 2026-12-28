// swiftlint:disable file_length function_body_length cyclomatic_complexity

extension CallTypeChecker.MemberCallCollectionFlowContext {

    func inferCollectionHOFSpecial(locals: inout LocalBindings) -> TypeID? {
        if isCollectionHOF, !isSourceBackedGenericOnEach {
            collectionElementType = resolvedCollectionElementType(
                receiverID: receiverID,
                receiverType: receiverType,
                sema: sema,
                interner: interner,
                ctx: ctx)
            // Set numeric aggregates declare zero value parameters. Do not
            // reinterpret arguments as generic HOF callbacks or manufacture a
            // numeric result for a known nonnumeric element. Ordinary source
            // declarations resolve the call, including lexical overloads.
            if (calleeName == knownNames.sum || calleeName == knownNames.average),
               let receiverClass = resolveClassType(sema.types.makeNonNullable(receiverType), sema: sema),
               let receiverOwner = sema.symbols.symbol(receiverClass.classSymbol)?.fqName,
               (receiverOwner == knownNames.kotlinCollectionsSetFQName
                   || receiverOwner == knownNames.kotlinCollectionsMutableSetFQName),
               receiverClass.args.count == 1
            {
                if receiverOwner == knownNames.kotlinCollectionsMutableSetFQName {
                    // MutableSet inherits the source-backed zero-argument Iterable aggregates.
                    // Nonempty calls and known nonnumeric elements need ordinary applicability.
                    if (!args.isEmpty || (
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
                    }) {
                        didReturnNil = true
                        return nil
                    }
                } else if sema.symbols.lookupAll(fqName: [
                    interner.intern("kotlin"), interner.intern("collections"), calleeName,
                ]).contains(where: { sema.symbols.isSourceBackedSymbol($0) }) {
                    let knownNonnumericAggregate = (calleeName == knownNames.sum || args.isEmpty)
                        && collectionElementType != sema.types.anyType
                        && collectionElementType != sema.types.nullableAnyType
                        && !checker.typeContainsErrorType(collectionElementType, sema: sema)
                        && !checker.typeMentionsTypeParameter(collectionElementType, sema: sema)
                        && checker.collectionSumResultType(elementType: collectionElementType, sema: sema) == nil
                    if !args.isEmpty || (knownNonnumericAggregate && (
                        calleeName == knownNames.sum
                            || sema.symbols.lookupAll(fqName: knownNames.kotlinCollectionsPackage + [calleeName]).contains(where: { candidate in
                                guard sema.symbols.isSourceBackedSymbol(candidate),
                                      !sema.symbols.isSyntheticStubSymbol(candidate),
                                      let signature = sema.symbols.functionSignature(for: candidate),
                                      signature.parameterTypes.isEmpty,
                                      let declaredReceiver = signature.receiverType
                                else { return false }
                                return resolveClassTypeSymbol(declaredReceiver, sema: sema)?.symbol.fqName == knownNames.kotlinCollectionsIterableFQName
                            })
                    )) {
                        didReturnNil = true
                        return nil
                    }
                }
            }
            collectionMapTypes = {
                guard let classType = resolveClassType(receiverType, sema: sema),
                      classType.args.count >= 2
                else {
                    return (sema.types.anyType, sema.types.anyType)
                }
                let keyType: TypeID = switch classType.args[0] {
                case let .invariant(id), let .out(id), let .in(id): id
                case .star: sema.types.anyType
                }
                let valueType: TypeID = switch classType.args[1] {
                case let .invariant(id), let .out(id), let .in(id): id
                case .star: sema.types.anyType
                }
                return (keyType, valueType)
            }()


            listResultType = if let listSymbol = lookupStdlibSymbol("List", symbols: sema.symbols, interner: interner) {
                sema.types.make(.classType(ClassType(
                    classSymbol: listSymbol,
                    args: [.invariant(collectionElementType)],
                    nullability: .nonNull
                )))
            } else {
                sema.types.anyType
            }

            if knownNames.destinationCollectionHOFs.contains(calleeName), args.count == 2 {
                if let inferredType = inferDestinationCollectionHOFSpecial(locals: &locals) {
                    return inferredType
                }
                if didReturnNil { return nil }
            }

            if let inferredType = inferCollectionHOFTransformCases(locals: &locals) {
                return inferredType
            }
            if didReturnNil { return nil }
            if let inferredType = inferCollectionHOFAggregateAndSortCases(locals: &locals) {
                return inferredType
            }
            if didReturnNil { return nil }
            if let inferredType = inferCollectionHOFSumAndMiscCases(locals: &locals) {
                return inferredType
            }
            if didReturnNil { return nil }
            if resultType == sema.types.errorType {
                resultType = sema.types.anyType
            }

            if (calleeStr == "reduce" || calleeStr == "reduceOrNull" || calleeStr == "reduceIndexed" || calleeStr == "reduceIndexedOrNull"), args.count == 1 {
                if calleeStr == "reduce", isListReceiver,
                   bindBundledIterableSourceFunction(
                       typeArguments: [collectionElementType, collectionElementType],
                       enforceTypeParameterCount: true)
                {
                    if let lambdaExpr = ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                        sema.bindings.unmarkCollectionHOFLambdaExpr(args[0].expr)
                    }
                } else if bindBundledListSourceFunction(typeArguments: [collectionElementType]) {
                    if let lambdaExpr = ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                        sema.bindings.unmarkCollectionHOFLambdaExpr(args[0].expr)
                    }
                } else if !isSequenceReceiver, (isCollectionReceiver || isIterableReceiver),
                          bindBundledIterableSourceFunction(
                              typeArguments: [collectionElementType, collectionElementType]
                          ) {
                    if let lambdaExpr = ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                        sema.bindings.unmarkCollectionHOFLambdaExpr(args[0].expr)
                    }
                }
            }
            // Set-specific source declarations must be selected before the
            // generic Iterable overloads below. Set is also a Collection, so
            // binding Iterable.filter first would make the result depend on
            // bundled source load order.
            if isSetReceiver, sema.bindings.callBindings[id] == nil, bindBundledSetSourceFunction(locals: &locals) {
                for arg in args {
                    if let lambdaExpr = ast.arena.expr(arg.expr), lambdaExpr.isLambdaOrCallableRef {
                        sema.bindings.unmarkCollectionHOFLambdaExpr(arg.expr)
                    }
                }
            }

            if sema.bindings.callBindings[id] == nil,
               let sourceBackedIterableAggregateTypeArguments,
               bindBundledIterableSourceFunction(
                   typeArguments: sourceBackedIterableAggregateTypeArguments,
                   matchingParameterTypes: sourceBackedIterableAggregateMatchingParameterTypes,
                   enforceTypeParameterCount: true,
                   matchingReceiverElementType: collectionElementType,
                   allowNominalIterableReceiver: true,
                   allowCollectionReceiver: true
               )
            {
                for argument in args
                where ast.arena.expr(argument.expr)?.isLambdaOrCallableRef == true {
                    sema.bindings.unmarkCollectionHOFLambdaExpr(argument.expr)
                }
            }

            if sema.bindings.callBindings[id] == nil,
               !isSequenceReceiver,
               isCollectionReceiver,
               knownNames.iterableSourceHOFNames.contains(calleeName),
               bindBundledIterableSourceFunction(typeArguments: [collectionElementType])
            {
                for argument in args
                where ast.arena.expr(argument.expr)?.isLambdaOrCallableRef == true {
                    sema.bindings.unmarkCollectionHOFLambdaExpr(argument.expr)
                }
            }
            if let sourceBackedSequenceAggregateTypeArguments {
                bindBundledSequenceAggregateSource(typeArguments: sourceBackedSequenceAggregateTypeArguments, locals: &locals)
            }

            if isSequenceReceiver, sema.bindings.callBindings[id] == nil {
                _ = bindBundledSequenceSourceIfAvailable(resultType: resultType, locals: &locals)
            }

            if isSequenceReceiver,
               sema.bindings.callBindings[id] == nil,
               ["sum", "average"].contains(calleeStr)
            {
                if sema.requiresResolvedLibraryCalls,
                   let aggregateType = CallTypeChecker.jvmSequenceAggregateResultType(
                       member: calleeStr,
                       elementType: collectionElementType,
                       sema: sema
                   )
                {
                    resultType = aggregateType
                } else {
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

            let finalType = safeCall ? sema.types.makeNullable(resultType) : resultType
            if isSyntheticSequenceReceiver,
               ["map", "filter", "flatMap", "flatMapIndexed", "sortedBy", "sortedByDescending", "onEach", "distinctBy"].contains(calleeStr)
            {
                sema.bindings.markCollectionExpr(id)
            }
            sema.bindings.bindExprType(id, type: finalType)
            return finalType
        }
        return nil
    }
}

// swiftlint:enable cyclomatic_complexity file_length function_body_length
