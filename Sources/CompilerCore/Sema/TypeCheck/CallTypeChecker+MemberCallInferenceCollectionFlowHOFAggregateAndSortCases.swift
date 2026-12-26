// swiftlint:disable file_length function_body_length cyclomatic_complexity

extension CallTypeChecker.MemberCallCollectionFlowContext {
    func inferCollectionHOFAggregateAndSortCases(locals: inout LocalBindings) -> TypeID? {
        if checker.requiresDeclaredReductionValue(named: calleeName, args: args, receiverType: receiverType, ctx: ctx) {
            didReturnNil = true
            return nil
        }
        switch calleeName {
        case knownNames.foldIndexed:
            if checker.requiresDeclaredSequenceIndexedFoldValue(named: calleeName, args: args, receiverType: receiverType, ctx: ctx) {
                didReturnNil = true
                return nil
            }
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
            let lambdaExpectedType = sema.types.make(.functionType(FunctionType(
                params: [sema.types.intType, accumulatorType, collectionElementType],
                returnType: accumulatorType
            )))
            if let lambdaExpr = ast.arena.expr(args[1].expr), lambdaExpr.isLambdaOrCallableRef {
                sema.bindings.markCollectionHOFLambdaExpr(args[1].expr)
            }
            _ = driver.inferExpr(args[1].expr, ctx: ctx, locals: &locals, expectedType: lambdaExpectedType)
            resultType = accumulatorType
            if isSequenceReceiver {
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

        case knownNames.sorted, knownNames.sortedDescending:
            guard args.isEmpty else {
                let failedType = sema.types.anyType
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
                    let failedType = safeCall ? sema.types.nullableAnyType : sema.types.anyType
                    sema.bindings.bindExprType(id, type: failedType)
                    return failedType
                }
            }
            if !bindBundledListSourceFunction(typeArguments: [collectionElementType]) {
                _ = bindBundledIterableSourceFunction(typeArguments: [collectionElementType])
            }
            if isSequenceReceiver {
                resultType = receiverType
            } else {
                resultType = listResultType
            }

        case knownNames.sortedWith where isSequenceReceiver, knownNames.sortedArrayWith:
            guard args.count == 1 else {
                let failedType = sema.types.anyType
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
            }
            resultType = receiverType
            if isSequenceReceiver {
                sourceBackedSequenceAggregateTypeArguments = [collectionElementType]
            }

        case knownNames.maxWith, knownNames.minWith, knownNames.maxWithOrNull, knownNames.minWithOrNull:
            // A non-lambda comparator or unusual arity needs actual overload
            // applicability, not the collection element result shortcut.
            // Keep contextual SAM-lambda inference and bootstrap compatibility.
            let isNominalSet: Bool = {
                guard let (classType, symbol) = resolveClassTypeSymbol(receiverType, sema: sema)
                else { return false }
                return classType.args.count == 1 && symbol.fqName == knownNames.kotlinCollectionsSetFQName
            }()
            if receiverClassifier.isConcreteListLikeType(receiverType) || isNominalSet,
               (args.count != 1 || ast.arena.expr(args[0].expr)?.isLambdaOrCallableRef != true),
               sema.symbols.lookupAll(fqName: [
                   interner.intern("kotlin"), interner.intern("collections"), calleeName,
               ]).contains(where: {
                   sema.symbols.isSourceBackedSymbol($0) && !sema.symbols.isSyntheticStubSymbol($0)
               })
            {
                didReturnNil = true
                return nil
            }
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
            // Source selection must constrain the comparator and selector
            // together. Do not force a selector result for a scalar comparator
            // or an unrelated lexical overload. Preserve the special context
            // for comparator SAM literals and the source-free bootstrap.
            let isNominalSet: Bool = {
                guard let (classType, symbol) = resolveClassTypeSymbol(receiverType, sema: sema)
                else { return false }
                return classType.args.count == 1 && symbol.fqName == knownNames.kotlinCollectionsSetFQName
            }()
            if receiverClassifier.isConcreteListLikeType(receiverType) || isNominalSet,
               (args.count != 2 || ast.arena.expr(args[0].expr)?.isLambdaOrCallableRef != true),
               sema.symbols.lookupAll(fqName: [
                   interner.intern("kotlin"), interner.intern("collections"), calleeName,
               ]).contains(where: {
                   sema.symbols.isSourceBackedSymbol($0) && !sema.symbols.isSyntheticStubSymbol($0)
               })
            {
                didReturnNil = true
                return nil
            }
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
