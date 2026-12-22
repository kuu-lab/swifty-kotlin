// swiftlint:disable file_length function_body_length cyclomatic_complexity

extension CallTypeChecker.MemberCallCollectionFlowContext {
    func inferCollectionHOFAggregateAndSortCases(locals: inout LocalBindings) -> TypeID? {
        switch calleeName {
        case knownNames.foldIndexed, knownNames.foldRight, knownNames.foldRightIndexed:
            guard args.count == 2 else {
                ctx.sema.diagnostics.error(
                    "KSWIFTK-SEMA-0024",
                    "No viable overload found for call.",
                    range: ast.arena.exprRange(id)
                )
                return driver.helpers.bindAndReturnErrorType(id, sema: sema)
            }
            let initialType = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals)
            let accumulatorType = inferFoldAccumulatorType(initialType: initialType, locals: &locals)
            foldAccumulatorType = accumulatorType
            let isRightFold = calleeName == knownNames.foldRight || calleeName == knownNames.foldRightIndexed
            var parameters = isRightFold
                ? [collectionElementType, accumulatorType]
                : [accumulatorType, collectionElementType]
            if calleeName == knownNames.foldIndexed || calleeName == knownNames.foldRightIndexed {
                parameters.insert(sema.types.intType, at: 0)
            }
            let lambdaExpectedType = sema.types.make(.functionType(FunctionType(
                params: parameters,
                returnType: accumulatorType
            )))
            if let lambdaExpr = ast.arena.expr(args[1].expr), lambdaExpr.isLambdaOrCallableRef {
                sema.bindings.markCollectionHOFLambdaExpr(args[1].expr)
            }
            _ = driver.inferExpr(args[1].expr, ctx: ctx, locals: &locals, expectedType: lambdaExpectedType)
            resultType = accumulatorType
            if isSequenceReceiver && !isRightFold {
                sourceBackedSequenceAggregateTypeArguments = [collectionElementType, accumulatorType]
            }

        case knownNames.reduceRight:
            guard args.count == 1 else {
                ctx.sema.diagnostics.error(
                    "KSWIFTK-SEMA-0024",
                    "No viable overload found for call.",
                    range: ast.arena.exprRange(id)
                )
                return driver.helpers.bindAndReturnErrorType(id, sema: sema)
            }
            let lambdaExpectedType = sema.types.make(.functionType(FunctionType(
                params: [collectionElementType, collectionElementType],
                returnType: collectionElementType
            )))
            if let lambdaExpr = ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                sema.bindings.markCollectionHOFLambdaExpr(args[0].expr)
            }
            _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: lambdaExpectedType)
            resultType = collectionElementType
            if bindBundledListSourceFunction(typeArguments: [collectionElementType]) {
                if let lambdaExpr = ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                    sema.bindings.unmarkCollectionHOFLambdaExpr(args[0].expr)
                }
            }
            if isSequenceReceiver {
                sourceBackedSequenceAggregateTypeArguments = [collectionElementType]
            }

        case knownNames.reduceRightIndexed:
            guard args.count == 1 else {
                ctx.sema.diagnostics.error(
                    "KSWIFTK-SEMA-0024",
                    "No viable overload found for call.",
                    range: ast.arena.exprRange(id)
                )
                return driver.helpers.bindAndReturnErrorType(id, sema: sema)
            }
            let lambdaExpectedType = sema.types.make(.functionType(FunctionType(
                params: [sema.types.intType, collectionElementType, collectionElementType],
                returnType: collectionElementType
            )))
            if let lambdaExpr = ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                sema.bindings.markCollectionHOFLambdaExpr(args[0].expr)
            }
            _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: lambdaExpectedType)
            resultType = collectionElementType
            if bindBundledListSourceFunction(typeArguments: [collectionElementType]) {
                if let lambdaExpr = ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                    sema.bindings.unmarkCollectionHOFLambdaExpr(args[0].expr)
                }
            }
            if isSequenceReceiver {
                sourceBackedSequenceAggregateTypeArguments = [collectionElementType]
            }

        case knownNames.reduceRightIndexedOrNull:
            guard args.count == 1 else {
                ctx.sema.diagnostics.error(
                    "KSWIFTK-SEMA-0024",
                    "No viable overload found for call.",
                    range: ast.arena.exprRange(id)
                )
                return driver.helpers.bindAndReturnErrorType(id, sema: sema)
            }
            let lambdaExpectedType = sema.types.make(.functionType(FunctionType(
                params: [sema.types.intType, collectionElementType, collectionElementType],
                returnType: collectionElementType
            )))
            if let lambdaExpr = ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                sema.bindings.markCollectionHOFLambdaExpr(args[0].expr)
            }
            _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: lambdaExpectedType)
            resultType = sema.types.makeNullable(collectionElementType)
            if bindBundledListSourceFunction(typeArguments: [collectionElementType]) {
                if let lambdaExpr = ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                    sema.bindings.unmarkCollectionHOFLambdaExpr(args[0].expr)
                }
            }
            if isSequenceReceiver {
                sourceBackedSequenceAggregateTypeArguments = [collectionElementType]
            }

        case knownNames.reduceRightOrNull:
            guard args.count == 1 else {
                ctx.sema.diagnostics.error(
                    "KSWIFTK-SEMA-0024",
                    "No viable overload found for call.",
                    range: ast.arena.exprRange(id)
                )
                return driver.helpers.bindAndReturnErrorType(id, sema: sema)
            }
            let lambdaExpectedType = sema.types.make(.functionType(FunctionType(
                params: [collectionElementType, collectionElementType],
                returnType: collectionElementType
            )))
            if let lambdaExpr = ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                sema.bindings.markCollectionHOFLambdaExpr(args[0].expr)
            }
            _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: lambdaExpectedType)
            resultType = sema.types.makeNullable(collectionElementType)
            if bindBundledListSourceFunction(typeArguments: [collectionElementType]) {
                if let lambdaExpr = ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                    sema.bindings.unmarkCollectionHOFLambdaExpr(args[0].expr)
                }
            }
            if isSequenceReceiver {
                sourceBackedSequenceAggregateTypeArguments = [collectionElementType]
            }

        case knownNames.reduce:
            guard args.count == 1 else {
                ctx.sema.diagnostics.error(
                    "KSWIFTK-SEMA-0024",
                    "No viable overload found for call.",
                    range: ast.arena.exprRange(id)
                )
                return driver.helpers.bindAndReturnErrorType(id, sema: sema)
            }
            let lambdaExpectedType = sema.types.make(.functionType(FunctionType(
                params: [collectionElementType, collectionElementType],
                returnType: collectionElementType
            )))
            if let lambdaExpr = ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                sema.bindings.markCollectionHOFLambdaExpr(args[0].expr)
            }
            _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: lambdaExpectedType)
            resultType = collectionElementType
            if isSequenceReceiver {
                sourceBackedSequenceAggregateTypeArguments = [collectionElementType]
            }

        case knownNames.reduceOrNull:
            guard args.count == 1 else {
                ctx.sema.diagnostics.error(
                    "KSWIFTK-SEMA-0024",
                    "reduceOrNull() expects 1 argument (a lambda), but \(args.count) were supplied.",
                    range: ast.arena.exprRange(id)
                )
                return driver.helpers.bindAndReturnErrorType(id, sema: sema)
            }
            let reduceOrNullLambdaType = sema.types.make(.functionType(FunctionType(
                params: [collectionElementType, collectionElementType],
                returnType: collectionElementType
            )))
            if let lambdaExpr = ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                sema.bindings.markCollectionHOFLambdaExpr(args[0].expr)
            }
            _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: reduceOrNullLambdaType)
            resultType = sema.types.makeNullable(collectionElementType)
            if isSequenceReceiver {
                sourceBackedSequenceAggregateTypeArguments = [collectionElementType]
            }

        case knownNames.reduceIndexed:
            guard args.count == 1 else {
                ctx.sema.diagnostics.error(
                    "KSWIFTK-SEMA-0024",
                    "No viable overload found for call.",
                    range: ast.arena.exprRange(id)
                )
                return driver.helpers.bindAndReturnErrorType(id, sema: sema)
            }
            let reduceIndexedLambdaType = sema.types.make(.functionType(FunctionType(
                params: [sema.types.intType, collectionElementType, collectionElementType],
                returnType: collectionElementType
            )))
            if let lambdaExpr = ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                sema.bindings.markCollectionHOFLambdaExpr(args[0].expr)
            }
            _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: reduceIndexedLambdaType)
            resultType = collectionElementType
            if isSequenceReceiver {
                sourceBackedSequenceAggregateTypeArguments = [collectionElementType]
            }

        case knownNames.reduceIndexedOrNull:
            guard args.count == 1 else {
                ctx.sema.diagnostics.error(
                    "KSWIFTK-SEMA-0024",
                    "No viable overload found for call.",
                    range: ast.arena.exprRange(id)
                )
                return driver.helpers.bindAndReturnErrorType(id, sema: sema)
            }
            let reduceIndexedOrNullLambdaType = sema.types.make(.functionType(FunctionType(
                params: [sema.types.intType, collectionElementType, collectionElementType],
                returnType: collectionElementType
            )))
            if let lambdaExpr = ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                sema.bindings.markCollectionHOFLambdaExpr(args[0].expr)
            }
            _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: reduceIndexedOrNullLambdaType)
            resultType = sema.types.makeNullable(collectionElementType)
            if isSequenceReceiver {
                sourceBackedSequenceAggregateTypeArguments = [collectionElementType]
            }

        case knownNames.scan, knownNames.runningFold:
            guard args.count == 2 else {
                ctx.sema.diagnostics.error(
                    "KSWIFTK-SEMA-0024",
                    "\(calleeStr)() expects 2 arguments (initial value and a lambda), but \(args.count) were supplied.",
                    range: ast.arena.exprRange(id)
                )
                return driver.helpers.bindAndReturnErrorType(id, sema: sema)
            }
            let initialType = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals)
            let lambdaExpectedType = sema.types.make(.functionType(FunctionType(
                params: [initialType, collectionElementType],
                returnType: initialType
            )))
            if let lambdaExpr = ast.arena.expr(args[1].expr), lambdaExpr.isLambdaOrCallableRef {
                sema.bindings.markCollectionHOFLambdaExpr(args[1].expr)
            }
            _ = driver.inferExpr(args[1].expr, ctx: ctx, locals: &locals, expectedType: lambdaExpectedType)
            if isSequenceReceiver {
                resultType = makeSyntheticSequenceType(
                    symbols: sema.symbols,
                    types: sema.types,
                    interner: interner,
                    elementType: initialType
                )
            } else if let listSymbol = sema.symbols.lookupByShortName(interner.intern("List")).first {
                resultType = sema.types.make(.classType(ClassType(
                    classSymbol: listSymbol,
                    args: [.invariant(initialType)],
                    nullability: .nonNull
                )))
            } else {
                resultType = sema.types.anyType
            }
            if isSequenceReceiver {
                sourceBackedSequenceAggregateTypeArguments = [collectionElementType, initialType]
            }

        case knownNames.runningFoldIndexed, knownNames.scanIndexed:
            guard args.count == 2 else {
                ctx.sema.diagnostics.error(
                    "KSWIFTK-SEMA-0024",
                    "\(calleeStr)() expects 2 arguments (initial value and a lambda), but \(args.count) were supplied.",
                    range: ast.arena.exprRange(id)
                )
                return driver.helpers.bindAndReturnErrorType(id, sema: sema)
            }
            let initialType = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals)
            let lambdaExpectedType = sema.types.make(.functionType(FunctionType(
                params: [sema.types.intType, initialType, collectionElementType],
                returnType: initialType
            )))
            if let lambdaExpr = ast.arena.expr(args[1].expr), lambdaExpr.isLambdaOrCallableRef {
                sema.bindings.markCollectionHOFLambdaExpr(args[1].expr)
            }
            _ = driver.inferExpr(args[1].expr, ctx: ctx, locals: &locals, expectedType: lambdaExpectedType)
            if isSequenceReceiver {
                resultType = makeSyntheticSequenceType(
                    symbols: sema.symbols,
                    types: sema.types,
                    interner: interner,
                    elementType: initialType
                )
            } else if let listSymbol = sema.symbols.lookupByShortName(interner.intern("List")).first {
                resultType = sema.types.make(.classType(ClassType(
                    classSymbol: listSymbol,
                    args: [.invariant(initialType)],
                    nullability: .nonNull
                )))
            } else {
                resultType = sema.types.anyType
            }
            if isSequenceReceiver {
                sourceBackedSequenceAggregateTypeArguments = [collectionElementType, initialType]
            }

        case knownNames.runningReduce:
            guard args.count == 1 else {
                ctx.sema.diagnostics.error(
                    "KSWIFTK-SEMA-0024",
                    "runningReduce() expects 1 argument (a lambda), but \(args.count) were supplied.",
                    range: ast.arena.exprRange(id)
                )
                return driver.helpers.bindAndReturnErrorType(id, sema: sema)
            }
            let isIterableRunningReduce = !isSequenceReceiver
                && !receiverClassifier.isConcreteListLikeType(receiverType)
            let accumulatorType: TypeID = if isIterableRunningReduce,
                                              let annotations = driver.exprChecker.resolveLambdaParamAnnotations(
                                                  args[0].expr,
                                                  ctx: ctx,
                                                  paramCount: 2
                                              ),
                                              let annotated = annotations[0]
            {
                annotated
            } else {
                collectionElementType
            }
            let lambdaExpectedType = sema.types.make(.functionType(FunctionType(
                params: [accumulatorType, collectionElementType],
                returnType: accumulatorType
            )))
            if let lambdaExpr = ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                sema.bindings.markCollectionHOFLambdaExpr(args[0].expr)
            }
            _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: lambdaExpectedType)
            if isSequenceReceiver {
                resultType = makeSyntheticSequenceType(
                    symbols: sema.symbols,
                    types: sema.types,
                    interner: interner,
                    elementType: collectionElementType
                )
            } else if let listSymbol = sema.symbols.lookupByShortName(interner.intern("List")).first {
                resultType = sema.types.make(.classType(ClassType(
                    classSymbol: listSymbol,
                    args: [.invariant(accumulatorType)],
                    nullability: .nonNull
                )))
            } else {
                resultType = sema.types.anyType
            }
            let sourceTypeArguments = isIterableRunningReduce
                ? [accumulatorType, collectionElementType]
                : [collectionElementType]
            let didBindSource = isIterableRunningReduce
                ? bindBundledIterableSourceFunction(typeArguments: sourceTypeArguments)
                : bindBundledListSourceFunction(typeArguments: sourceTypeArguments)
            if didBindSource {
                if let lambdaExpr = ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                    sema.bindings.unmarkCollectionHOFLambdaExpr(args[0].expr)
                }
            }
            if isSequenceReceiver {
                sourceBackedSequenceAggregateTypeArguments = [collectionElementType]
            }

        case knownNames.runningReduceIndexed:
            guard args.count == 1 else {
                ctx.sema.diagnostics.error(
                    "KSWIFTK-SEMA-0024",
                    "runningReduceIndexed() expects 1 argument (a lambda), but \(args.count) were supplied.",
                    range: ast.arena.exprRange(id)
                )
                return driver.helpers.bindAndReturnErrorType(id, sema: sema)
            }
            let isIterableRunningReduce = !isSequenceReceiver
                && !receiverClassifier.isConcreteListLikeType(receiverType)
            let accumulatorType: TypeID = if isIterableRunningReduce,
                                              let annotations = driver.exprChecker.resolveLambdaParamAnnotations(
                                                  args[0].expr,
                                                  ctx: ctx,
                                                  paramCount: 3
                                              ),
                                              let annotated = annotations[1]
            {
                annotated
            } else {
                collectionElementType
            }
            let lambdaExpectedType = sema.types.make(.functionType(FunctionType(
                params: [sema.types.intType, accumulatorType, collectionElementType],
                returnType: accumulatorType
            )))
            if let lambdaExpr = ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                sema.bindings.markCollectionHOFLambdaExpr(args[0].expr)
            }
            _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: lambdaExpectedType)
            if isSequenceReceiver {
                resultType = makeSyntheticSequenceType(
                    symbols: sema.symbols,
                    types: sema.types,
                    interner: interner,
                    elementType: collectionElementType
                )
            } else if let listSymbol = sema.symbols.lookupByShortName(interner.intern("List")).first {
                resultType = sema.types.make(.classType(ClassType(
                    classSymbol: listSymbol,
                    args: [.invariant(accumulatorType)],
                    nullability: .nonNull
                )))
            } else {
                resultType = sema.types.anyType
            }
            let sourceTypeArguments = isIterableRunningReduce
                ? [accumulatorType, collectionElementType]
                : [collectionElementType]
            let didBindSource = isIterableRunningReduce
                ? bindBundledIterableSourceFunction(typeArguments: sourceTypeArguments)
                : bindBundledListSourceFunction(typeArguments: sourceTypeArguments)
            if didBindSource {
                if let lambdaExpr = ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                    sema.bindings.unmarkCollectionHOFLambdaExpr(args[0].expr)
                }
            }
            if isSequenceReceiver {
                sourceBackedSequenceAggregateTypeArguments = [collectionElementType]
            }

        case knownNames.sortedBy, knownNames.sortedByDescending, knownNames.sortBy, knownNames.sortByDescending:
            let isInPlaceMutation = calleeName == knownNames.sortBy || calleeName == knownNames.sortByDescending
            guard args.count == 1 else {
                let failedType = isInPlaceMutation ? sema.types.unitType : sema.types.anyType
                sema.bindings.bindExprType(id, type: failedType)
                return failedType
            }
            let lambdaExpectedType = sema.types.make(.functionType(FunctionType(
                params: [collectionElementType],
                returnType: sema.types.nullableAnyType
            )))
            if let lambdaExpr = ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                sema.bindings.markCollectionHOFLambdaExpr(args[0].expr)
            }
            _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: lambdaExpectedType)
            let selectorType: TypeID = if case let .lambdaLiteral(_, bodyExpr, _, _) = ast.arena.expr(args[0].expr) {
                sema.types.makeNonNullable(sema.bindings.exprType(for: bodyExpr) ?? sema.types.anyType)
            } else if let lambdaExprType = sema.bindings.exprType(for: args[0].expr),
                      case let .functionType(fnType) = sema.types.kind(of: lambdaExprType)
            {
                sema.types.makeNonNullable(fnType.returnType)
            } else {
                sema.types.anyType
            }
            if selectorType != sema.types.anyType {
                let primitiveComparableTypes: Set<TypeID> = [
                    sema.types.intType,
                    sema.types.longType,
                    sema.types.floatType,
                    sema.types.doubleType,
                    sema.types.charType,
                    sema.types.stringType,
                    sema.types.make(.primitive(.uint, .nonNull)),
                    sema.types.make(.primitive(.ulong, .nonNull)),
                ]
                let isPrimitiveComparable = primitiveComparableTypes.contains(selectorType)
                let isNominalComparable: Bool
                if let comparableSymbol = sema.types.comparableInterfaceSymbol {
                    let comparableSelectorType = sema.types.make(.classType(ClassType(
                        classSymbol: comparableSymbol,
                        args: [.invariant(selectorType)],
                        nullability: .nonNull
                    )))
                    isNominalComparable = sema.types.isSubtype(selectorType, comparableSelectorType)
                } else {
                    isNominalComparable = false
                }
                if !isPrimitiveComparable, !isNominalComparable {
                    ctx.sema.diagnostics.error(
                        "KSWIFTK-SEMA-BOUND",
                        "Type argument does not satisfy upper bound constraint.",
                        range: ast.arena.exprRange(id)
                    )
                    let failedType = isInPlaceMutation ? sema.types.unitType : (safeCall ? sema.types.nullableAnyType : sema.types.anyType)
                    sema.bindings.bindExprType(id, type: failedType)
                    return failedType
                }
            }
            if bindBundledListSourceFunction(typeArguments: [collectionElementType, selectorType]) {
                if let lambdaExpr = ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                    sema.bindings.unmarkCollectionHOFLambdaExpr(args[0].expr)
                }
            }
            if isInPlaceMutation {
                resultType = sema.types.unitType
            } else if isSequenceReceiver {
                resultType = receiverType
            } else {
                resultType = listResultType
            }
            if !isInPlaceMutation, isSequenceReceiver {
                sourceBackedSequenceAggregateTypeArguments = [collectionElementType, selectorType]
            }
            if !isInPlaceMutation, !isSequenceReceiver {
                sourceBackedIterableAggregateTypeArguments = [collectionElementType, selectorType]
            }

        case knownNames.sort, knownNames.sorted, knownNames.sortedDescending:
            let isInPlaceMutation = calleeName == knownNames.sort
            guard args.isEmpty else {
                let failedType = isInPlaceMutation ? sema.types.unitType : sema.types.anyType
                sema.bindings.bindExprType(id, type: failedType)
                return failedType
            }
            if let comparableSymbol = sema.types.comparableInterfaceSymbol {
                let comparableElementType = sema.types.make(.classType(ClassType(
                    classSymbol: comparableSymbol,
                    args: [.invariant(collectionElementType)],
                    nullability: .nonNull
                )))
                if !sema.types.isSubtype(collectionElementType, comparableElementType) {
                    ctx.sema.diagnostics.error(
                        "KSWIFTK-SEMA-BOUND",
                        "Type argument does not satisfy upper bound constraint.",
                        range: ast.arena.exprRange(id)
                    )
                    let failedType = isInPlaceMutation ? sema.types.unitType : (safeCall ? sema.types.nullableAnyType : sema.types.anyType)
                    sema.bindings.bindExprType(id, type: failedType)
                    return failedType
                }
            }
            if !bindBundledListSourceFunction(typeArguments: [collectionElementType]) {
                _ = bindBundledIterableSourceFunction(typeArguments: [collectionElementType])
            }
            if isInPlaceMutation {
                resultType = sema.types.unitType
            } else if isSequenceReceiver {
                resultType = receiverType
            } else {
                resultType = listResultType
            }

        case knownNames.sortedWith, knownNames.sortedArrayWith, knownNames.sortWith:
            let isInPlaceMutation = calleeName == knownNames.sortWith
            guard args.count == 1 else {
                let failedType = isInPlaceMutation ? sema.types.unitType : sema.types.anyType
                sema.bindings.bindExprType(id, type: failedType)
                return failedType
            }
            let usesRuntimeFunctionPointerComparator = calleeName == knownNames.sortedArrayWith
            let functionExpectedType = sema.types.make(.functionType(FunctionType(
                params: [collectionElementType, collectionElementType],
                returnType: sema.types.intType
            )))
            let comparatorFQName: [InternedString] = [interner.intern("kotlin"), interner.intern("Comparator")]
            let comparatorExpectedType: TypeID? = if let comparatorSymbol = sema.symbols.lookup(fqName: comparatorFQName) {
                sema.types.make(.classType(ClassType(
                    classSymbol: comparatorSymbol,
                    args: [.in(collectionElementType)],
                    nullability: .nonNull
                )))
            } else {
                nil
            }
            if usesRuntimeFunctionPointerComparator {
                if let lambdaExpr = ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                    sema.bindings.markCollectionHOFLambdaExpr(args[0].expr)
                    _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: functionExpectedType)
                } else {
                    _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: nil)
                }
            } else if isSequenceReceiver {
                let argExpr = ast.arena.expr(args[0].expr)
                if argExpr?.isLambdaOrCallableRef == true {
                    _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: comparatorExpectedType)
                } else {
                    _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: nil)
                }
            } else if (calleeName == knownNames.sortedWith || calleeName == knownNames.sortWith),
                      receiverClassifier.isConcreteListLikeType(receiverType) || isListFactoryReceiver
            {
                let argExpr = ast.arena.expr(args[0].expr)
                if argExpr?.isLambdaOrCallableRef == true {
                    _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: functionExpectedType)
                    _ = bindBundledListSourceFunction(
                        typeArguments: [collectionElementType],
                        matchingParameterType: functionExpectedType
                    )
                } else if case .nameRef = argExpr {
                    _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: nil)
                    let argType = sema.bindings.exprType(for: args[0].expr) ?? sema.types.anyType
                    let argKind = sema.types.kind(of: argType)
                    if case .functionType = argKind {
                        _ = bindBundledListSourceFunction(
                            typeArguments: [collectionElementType],
                            matchingParameterType: functionExpectedType
                        )
                    } else {
                        _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: comparatorExpectedType)
                        _ = bindBundledListSourceFunction(
                            typeArguments: [collectionElementType],
                            matchingParameterType: comparatorExpectedType ?? sema.types.nothingType
                        )
                    }
                } else {
                    _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: comparatorExpectedType)
                    _ = bindBundledListSourceFunction(
                        typeArguments: [collectionElementType],
                        matchingParameterType: comparatorExpectedType ?? sema.types.nothingType
                    )
                }
            } else if calleeName == knownNames.sortedWith, !isSequenceReceiver {
                let argExpr = ast.arena.expr(args[0].expr)
                if argExpr?.isLambdaOrCallableRef == true {
                    _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: comparatorExpectedType)
                } else {
                    _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: nil)
                }
                if isComparatorTypedArgument(args[0].expr) {
                    sourceBackedIterableAggregateTypeArguments = [collectionElementType]
                }
            } else {
                _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: nil)
            }
            if isInPlaceMutation {
                resultType = sema.types.unitType
            } else if calleeName == knownNames.sortedArrayWith {
                resultType = receiverType
            } else if isSequenceReceiver {
                resultType = receiverType
            } else {
                resultType = listResultType
            }
            if !isInPlaceMutation, isSequenceReceiver {
                sourceBackedSequenceAggregateTypeArguments = [collectionElementType]
            }

        case knownNames.maxWith, knownNames.minWith, knownNames.maxWithOrNull, knownNames.minWithOrNull:
            guard args.count == 1 else {
                let failedType = (calleeName == knownNames.maxWithOrNull || calleeName == knownNames.minWithOrNull)
                    ? sema.types.makeNullable(sema.types.errorType)
                    : sema.types.errorType
                sema.bindings.bindExprType(id, type: failedType)
                return failedType
            }
            let comparatorFQName: [InternedString] = [interner.intern("kotlin"), interner.intern("Comparator")]
            let comparatorExpectedType: TypeID? = if let comparatorSymbol = sema.symbols.lookup(fqName: comparatorFQName) {
                sema.types.make(.classType(ClassType(
                    classSymbol: comparatorSymbol,
                    args: [.in(collectionElementType)],
                    nullability: .nonNull
                )))
            } else {
                nil
            }
            _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: comparatorExpectedType)
            if isMapReceiver,
               calleeName == knownNames.maxWith || calleeName == knownNames.minWith
                   || calleeName == knownNames.maxWithOrNull || calleeName == knownNames.minWithOrNull
            {
                _ = bindBundledMapSourceFunction(locals: &locals)
            } else if !isSequenceReceiver, bindBundledListSourceFunction(typeArguments: [collectionElementType]) {
                if let lambdaExpr = ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                    sema.bindings.unmarkCollectionHOFLambdaExpr(args[0].expr)
                }
            }
            if isComparatorTypedArgument(args[0].expr) {
                sourceBackedIterableAggregateTypeArguments = [collectionElementType]
            }
            resultType = (calleeName == knownNames.maxWithOrNull || calleeName == knownNames.minWithOrNull)
                ? sema.types.makeNullable(collectionElementType)
                : collectionElementType

        case knownNames.maxOfWith, knownNames.minOfWith, knownNames.maxOfWithOrNull, knownNames.minOfWithOrNull:
            guard args.count == 2 else {
                let failedType = (calleeName == knownNames.maxOfWithOrNull || calleeName == knownNames.minOfWithOrNull)
                    ? sema.types.makeNullable(sema.types.errorType)
                    : sema.types.errorType
                sema.bindings.bindExprType(id, type: failedType)
                return failedType
            }
            let selectorExpectedType = sema.types.make(.functionType(FunctionType(
                params: [collectionElementType],
                returnType: sema.types.nullableAnyType
            )))
            if let lambdaExpr = ast.arena.expr(args[1].expr), lambdaExpr.isLambdaOrCallableRef {
                sema.bindings.markCollectionHOFLambdaExpr(args[1].expr)
            }
            _ = driver.inferExpr(args[1].expr, ctx: ctx, locals: &locals, expectedType: selectorExpectedType)
            let selectorResultType: TypeID = if case let .lambdaLiteral(_, bodyExpr, _, _) = ast.arena.expr(args[1].expr) {
                sema.types.makeNonNullable(sema.bindings.exprType(for: bodyExpr) ?? sema.types.anyType)
            } else if let lambdaExprType = sema.bindings.exprType(for: args[1].expr),
                      case let .functionType(fnType) = sema.types.kind(of: lambdaExprType)
            {
                sema.types.makeNonNullable(fnType.returnType)
            } else {
                sema.types.anyType
            }
            let comparatorFQName: [InternedString] = [interner.intern("kotlin"), interner.intern("Comparator")]
            let usesIterableMinComparator = (calleeName == knownNames.minOfWith || calleeName == knownNames.minOfWithOrNull)
                && !isSequenceReceiver
                && !isMapReceiver
                && !receiverClassifier.isConcreteListLikeType(receiverType)
                && !isListFactoryReceiver
            let comparatorExpectedType: TypeID? = if let comparatorSymbol = sema.symbols.lookup(fqName: comparatorFQName) {
                sema.types.make(.classType(ClassType(
                    classSymbol: comparatorSymbol,
                    args: [usesIterableMinComparator ? .in(selectorResultType) : .invariant(selectorResultType)],
                    nullability: .nonNull
                )))
            } else {
                nil
            }
            _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: comparatorExpectedType)
            if isMapReceiver,
               calleeName == knownNames.maxOfWith || calleeName == knownNames.minOfWith
                   || calleeName == knownNames.maxOfWithOrNull || calleeName == knownNames.minOfWithOrNull
            {
                if bindBundledMapSourceFunction(matchingLambdaReturnType: selectorResultType, locals: &locals) {
                    if let lambdaExpr = ast.arena.expr(args[1].expr), lambdaExpr.isLambdaOrCallableRef {
                        sema.bindings.unmarkCollectionHOFLambdaExpr(args[1].expr)
                    }
                    if let lambdaExpr = ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                        sema.bindings.unmarkCollectionHOFLambdaExpr(args[0].expr)
                    }
                }
            } else if bindBundledListSourceFunction(typeArguments: [collectionElementType, selectorResultType]) {
                if let lambdaExpr = ast.arena.expr(args[1].expr), lambdaExpr.isLambdaOrCallableRef {
                    sema.bindings.unmarkCollectionHOFLambdaExpr(args[1].expr)
                }
                if let lambdaExpr = ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                    sema.bindings.unmarkCollectionHOFLambdaExpr(args[0].expr)
                }
            }
            if isComparatorTypedArgument(args[0].expr) {
                sourceBackedIterableAggregateTypeArguments = [collectionElementType, selectorResultType]
            }
            resultType = (calleeName == knownNames.maxOfWithOrNull || calleeName == knownNames.minOfWithOrNull)
                ? sema.types.makeNullable(selectorResultType)
                : selectorResultType

            default:
                break
        }
        return nil
    }
}

// swiftlint:enable cyclomatic_complexity file_length function_body_length
