
extension CallTypeChecker {
    private enum CommonMemberCallFallback {
        case collection
        case regex
        case kFunction
        case string
        case file
        case array
        case range
    }

    func tryCommonMemberCallFallbacks(
        _ request: MemberCallInferenceRequest,
        isClassNameReceiver: Bool,
        collectionFallbackFirst: Bool,
        admitNominalIterableReceiver: Bool,
        locals: inout LocalBindings
    ) -> TypeID? {
        let fallbackOrder: [CommonMemberCallFallback] = collectionFallbackFirst
            ? [.collection, .regex, .kFunction, .string, .file, .array, .range]
            : [.regex, .kFunction, .string, .file, .collection, .array, .range]

        for fallback in fallbackOrder {
            let fallbackType: TypeID?
            switch fallback {
            case .collection:
                fallbackType = tryCollectionMemberFallback(
                    request.id,
                    calleeName: request.calleeName,
                    isClassNameReceiver: isClassNameReceiver,
                    safeCall: request.safeCall,
                    receiverID: request.receiverID,
                    args: request.args,
                    ctx: request.ctx,
                    expectedType: request.expectedType,
                    admitNominalIterableReceiver: admitNominalIterableReceiver,
                    locals: &locals
                )
            case .regex:
                fallbackType = tryRegexMemberFallback(
                    request.id,
                    calleeName: request.calleeName,
                    isClassNameReceiver: isClassNameReceiver,
                    safeCall: request.safeCall,
                    receiverID: request.receiverID,
                    args: request.args,
                    ctx: request.ctx,
                    locals: &locals
                )
            case .kFunction:
                fallbackType = tryKFunctionMemberFallback(
                    request.id,
                    calleeName: request.calleeName,
                    isClassNameReceiver: isClassNameReceiver,
                    safeCall: request.safeCall,
                    receiverID: request.receiverID,
                    args: request.args,
                    ctx: request.ctx,
                    locals: &locals
                )
            case .string:
                fallbackType = tryStringMemberFallback(
                    request.id,
                    calleeName: request.calleeName,
                    isClassNameReceiver: isClassNameReceiver,
                    safeCall: request.safeCall,
                    receiverID: request.receiverID,
                    args: request.args,
                    ctx: request.ctx,
                    locals: &locals
                )
            case .file:
                fallbackType = tryFileMemberFallback(
                    request.id,
                    calleeName: request.calleeName,
                    isClassNameReceiver: isClassNameReceiver,
                    safeCall: request.safeCall,
                    receiverID: request.receiverID,
                    args: request.args,
                    ctx: request.ctx,
                    locals: &locals
                )
            case .array:
                fallbackType = tryArrayMemberFallback(
                    request.id,
                    calleeName: request.calleeName,
                    isClassNameReceiver: isClassNameReceiver,
                    safeCall: request.safeCall,
                    receiverID: request.receiverID,
                    args: request.args,
                    ctx: request.ctx,
                    locals: &locals
                )
            case .range:
                fallbackType = tryRangeMemberFallback(
                    request.id,
                    calleeName: request.calleeName,
                    isClassNameReceiver: isClassNameReceiver,
                    safeCall: request.safeCall,
                    receiverID: request.receiverID,
                    args: request.args,
                    ctx: request.ctx,
                    locals: &locals
                )
            }
            if let fallbackType {
                return fallbackType
            }
        }
        return nil
    }

    func tryRegexMemberFallback(
        _ id: ExprID,
        calleeName: InternedString,
        isClassNameReceiver: Bool,
        safeCall: Bool,
        receiverID: ExprID,
        args: [CallArgument],
        ctx: TypeInferenceContext,
        locals: inout LocalBindings
    ) -> TypeID? {
        let sema = ctx.sema
        let interner = ctx.interner
        guard !isClassNameReceiver else {
            return nil
        }
        let regexSymbol = sema.symbols.lookup(fqName: [
            interner.intern("kotlin"),
            interner.intern("text"),
            interner.intern("Regex"),
        ])
        let matchResultSymbol = sema.symbols.lookup(fqName: [
            interner.intern("kotlin"),
            interner.intern("text"),
            interner.intern("MatchResult"),
        ])
        let receiverType = sema.bindings.exprTypes[receiverID] ?? sema.types.anyType
        let nonNullReceiverType = sema.types.makeNonNullable(receiverType)
        let knownNames = KnownCompilerNames(interner: interner)

        if let regexSymbol {
            let regexType = sema.types.make(.classType(ClassType(
                classSymbol: regexSymbol,
                args: [],
                nullability: .nonNull
            )))
            if nonNullReceiverType == regexType {
                let listMatchResultType: TypeID
                if let listSymbol = sema.symbols.lookupNominal(fqName: [
                    interner.intern("kotlin"),
                    interner.intern("collections"),
                    interner.intern("List"),
                ]), let matchResultSymbol {
                    let matchResultType = sema.types.make(.classType(ClassType(
                        classSymbol: matchResultSymbol,
                        args: [],
                        nullability: .nonNull
                    )))
                    listMatchResultType = sema.types.make(.classType(ClassType(
                        classSymbol: listSymbol,
                        args: [.out(matchResultType)],
                        nullability: .nonNull
                    )))
                } else {
                    listMatchResultType = sema.types.anyType
                }
                let resultType: TypeID? = switch (calleeName, args.count) {
                case (knownNames.find, 1):
                    matchResultSymbol.map {
                        sema.types.makeNullable(sema.types.make(.classType(ClassType(
                            classSymbol: $0,
                            args: [],
                            nullability: .nonNull
                        ))))
                    } ?? sema.types.anyType
                case (knownNames.findAll, 1):
                    listMatchResultType
                case (knownNames.pattern, 0):
                    sema.types.stringType
                default:
                    nil
                }
                if let resultType {
                    if args.indices.contains(0) {
                        _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: sema.types.stringType)
                    }
                    let finalType = safeCall ? sema.types.makeNullable(resultType) : resultType
                    sema.bindings.bindExprType(id, type: finalType)
                    return finalType
                }
            }
        }

        if let matchResultSymbol {
            let matchResultType = sema.types.make(.classType(ClassType(
                classSymbol: matchResultSymbol,
                args: [],
                nullability: .nonNull
            )))
            if nonNullReceiverType == matchResultType {
                let nullableMatchResultType = sema.types.makeNullable(matchResultType)
                let resultType: TypeID? = switch (calleeName, args.count) {
                case (knownNames.value, 0):
                    sema.types.stringType
                case (knownNames.groupValues, 0):
                    if let listSymbol = sema.symbols.lookupNominal(fqName: [
                        interner.intern("kotlin"),
                        interner.intern("collections"),
                        interner.intern("List"),
                    ]) {
                        sema.types.make(.classType(ClassType(
                            classSymbol: listSymbol,
                            args: [.out(sema.types.stringType)],
                            nullability: .nonNull
                        )))
                    } else {
                        sema.types.anyType
                    }
                case (knownNames.component1, 0), (knownNames.component2, 0):
                    sema.types.stringType
                case (knownNames.next, 0):
                    nullableMatchResultType
                default:
                    nil
                }
                if let resultType {
                    let finalType = safeCall ? sema.types.makeNullable(resultType) : resultType
                    sema.bindings.bindExprType(id, type: finalType)
                    return finalType
                }
            }
        }
        return nil
    }

    func tryStringMemberFallback(
        _ id: ExprID,
        calleeName: InternedString,
        isClassNameReceiver: Bool,
        safeCall: Bool,
        receiverID: ExprID,
        args: [CallArgument],
        ctx: TypeInferenceContext,
        locals: inout LocalBindings
    ) -> TypeID? {
        let sema = ctx.sema
        let interner = ctx.interner
        guard !isClassNameReceiver else {
            return nil
        }
        let receiverType = sema.bindings.exprTypes[receiverID] ?? sema.types.anyType
        guard sema.types.isSubtype(sema.types.makeNonNullable(receiverType), sema.types.stringType) else {
            return nil
        }

        let knownNames = KnownCompilerNames(interner: interner)
        if calleeName == knownNames.replace, args.count == 2 {
            let firstType = sema.bindings.exprType(for: args[0].expr)
                ?? driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals)
            let secondType = sema.bindings.exprType(for: args[1].expr)
                ?? driver.inferExpr(args[1].expr, ctx: ctx, locals: &locals)
            let firstIsCharLiteral: Bool
            if case .charLiteral? = ctx.ast.arena.expr(args[0].expr) {
                firstIsCharLiteral = true
            } else {
                firstIsCharLiteral = false
            }
            let secondIsCharLiteral: Bool
            if case .charLiteral? = ctx.ast.arena.expr(args[1].expr) {
                secondIsCharLiteral = true
            } else {
                secondIsCharLiteral = false
            }
            let firstIsChar = sema.types.makeNonNullable(firstType) == sema.types.charType
                || firstIsCharLiteral
            let secondIsChar = sema.types.makeNonNullable(secondType) == sema.types.charType
                || secondIsCharLiteral
            if firstIsChar || secondIsChar {
                guard firstType == sema.types.charType,
                      secondType == sema.types.charType
                else {
                    return nil
                }
            }
        }
        let regexType = sema.symbols.lookup(fqName: [
            interner.intern("kotlin"),
            interner.intern("text"),
            interner.intern("Regex"),
        ]).map {
            sema.types.make(.classType(ClassType(classSymbol: $0, args: [], nullability: .nonNull)))
        }
        let listStringType: TypeID = if let listSymbol = sema.symbols.lookupNominal(fqName: [
            interner.intern("kotlin"),
            interner.intern("collections"),
            interner.intern("List"),
        ]) {
            sema.types.make(.classType(ClassType(
                classSymbol: listSymbol,
                args: [.out(sema.types.stringType)],
                nullability: .nonNull
            )))
        } else {
            sema.types.anyType
        }

        let resultType: TypeID? = switch (calleeName, args.count) {
        case (knownNames.toRegex, 0), (knownNames.toRegex, 1):
            regexType ?? sema.types.anyType
        case (knownNames.indexOf, 1), (knownNames.indexOf, 2), (knownNames.lastIndexOf, 1), (knownNames.lastIndexOf, 2):
            sema.types.intType
        case (knownNames.indexOfFirst, 1), (knownNames.indexOfLast, 1):
            sema.types.intType
        case (knownNames.lines, 0):
            listStringType
        case (knownNames.lineSequence, 0):
            makeSyntheticSequenceType(
                symbols: sema.symbols,
                types: sema.types,
                interner: interner,
                elementType: sema.types.stringType
            )
        case (knownNames.asSequence, 0):
            makeSyntheticSequenceType(
                symbols: sema.symbols,
                types: sema.types,
                interner: interner,
                elementType: sema.types.charType
            )
        case (knownNames.trim, 1),
             (knownNames.trimStart, 1),
             (knownNames.trimEnd, 1):
            sema.types.stringType
        case (knownNames.ifBlank, 1), (knownNames.ifEmpty, 1):
            sema.types.stringType
        case (knownNames.zipWithNext, 1): {
            let charType = sema.types.make(.primitive(.char, .nonNull))
            let lambdaExpectedType = sema.types.make(.functionType(FunctionType(
                params: [charType, charType],
                returnType: sema.types.nullableAnyType,
                isSuspend: false,
                nullability: .nonNull
            )))
            if let lambdaExpr = ctx.ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                sema.bindings.markCollectionHOFLambdaExpr(args[0].expr)
            }
            let lambdaType = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: lambdaExpectedType)
            let bodyType: TypeID = if case let .functionType(fnType) = sema.types.kind(of: lambdaType) {
                fnType.returnType
            } else {
                sema.bindings.exprTypes[args[0].expr].flatMap { typeID in
                    if case let .functionType(fnType) = sema.types.kind(of: typeID) {
                        return fnType.returnType
                    }
                    return nil
                } ?? sema.types.anyType
            }
            let listType: TypeID = if let listSymbol = sema.symbols.lookupNominal(fqName: [
                interner.intern("kotlin"),
                interner.intern("collections"),
                interner.intern("List"),
            ]) {
                sema.types.make(.classType(ClassType(
                    classSymbol: listSymbol,
                    args: [.out(bodyType)],
                    nullability: .nonNull
                )))
            } else {
                sema.types.anyType
            }
            let fqName = [
                interner.intern("kotlin"),
                interner.intern("text"),
                calleeName,
            ]
            if let chosen = sema.symbols.lookupAll(fqName: fqName).first(where: { candidate in
                guard let signature = sema.symbols.functionSignature(for: candidate) else {
                    return false
                }
                return signature.receiverType == sema.types.stringType
                    && signature.parameterTypes.count == 1
            }) {
                sema.bindings.bindCall(
                    id,
                    binding: CallBinding(
                        chosenCallee: chosen,
                        substitutedTypeArguments: [bodyType],
                        parameterMapping: [0: 0]
                    )
                )
                sema.bindings.bindCallableTarget(id, target: .symbol(chosen))
            }
            return listType
        }()
        case (knownNames.matches, 1), (knownNames.contains, 1):
            sema.types.booleanType
        case (knownNames.split, 1):
            listStringType
        case (knownNames.replace, 2):
            sema.types.stringType
        case (knownNames.replaceFirst, 2):
            sema.types.stringType
        case (knownNames.chunked, 1):
            listStringType
        case (knownNames.windowed, 1):
            listStringType
        case (knownNames.windowed, 2):
            listStringType
        case (knownNames.windowed, 3):
            listStringType
        default:
            nil
        }
        guard let resultType else {
            return nil
        }

        if calleeName == knownNames.toRegex {
            sema.bindings.bindExprType(id, type: resultType)
            return safeCall ? sema.types.makeNullable(resultType) : resultType
        }
        let charType = sema.types.charType
        func stringSearchNeedleExpectedType(for argID: ExprID) -> TypeID? {
            if let boundType = sema.bindings.exprTypes[argID] {
                let nonNullBoundType = sema.types.makeNonNullable(boundType)
                if sema.types.isSubtype(nonNullBoundType, charType) {
                    return charType
                }
                if sema.types.isSubtype(nonNullBoundType, sema.types.stringType) {
                    return sema.types.stringType
                }
            }
            guard let expr = ctx.ast.arena.expr(argID) else {
                return nil
            }
            switch expr {
            case .charLiteral:
                return charType
            case .stringLiteral:
                return sema.types.stringType
            default:
                return nil
            }
        }
        if calleeName == knownNames.indexOf, args.indices.contains(0),
           let expectedType = stringSearchNeedleExpectedType(for: args[0].expr)
        {
            _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: expectedType)
        }
        if calleeName == knownNames.indexOf, args.indices.contains(1) {
            _ = driver.inferExpr(args[1].expr, ctx: ctx, locals: &locals, expectedType: sema.types.intType)
        }
        if calleeName == knownNames.lastIndexOf, args.indices.contains(0),
           let expectedType = stringSearchNeedleExpectedType(for: args[0].expr)
        {
            _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: expectedType)
        }
        if calleeName == knownNames.lastIndexOf, args.indices.contains(1) {
            _ = driver.inferExpr(args[1].expr, ctx: ctx, locals: &locals, expectedType: sema.types.intType)
        }
        if args.indices.contains(0), let regexType {
            let expectedType = calleeName == knownNames.replace || calleeName == knownNames.replaceFirst
                || calleeName == knownNames.contains || calleeName == knownNames.matches || calleeName == knownNames.split
                ? regexType
                : nil
            if let expectedType {
                _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: expectedType)
            }
        }
        if calleeName == knownNames.indexOfFirst || calleeName == knownNames.indexOfLast
            || calleeName == knownNames.trim || calleeName == knownNames.trimStart || calleeName == knownNames.trimEnd
        {
            let expectedType = sema.types.make(.functionType(FunctionType(
                params: [charType],
                returnType: sema.types.booleanType,
                isSuspend: false,
                nullability: .nonNull
            )))
            if args.indices.contains(0) {
                if let lambdaExpr = ctx.ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                    sema.bindings.markCollectionHOFLambdaExpr(args[0].expr)
                }
                _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: expectedType)
            }
        }
        if calleeName == knownNames.replace || calleeName == knownNames.replaceFirst, args.indices.contains(1) {
            _ = driver.inferExpr(args[1].expr, ctx: ctx, locals: &locals, expectedType: sema.types.stringType)
        }
        if calleeName == knownNames.ifBlank || calleeName == knownNames.ifEmpty, args.indices.contains(0) {
            let expectedType = sema.types.make(.functionType(FunctionType(
                params: [],
                returnType: sema.types.stringType,
                isSuspend: false,
                nullability: .nonNull
            )))
            if let lambdaExpr = ctx.ast.arena.expr(args[0].expr), lambdaExpr.isLambdaOrCallableRef {
                sema.bindings.markCollectionHOFLambdaExpr(args[0].expr)
            }
            _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: expectedType)
        }
        if calleeName == knownNames.chunked, args.indices.contains(0) {
            _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: sema.types.intType)
        }
        if calleeName == knownNames.windowed {
            if args.indices.contains(0) {
                _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: sema.types.intType)
            }
            if args.indices.contains(1) {
                _ = driver.inferExpr(args[1].expr, ctx: ctx, locals: &locals, expectedType: sema.types.intType)
            }
            if args.indices.contains(2) {
                _ = driver.inferExpr(args[2].expr, ctx: ctx, locals: &locals, expectedType: sema.types.booleanType)
            }
        }

        let finalType = safeCall ? sema.types.makeNullable(resultType) : resultType
        sema.bindings.bindExprType(id, type: finalType)
        return finalType
    }

    func tryFileMemberFallback(
        _ id: ExprID,
        calleeName: InternedString,
        isClassNameReceiver: Bool,
        safeCall: Bool,
        receiverID: ExprID,
        args: [CallArgument],
        ctx: TypeInferenceContext,
        locals: inout LocalBindings
    ) -> TypeID? {
        let sema = ctx.sema
        let interner = ctx.interner
        let knownNames = KnownCompilerNames(interner: interner)
        guard !isClassNameReceiver else {
            return nil
        }
        let receiverType = sema.bindings.exprTypes[receiverID] ?? sema.types.anyType
        let nonNullReceiverType = sema.types.makeNonNullable(receiverType)
        guard let (_, owner) = resolveClassTypeSymbol(nonNullReceiverType, sema: sema),
              owner.fqName.count == 3,
              owner.fqName[0] == knownNames.java,
              owner.fqName[1] == knownNames.io,
              owner.fqName[2] == knownNames.file
        else {
            return nil
        }

        guard calleeName == knownNames.appendText, args.count == 1 else {
            return nil
        }

        _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: sema.types.stringType)
        let finalType = safeCall ? sema.types.makeNullable(sema.types.unitType) : sema.types.unitType
        sema.bindings.bindExprType(id, type: finalType)
        return finalType
    }

    func tryNativePlacementAllocExtensionFallback(
        _ id: ExprID,
        calleeName: InternedString,
        isClassNameReceiver: Bool,
        safeCall: Bool,
        receiverID: ExprID,
        args: [CallArgument],
        explicitTypeArgs: [TypeID],
        ctx: TypeInferenceContext
    ) -> TypeID? {
        let sema = ctx.sema
        let interner = ctx.interner
        let knownNames = KnownCompilerNames(interner: interner)
        guard !isClassNameReceiver,
              args.isEmpty,
              explicitTypeArgs.count == 1,
              let typeArg = resolvedExplicitTypeArgument(at: 0, in: explicitTypeArgs),
              calleeName == knownNames.alloc
        else {
            return nil
        }

        let cinteropPkg = [interner.intern("kotlinx"), interner.intern("cinterop")]
        guard let nativePlacementSymbol = sema.symbols.lookup(
            fqName: cinteropPkg + [interner.intern("NativePlacement")]
        ) else {
            return nil
        }
        let nativePlacementType = sema.types.make(.classType(ClassType(
            classSymbol: nativePlacementSymbol,
            args: [],
            nullability: .nonNull
        )))
        let receiverType = sema.bindings.exprTypes[receiverID] ?? sema.types.anyType
        let nonNullReceiverType = sema.types.makeNonNullable(receiverType)
        guard sema.types.isSubtype(nonNullReceiverType, nativePlacementType) else {
            return nil
        }

        let allocFQName = cinteropPkg + [interner.intern("alloc")]
        guard let chosen = sema.symbols.lookupAll(fqName: allocFQName).first(where: { candidate in
            guard let signature = sema.symbols.functionSignature(for: candidate) else {
                return false
            }
            return signature.receiverType == nativePlacementType
                && signature.parameterTypes.isEmpty
                && signature.typeParameterSymbols.count == 1
        }) else {
            return nil
        }

        sema.bindings.bindCall(
            id,
            binding: CallBinding(
                chosenCallee: chosen,
                substitutedTypeArguments: [typeArg],
                parameterMapping: [:]
            )
        )
        sema.bindings.bindCallableTarget(id, target: .symbol(chosen))
        let finalType = safeCall ? sema.types.makeNullable(typeArg) : typeArg
        sema.bindings.bindExprType(id, type: finalType)
        return finalType
    }

    func tryNativeCInteropReadValueExtensionFallback(
        _ id: ExprID,
        calleeName: InternedString,
        isClassNameReceiver: Bool,
        safeCall: Bool,
        receiverID: ExprID,
        args: [CallArgument],
        ctx: TypeInferenceContext
    ) -> TypeID? {
        let sema = ctx.sema
        let interner = ctx.interner
        let knownNames = KnownCompilerNames(interner: interner)
        guard !isClassNameReceiver,
              args.isEmpty,
              calleeName == knownNames.readValue
        else {
            return nil
        }

        let cinteropPkg = [interner.intern("kotlinx"), interner.intern("cinterop")]
        guard let cStructVarSymbol = sema.symbols.lookup(
            fqName: cinteropPkg + [interner.intern("CStructVar")]
        ),
              let cValueSymbol = sema.symbols.lookup(
                  fqName: cinteropPkg + [interner.intern("CValue")]
              )
        else {
            return nil
        }
        let cStructVarType = sema.types.make(.classType(ClassType(
            classSymbol: cStructVarSymbol,
            args: [],
            nullability: .nonNull
        )))

        let receiverType = sema.bindings.exprTypes[receiverID] ?? sema.types.anyType
        let nonNullReceiverType = sema.types.makeNonNullable(receiverType)
        let receiverSatisfiesCStructVar: Bool = {
            if sema.types.isSubtype(nonNullReceiverType, cStructVarType) {
                return true
            }
            if case let .typeParam(typeParam) = sema.types.kind(of: nonNullReceiverType) {
                let upperBounds = sema.symbols.typeParameterUpperBounds(for: typeParam.symbol)
                return upperBounds.contains { sema.types.isSubtype($0, cStructVarType) }
            }
            return false
        }()
        guard receiverSatisfiesCStructVar else {
            return nil
        }

        let readValueFQName = cinteropPkg + [interner.intern("readValue")]
        guard let chosen = sema.symbols.lookupAll(fqName: readValueFQName).first(where: { candidate in
            guard let signature = sema.symbols.functionSignature(for: candidate),
                  let recv = signature.receiverType,
                  signature.parameterTypes.isEmpty,
                  signature.typeParameterSymbols.count == 1
            else {
                return false
            }
            return sema.types.kind(of: recv) == .typeParam(TypeParamType(
                symbol: signature.typeParameterSymbols[0],
                nullability: .nonNull
            ))
        }) else {
            return nil
        }

        let returnType = sema.types.make(.classType(ClassType(
            classSymbol: cValueSymbol,
            args: [.invariant(nonNullReceiverType)],
            nullability: .nonNull
        )))
        sema.bindings.bindCall(
            id,
            binding: CallBinding(
                chosenCallee: chosen,
                substitutedTypeArguments: [nonNullReceiverType],
                parameterMapping: [:]
            )
        )
        sema.bindings.bindCallableTarget(id, target: .symbol(chosen))
        let finalType = safeCall ? sema.types.makeNullable(returnType) : returnType
        sema.bindings.bindExprType(id, type: finalType)
        return finalType
    }

}
