import Foundation

extension CallTypeChecker {

    func tryBindSyntheticStringMemberFallback(
        _ id: ExprID,
        calleeName: InternedString,
        receiverType: TypeID,
        args: [CallArgument],
        argTypes: [TypeID],
        range: SourceRange,
        ctx: TypeInferenceContext,
        expectedType: TypeID?,
        explicitTypeArgs: [TypeID],
        safeCall: Bool
    ) -> TypeID? {
        let sema = ctx.sema
        let interner = ctx.interner
        let candidates = ctx.cachedScopeLookup(calleeName).filter { candidate in
            guard isSyntheticStringMemberCandidate(
                candidate,
                named: calleeName,
                receiverType: receiverType,
                sema: sema,
                interner: interner
            ), let symbol = ctx.cachedSymbol(candidate) else { return false }
            // Do not resurrect a declaration rejected by ordinary visibility.
            return ctx.visibilityChecker.isAccessible(
                symbol, fromFile: ctx.currentFileID, enclosingClass: ctx.enclosingClassSymbol
            )
        }
        guard !candidates.isEmpty else {
            return nil
        }

        let resolvedArgs = zip(args, argTypes).map { argument, type in
            CallArg.source(argument, type: type, callRange: range, ast: ctx.ast)
        }
        let resolved = ctx.resolver.resolveCall(
            candidates: candidates,
            call: CallExpr(
                range: range,
                calleeName: calleeName,
                args: resolvedArgs,
                explicitTypeArgs: explicitTypeArgs
            ),
            expectedType: expectedType,
            implicitReceiverType: receiverType,
            ctx: ctx.sema
        )
        if let diagnostic = resolved.diagnostic {
            ctx.sema.diagnostics.emit(diagnostic)
            sema.bindings.bindExprType(id, type: sema.types.errorType)
            return sema.types.errorType
        }
        guard let chosen = resolved.chosenCallee else {
            return nil
        }

        let returnType = bindCallAndResolveReturnType(id, chosen: chosen, resolved: resolved, sema: sema)
        let finalType = safeCall ? sema.types.makeNullable(returnType) : returnType
        sema.bindings.bindExprType(id, type: finalType)
        return finalType
    }

    func isSyntheticStringMemberCandidate(
        _ symbolID: SymbolID,
        named calleeName: InternedString,
        receiverType actualReceiverType: TypeID? = nil,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        guard let symbol = sema.symbols.symbol(symbolID),
              symbol.fqName == [
                  interner.intern("kotlin"),
                  interner.intern("text"),
                  calleeName,
              ],
              let signature = sema.symbols.functionSignature(for: symbolID)
        else {
            return false
        }
        guard let candidateReceiverType = signature.receiverType else {
            return false
        }
        guard isSyntheticStringLikeType(candidateReceiverType, sema: sema) else {
            return false
        }
        if let actualReceiverType {
            return sema.types.isSubtype(
                sema.types.makeNonNullable(actualReceiverType),
                sema.types.makeNonNullable(candidateReceiverType)
            )
        }
        return true
    }

    func syntheticCharSequenceType(sema: SemaModule) -> TypeID? {
        guard let charSequenceSymbol = sema.types.charSequenceInterfaceSymbol else {
            return nil
        }
        return sema.types.make(.classType(ClassType(
            classSymbol: charSequenceSymbol,
            args: [],
            nullability: .nonNull
        )))
    }

    func isSyntheticStringLikeType(_ type: TypeID, sema: SemaModule) -> Bool {
        let nonNullType = sema.types.makeNonNullable(type)
        if nonNullType == sema.types.stringType {
            return true
        }
        guard let charSequenceType = syntheticCharSequenceType(sema: sema) else {
            return false
        }
        return nonNullType == charSequenceType
    }

    func getCollectionElementType(_ type: TypeID, sema: SemaModule, interner: StringInterner) -> TypeID {
        let knownNames = KnownCompilerNames(interner: interner)
        let nonNullType = sema.types.makeNonNullable(type)
        guard let (classType, symbol) = resolveClassTypeSymbol(nonNullType, sema: sema) else {
            return sema.types.anyType
        }

        if knownNames.isMapLikeSymbol(symbol),
           classType.args.count == 2
        {
            let keyType = switch classType.args[0] {
            case let .invariant(id), let .out(id), let .in(id): id
            case .star: sema.types.anyType
            }
            let valueType = switch classType.args[1] {
            case let .invariant(id), let .out(id), let .in(id): id
            case .star: sema.types.anyType
            }
            let entryFQName: [InternedString] = [
                interner.intern("kotlin"),
                interner.intern("collections"),
                interner.intern("Map"),
                interner.intern("Entry"),
            ]
            if let entrySymbol = sema.symbols.lookup(fqName: entryFQName) ?? sema.symbols.lookupByShortName(interner.intern("Entry")).first {
                return sema.types.make(.classType(ClassType(
                    classSymbol: entrySymbol,
                    args: [.out(keyType), .out(valueType)],
                    nullability: .nonNull
                )))
            }
            return makeSyntheticPairType(
                symbols: sema.symbols,
                types: sema.types,
                interner: interner,
                firstType: keyType,
                secondType: valueType
            )
        }

        if let firstArg = classType.args.first {
            return switch firstArg {
            case let .invariant(id), let .out(id), let .in(id): id
            case .star: sema.types.anyType
            }
        }
        return sema.types.anyType
    }


    func collectionArgumentElementType(_ type: TypeID, sema: SemaModule, interner: StringInterner) -> TypeID {
        if let lifted = driver.helpers.iterableSupertypeElementType(for: type, sema: sema, interner: interner) {
            return lifted
        }
        guard case let .classType(classType) = sema.types.kind(of: sema.types.makeNonNullable(type)),
              let firstArg = classType.args.first
        else {
            return sema.types.anyType
        }
        return switch firstArg {
        case let .invariant(element), let .out(element), let .in(element): element
        case .star: sema.types.anyType
        }
    }

    func inferredLambdaReturnType(
        argExpr: ExprID,
        ast: ASTModule,
        sema: SemaModule
    ) -> TypeID {
        if case let .lambdaLiteral(_, bodyExpr, _, _) = ast.arena.expr(argExpr) {
            return sema.bindings.exprType(for: bodyExpr) ?? sema.types.anyType
        } else if case let .functionType(fnType) = sema.types.kind(
            of: sema.bindings.exprType(for: argExpr) ?? sema.types.anyType
        ) {
            return fnType.returnType
        } else {
            return sema.types.anyType
        }
    }

    func extractListElementType(
        _ type: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> TypeID {
        let knownNames = KnownCompilerNames(interner: interner)
        guard let (classType, symbol) = resolveClassTypeSymbol(type, sema: sema),
              knownNames.isConcreteListLikeSymbol(symbol),
              classType.args.count == 1,
              let firstArg = classType.args.first
        else {
            return sema.types.anyType
        }
        return switch firstArg {
        case let .invariant(id), let .out(id), let .in(id): id
        case .star: sema.types.anyType
        }
    }

    func extractIterableOrSequenceElementType(
        _ type: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> TypeID {
        let knownNames = KnownCompilerNames(interner: interner)
        guard let (classType, symbol) = resolveClassTypeSymbol(type, sema: sema),
              classType.args.count == 1,
              let firstArg = classType.args.first
        else {
            return sema.types.anyType
        }
        let symbolName = interner.resolve(symbol.name)
        let isFlattenable = knownNames.isConcreteListLikeSymbol(symbol)
            || knownNames.isSetLikeSymbol(symbol)
            || knownNames.isSequenceSymbol(symbol)
            || symbolName == "Iterable"
            || symbolName == "Collection"
        guard isFlattenable else {
            return sema.types.anyType
        }
        return switch firstArg {
        case let .invariant(id), let .out(id), let .in(id): id
        case .star: sema.types.anyType
        }
    }

    func resolvedComparatorElementType(
        of type: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> TypeID? {
        let comparatorFQName: [InternedString] = [
            interner.intern("kotlin"),
            interner.intern("Comparator"),
        ]
        var visited: Set<SymbolID> = []
        return resolvedComparatorElementType(
            of: type,
            comparatorFQName: comparatorFQName,
            sema: sema,
            visited: &visited
        )
    }

    func resolvedComparatorElementType(
        of type: TypeID,
        comparatorFQName: [InternedString],
        sema: SemaModule,
        visited: inout Set<SymbolID>
    ) -> TypeID? {
        let nonNullType = sema.types.makeNonNullable(type)
        switch sema.types.kind(of: nonNullType) {
        case .classType:
            guard let (classType, symbol) = resolveClassTypeSymbol(nonNullType, sema: sema),
                  symbol.fqName == comparatorFQName,
                  let firstArg = classType.args.first
            else {
                return nil
            }
            return switch firstArg {
            case let .invariant(id), let .out(id), let .in(id): id
            case .star: sema.types.anyType
            }

        case let .intersection(parts):
            for part in parts {
                if let elementType = resolvedComparatorElementType(
                    of: part,
                    comparatorFQName: comparatorFQName,
                    sema: sema,
                    visited: &visited
                ) {
                    return elementType
                }
            }
            return nil

        case let .typeParam(typeParam):
            guard visited.insert(typeParam.symbol).inserted else {
                return nil
            }
            for bound in sema.symbols.typeParameterUpperBounds(for: typeParam.symbol) {
                if let elementType = resolvedComparatorElementType(
                    of: bound,
                    comparatorFQName: comparatorFQName,
                    sema: sema,
                    visited: &visited
                ) {
                    return elementType
                }
            }
            return nil

        default:
            return nil
        }
    }

    func resolvedCollectionElementType(
        receiverID: ExprID,
        receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner,
        ctx: TypeInferenceContext) -> TypeID {
        getCollectionElementType(receiverType, sema: sema, interner: interner)
    }

    /// Retained toCollection calls have one destination value and the
    /// declared MutableCollection<in T> bound. Both recovery entry points
    /// must establish that contract before returning the destination type.
    func retainedToCollectionDestinationType(
        callID: ExprID,
        args: [CallArgument],
        elementType: TypeID,
        expectedType: TypeID?,
        preinferredDestination: TypeID? = nil,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings
    ) -> TypeID? {
        guard args.count == 1, let argument = args.first,
              ctx.ast.arena.expr(argument.expr)?.isLambdaOrCallableRef != true
        else { return nil }
        let sema = ctx.sema
        let interner = ctx.interner
        if argument.label != nil || argument.isSpread {
            guard let callRange = ctx.ast.arena.exprRange(callID),
                  case .success = OverloadResolver.mapArgumentShape(
                      names: [interner.intern("destination")], hasDefaults: [false], isVararg: [false],
                      isCallableParameter: { _ in false },
                      callArgs: [CallArg.source(
                          argument, type: sema.bindings.exprType(for: argument.expr) ?? sema.types.anyType,
                          callRange: callRange, ast: ctx.ast
                      )],
                      isCallableArgument: { _ in false }
                  )
            else { return nil }
        }
        guard let mutableCollection = lookupStdlibSymbol(
            "MutableCollection", symbols: sema.symbols, interner: interner
        ) else { return nil }
        let destinationType = preinferredDestination ?? driver.inferExpr(
            argument.expr, ctx: ctx, locals: &locals,
            expectedType: mutableCollectionDestinationExpectedType(
                argumentExpr: argument.expr, elementType: elementType,
                expectedType: expectedType, sema: sema, interner: interner, ast: ctx.ast
            )
        )
        // An uninhabited element type cannot write a value into any mutable
        // collection. A nullable bottom is still a possible null write.
        let requiredDestination = sema.types.make(.classType(ClassType(
            classSymbol: mutableCollection,
            args: [elementType == sema.types.nothingType ? .star : .in(elementType)],
            nullability: .nonNull
        )))
        let capturedDestination = ctx.resolver.captureProjectedArgumentForContravariantBound(
            destinationType, bound: requiredDestination, typeSystem: sema.types
        )
        guard destinationType == sema.types.errorType
            || sema.types.isSubtype(capturedDestination, requiredDestination)
        else { return nil }
        return destinationType
    }

    func mutableCollectionDestinationExpectedType(
        argumentExpr: ExprID,
        elementType: TypeID,
        expectedType: TypeID?,
        sema: SemaModule,
        interner: StringInterner,
        ast: ASTModule
    ) -> TypeID? {
        guard isInferableNestedCallExpr(argumentExpr, ast: ast),
              let mutableCollection = lookupStdlibSymbol(
                  "MutableCollection",
                  symbols: sema.symbols,
                  interner: interner
              )
        else {
            return nil
        }
        if let expectedType,
           expectedType != sema.types.errorType,
           case let .classType(expectedClassType) = sema.types.kind(
               of: sema.types.makeNonNullable(expectedType)
           ),
           sema.types.isNominalSubtypeSymbol(
               expectedClassType.classSymbol, of: mutableCollection
           ),
           expectedClassType.args.allSatisfy({ argument in
               if case .star = argument { return false }
               return true
           })
        {
            return sema.types.makeNonNullable(expectedType)
        }
        return sema.types.make(.classType(ClassType(
            classSymbol: mutableCollection,
            args: [.in(elementType)],
            nullability: .nonNull
        )))
    }

    func makeSyntheticPairType(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        firstType: TypeID,
        secondType: TypeID
    ) -> TypeID {
        let pairFQName: [InternedString] = [
            interner.intern("kotlin"),
            interner.intern("Pair"),
        ]
        return makeCanonicalPairType(
            symbols: symbols, types: types, pairFQName: pairFQName,
            firstType: firstType, secondType: secondType
        ) ?? types.anyType
    }

    func makeCanonicalPairType(
        symbols: SymbolTable,
        types: TypeSystem,
        pairFQName: [InternedString],
        firstType: TypeID,
        secondType: TypeID
    ) -> TypeID? {
        guard let pair = symbols.lookupNominal(fqName: pairFQName),
              symbols.symbol(pair)?.kind == .class
        else { return nil }
        return types.make(.classType(ClassType(
            classSymbol: pair,
            args: [.invariant(firstType), .invariant(secondType)],
            nullability: .nonNull
        )))
    }

    func extractCValueCStructContentType(
        _ receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> TypeID? {
        guard let classType = resolveClassType(receiverType, sema: sema),
              let cValueSymbol = sema.symbols.lookup(fqName: [
                  interner.intern("kotlinx"),
                  interner.intern("cinterop"),
                  interner.intern("CValue"),
              ]),
              let cStructVarSymbol = sema.symbols.lookup(fqName: [
                  interner.intern("kotlinx"),
                  interner.intern("cinterop"),
                  interner.intern("CStructVar"),
              ]),
              classType.classSymbol == cValueSymbol,
              let firstArg = classType.args.first
        else {
            return nil
        }
        let contentType: TypeID = switch firstArg {
        case let .invariant(type), let .out(type), let .in(type):
            sema.types.makeNonNullable(type)
        case .star:
            sema.types.anyType
        }
        let cStructVarType = sema.types.make(.classType(ClassType(
            classSymbol: cStructVarSymbol,
            args: [],
            nullability: .nonNull
        )))
        guard sema.types.isSubtype(contentType, cStructVarType) else {
            return nil
        }
        return contentType
    }

    func tryBindComparatorMemberFallback(
        _ id: ExprID,
        calleeName: InternedString,
        safeCall: Bool,
        receiverType: TypeID,
        args: [CallArgument],
        ctx: TypeInferenceContext,
        locals: inout LocalBindings
    ) -> TypeID? {
        let sema = ctx.sema
        let interner = ctx.interner

        guard let comparatorElementType = resolvedComparatorElementType(
                  of: receiverType,
                  sema: sema,
                  interner: interner
              )
        else {
            return nil
        }

        let knownNames = KnownCompilerNames(interner: interner)
        // A visible source declaration owns applicability, parameter mapping
        // and type inference for both named and positional composition calls.
        // Keep compatibility when that declaration evidence is absent.
        let isSelectorComposition = calleeName == knownNames.thenBy || calleeName == knownNames.thenByDescending
        let isComparisonComposition = calleeName == knownNames.thenComparator || calleeName == knownNames.thenDescending
        if (isSelectorComposition && (1 ... 2).contains(args.count))
            || (isComparisonComposition && args.count == 1),
           ctx.filterByVisibility(ctx.cachedScopeLookupMergingChain(calleeName)).visible.contains(where: { candidate in
               guard sema.symbols.isSourceBackedSymbol(candidate),
                     !sema.symbols.isSyntheticStubSymbol(candidate),
                     ctx.cachedSymbol(candidate)?.fqName == [
                         interner.intern("kotlin"), interner.intern("comparisons"), calleeName,
                     ],
                     let signature = sema.symbols.functionSignature(for: candidate),
                     signature.hasStableParameterNames,
                     signature.parameterTypes.count == args.count,
                     let receiver = signature.receiverType
               else { return false }
               return resolvedComparatorElementType(of: receiver, sema: sema, interner: interner) != nil
                   && !ctx.isCandidateBlockedByDslMarker(candidate)
                   && !isHiddenByDeprecationOrVersionAnnotation(candidate, symbols: sema.symbols)
           })
        {
            return nil
        }
        func comparisonsExtension(parameterCount: Int) -> SymbolID? {
            let fqName = [
                interner.intern("kotlin"),
                interner.intern("comparisons"),
                calleeName,
            ]
            return sema.symbols.lookupAll(fqName: fqName).first(where: { candidate in
                guard let signature = sema.symbols.functionSignature(for: candidate),
                      signature.parameterTypes.count == parameterCount,
                      let receiver = signature.receiverType,
                      resolvedComparatorElementType(of: receiver, sema: sema, interner: interner) != nil
                else {
                    return false
                }
                return true
            })
        }

        func bindComparatorResult(
            chosen: SymbolID,
            substitutedTypeArguments: [TypeID],
            parameterMapping: [Int: Int]
        ) -> TypeID {
            sema.bindings.bindCall(
                id,
                binding: CallBinding(
                    chosenCallee: chosen,
                    substitutedTypeArguments: substitutedTypeArguments,
                    parameterMapping: parameterMapping
                )
            )
            sema.bindings.bindCallableTarget(id, target: .symbol(chosen))

            let resultType = sema.types.makeNonNullable(receiverType)
            let finalType = safeCall ? sema.types.makeNullable(resultType) : resultType
            sema.bindings.bindExprType(id, type: finalType)
            return finalType
        }

        // Comparator-valued operands and stored function values belong to
        // ordinary overload resolution. Only the established syntactic
        // lambda/callable-reference thenDescending path remains here.
        if args.count == 1,
           calleeName == knownNames.thenDescending,
           let argumentExpr = ctx.ast.arena.expr(args[0].expr),
           !argumentExpr.isLambdaOrCallableRef
        {
            return nil
        }

        if args.count == 2, [knownNames.thenBy, knownNames.thenByDescending].contains(calleeName) {
            let keyComparatorType = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals)
            guard let keyType = resolvedComparatorElementType(
                of: keyComparatorType,
                sema: sema,
                interner: interner
            ) else {
                return nil
            }
            let expectedLambdaType = sema.types.make(.functionType(FunctionType(
                params: [comparatorElementType],
                returnType: keyType,
                isSuspend: false,
                nullability: .nonNull
            )))
            _ = driver.inferExpr(
                args[1].expr,
                ctx: ctx,
                locals: &locals,
                expectedType: expectedLambdaType
            )

            guard let chosen = comparisonsExtension(parameterCount: 2) else {
                return nil
            }

            return bindComparatorResult(
                chosen: chosen, substitutedTypeArguments: [comparatorElementType, keyType],
                parameterMapping: [0: 0, 1: 1]
            )
        }

        guard args.count == 1 else {
            return nil
        }

        let expectedLambdaType: TypeID
        switch calleeName {
        case knownNames.thenBy, knownNames.thenByDescending:
            expectedLambdaType = sema.types.make(.functionType(FunctionType(
                params: [comparatorElementType],
                returnType: sema.types.nullableAnyType,
                isSuspend: false,
                nullability: .nonNull
            )))
        case knownNames.thenComparator, knownNames.thenDescending:
            expectedLambdaType = sema.types.make(.functionType(FunctionType(
                params: [comparatorElementType, comparatorElementType],
                returnType: sema.types.intType,
                isSuspend: false,
                nullability: .nonNull
            )))
        default:
            return nil
        }

        _ = driver.inferExpr(
            args[0].expr,
            ctx: ctx,
            locals: &locals,
            expectedType: expectedLambdaType
        )

        guard let chosen = comparisonsExtension(parameterCount: 1) else {
            return nil
        }

        return bindComparatorResult(
            chosen: chosen, substitutedTypeArguments: [],
            parameterMapping: [0: 0]
        )
    }
}
