
extension CollectionLiteralConstructionLoweringPass {

    func appendRuntimeArrayStorage(
        arguments: [KIRExprID],
        boxPrimitiveElements: Bool,
        arrayType: TypeID? = nil,
        module: KIRModule,
        ctx: KIRContext,
        lookup: CollectionLiteralLookupTables,
        loweredBody: inout KIRLoweringEmitContext
    ) -> (array: KIRExprID, count: KIRExprID) {
        let countExpr = module.arena.appendExpr(.intLiteral(Int64(arguments.count)), type: nil)
        loweredBody.append(.constValue(result: countExpr, value: .intLiteral(Int64(arguments.count))))
        let arrayExpr = module.arena.appendTemporary(type: nil)
        loweredBody.append(.call(callee: lookup.kkArrayNewName, arguments: [countExpr], result: arrayExpr, canThrow: false))

        for (index, argument) in arguments.enumerated() {
            let indexExpr = module.arena.appendExpr(.intLiteral(Int64(index)), type: nil)
            loweredBody.append(.constValue(result: indexExpr, value: .intLiteral(Int64(index))))
            let storedArgument: KIRExprID
            if boxPrimitiveElements,
               let types = ctx.sema?.types,
               let argumentType = module.arena.exprType(argument),
               let boxCallee = primitiveBoxCalleeName(
                   for: argumentType,
                   types: types,
                   symbols: ctx.sema?.symbols,
                   interner: ctx.interner
               )
            {
                let boxedResult = module.arena.appendTemporary(type: types.anyType)
                emitBoxCallWithValueClassTag(
                    boxCallee: boxCallee,
                    value: argument,
                    rawSourceKind: types.kind(of: argumentType),
                    result: boxedResult,
                    resultType: types.anyType,
                    types: types,
                    symbols: ctx.sema?.symbols,
                    interner: ctx.interner,
                    arena: module.arena,
                    sema: ctx.sema,
                    cache: ctx.nominalDispatchCache,
                    into: &loweredBody
                )
                storedArgument = boxedResult
            } else if let sema = ctx.sema {
                storedArgument = UnsignedElementStore.convert(
                    argument, arrayType: arrayType,
                    sema: sema, arena: module.arena, interner: ctx.interner, instructions: &loweredBody
                )
            } else {
                storedArgument = argument
            }

            let setResult = module.arena.appendTemporary(type: nil)
            loweredBody.append(.call(
                callee: lookup.kkArraySetName,
                arguments: [arrayExpr, indexExpr, storedArgument],
                result: setResult,
                canThrow: false
            ))
        }
        return (arrayExpr, countExpr)
    }

    func appendFactoryResultVtableRegistrations(
        result: KIRExprID?,
        module: KIRModule,
        ctx: KIRContext,
        loweredBody: inout KIRLoweringEmitContext
    ) {
        guard let result,
              let sema = ctx.sema,
              let resultType = module.arena.exprType(result),
              let resolved = resolveClassTypeSymbol(resultType, sema: sema),
              resolved.symbol.kind == .class
        else { return }
        appendFactoryObjectVtableMethodRegistrations(
            objectValue: result,
            nominalSymbol: resolved.symbol.id,
            sema: sema,
            cache: ctx.nominalDispatchCache,
            arena: module.arena,
            interner: ctx.interner,
            instructions: &loweredBody
        )
    }

    func rewriteFactoryAndBuilderCall(
        symbol: SymbolID?,
        callee: InternedString,
        arguments: [KIRExprID],
        result: KIRExprID?,
        thrownResult: KIRExprID?,
        module: KIRModule,
        ctx: KIRContext,
        lookup: CollectionLiteralLookupTables,
        state: inout CollectionRewriteState,
        loweredBody: inout KIRLoweringEmitContext
    ) -> Bool {
        if rewriteSequenceBuilderCall(
            symbol: symbol,
            callee: callee,
            arguments: arguments,
            result: result,
            thrownResult: thrownResult,
            module: module,
            ctx: ctx,
            lookup: lookup,
            state: &state,
            loweredBody: &loweredBody
        ) {
            return true
        }

        if lookup.listFactoryNames.contains(callee),
           isStdlibCollectionFactory(symbol: symbol, lookup: lookup, ctx: ctx) {
            let count = arguments.count
            let runtimeCallee = callee == lookup.arrayListOfName
                || callee == lookup.mutableListOfName
                ? lookup.kkArrayListOfName
                : lookup.kkListOfName
            if count == 0 && callee != lookup.mutableListOfName && callee != lookup.arrayListOfName {
                // emptyArray is not a member of listFactoryNames; typed array
                // construction belongs to CallLowerer, not this List fallback.
                loweredBody.append(.call(callee: lookup.kkEmptyListName, arguments: [], result: result, canThrow: false))
            } else if count == 0 {
                let zeroExpr = module.arena.appendExpr(.intLiteral(0), type: nil)
                loweredBody.append(.constValue(result: zeroExpr, value: .intLiteral(0)))
                let nullExpr = module.arena.appendExpr(.intLiteral(0), type: nil)
                loweredBody.append(.constValue(result: nullExpr, value: .intLiteral(0)))
                loweredBody.append(.call(callee: runtimeCallee, arguments: [nullExpr, zeroExpr], result: result, canThrow: false))
            } else {
                let (arrayExpr, countExpr) = appendRuntimeArrayStorage(
                    arguments: arguments,
                    boxPrimitiveElements: true,
                    module: module,
                    ctx: ctx,
                    lookup: lookup,
                    loweredBody: &loweredBody
                )
                loweredBody.append(.call(callee: runtimeCallee, arguments: [arrayExpr, countExpr], result: result, canThrow: false))
            }
            return true
        }

        if isStdlibArrayListConstructor(symbol: symbol, callee: callee, lookup: lookup, ctx: ctx) {
            let constructorSignature: FunctionSignature?
            if let symbol, let sema = ctx.sema,
               sema.symbols.symbol(symbol)?.kind == .constructor {
                constructorSignature = sema.symbols.functionSignature(for: symbol)
            } else {
                constructorSignature = nil
            }
            let collectionFQName = [
                lookup.kotlinName, ctx.interner.intern("collections"), ctx.interner.intern("Collection"),
            ]
            let signatureParameterIsCollection: Bool
            if let constructorSignature, let sema = ctx.sema,
               let parameterType = constructorSignature.parameterTypes.first {
                signatureParameterIsCollection = resolveClassTypeSymbol(parameterType, sema: sema)?.symbol.fqName == collectionFQName
            } else {
                signatureParameterIsCollection = false
            }
            let firstArgumentIsCollection = arguments.first.map {
                isCollectionCopyConstructorArgument($0, module: module, ctx: ctx)
            } ?? false
            let secondArgumentIsCollection = arguments.dropFirst().first.map {
                isCollectionCopyConstructorArgument($0, module: module, ctx: ctx)
            } ?? false
            let decision = LeanArrayListConstructorPlanner.authoritativeDecision(
                argumentCount: arguments.count,
                signatureParameterCount: constructorSignature?.parameterTypes.count ?? 0,
                hasResolvedConstructor: constructorSignature != nil,
                signatureParameterIsCollection: signatureParameterIsCollection,
                firstArgumentIsCollection: firstArgumentIsCollection,
                secondArgumentIsCollection: secondArgumentIsCollection
            )
            let constructorArguments = Array(arguments.dropFirst(decision.dropSyntheticReceiver ? 1 : 0))
            if decision.action == .collectionCopy {
                loweredBody.append(.call(
                    callee: lookup.kkCollectionToArrayListName,
                    arguments: [constructorArguments[0]],
                    result: result,
                    canThrow: true,
                    thrownResult: thrownResult
                ))
                if let result { state.listExprIDs.insert(result.rawValue) }
                return true
            }

            if decision.action == .initialCapacity {
                loweredBody.append(.call(
                    callee: ctx.interner.intern("__kk_array_list_new_checked"),
                    arguments: constructorArguments,
                    result: result,
                    canThrow: true,
                    thrownResult: thrownResult
                ))
                return true
            }

            let zeroExpr = module.arena.appendExpr(.intLiteral(0), type: nil)
            loweredBody.append(.constValue(result: zeroExpr, value: .intLiteral(0)))
            let nullExpr = module.arena.appendExpr(.intLiteral(0), type: nil)
            loweredBody.append(.constValue(result: nullExpr, value: .intLiteral(0)))
            loweredBody.append(.call(callee: lookup.kkArrayListOfName, arguments: [nullExpr, zeroExpr], result: result, canThrow: false))
            return true
        }

        let isHashSetConstructor = isHashSetConstructor(
            callee: callee,
            symbol: symbol,
            arguments: arguments,
            result: result,
            module: module,
            lookup: lookup,
            ctx: ctx
        )
        if (lookup.mutableSetConstructorNames.contains(callee)
            && isStdlibCollectionConstructor(symbol: symbol, className: callee, result: result, module: module, ctx: ctx))
            || isHashSetConstructor {
            if arguments.count == 1,
               isCollectionCopyConstructorArgument(arguments[0], module: module, ctx: ctx) {
                let copiedList = module.arena.appendExpr(.temporary(Int32(module.arena.expressions.count)), type: nil)
                loweredBody.append(.call(
                    callee: lookup.kkCollectionToArrayListName,
                    arguments: [arguments[0]],
                    result: copiedList,
                    canThrow: true,
                    thrownResult: thrownResult
                ))
                loweredBody.append(.call(
                    callee: isHashSetConstructor
                        ? lookup.kkIterableToHashSetName
                        : lookup.kkIterableToMutableSetName,
                    arguments: [copiedList],
                    result: result,
                    canThrow: false
                ))
                if let result { state.setExprIDs.insert(result.rawValue) }
                return true
            }

            if isHashSetConstructor, (arguments.count == 1 || arguments.count == 2) {
                let loadFactor: KIRExprID
                if arguments.count == 2 {
                    loadFactor = arguments[1]
                } else {
                    let floatType = ctx.sema?.types.floatType
                    loadFactor = module.arena.appendExpr(.floatLiteral(0.75), type: floatType)
                    loweredBody.append(.constValue(result: loadFactor, value: .floatLiteral(0.75)))
                }
                loweredBody.append(.call(
                    callee: ctx.interner.intern("__kk_hash_set_new_checked"),
                    arguments: [arguments[0], loadFactor],
                    result: result,
                    canThrow: true,
                    thrownResult: thrownResult
                ))
                if let result { state.setExprIDs.insert(result.rawValue) }
                return true
            }

            let zeroExpr = module.arena.appendExpr(.intLiteral(0), type: nil)
            loweredBody.append(.constValue(result: zeroExpr, value: .intLiteral(0)))
            let nullExpr = module.arena.appendExpr(.intLiteral(0), type: nil)
            loweredBody.append(.constValue(result: nullExpr, value: .intLiteral(0)))
            loweredBody.append(.call(
                callee: isHashSetConstructor
                    ? lookup.kkHashSetOfName
                    : lookup.kkLinkedHashSetOfName,
                arguments: [nullExpr, zeroExpr],
                result: result,
                canThrow: false
            ))
            return true
        }

        if let mapConstructorName = stdlibMutableMapConstructorName(
            symbol: symbol,
            callee: callee,
            result: result,
            lookup: lookup,
            arena: module.arena,
            sema: ctx.sema,
            interner: ctx.interner
        ) {
            let constructorCallee = mapConstructorName == lookup.hashMapName
                ? lookup.kkHashMapOfName
                : lookup.kkLinkedHashMapOfName
            let zeroExpr = module.arena.appendExpr(.intLiteral(0), type: nil)
            loweredBody.append(.constValue(result: zeroExpr, value: .intLiteral(0)))
            let nullExpr = module.arena.appendExpr(.intLiteral(0), type: nil)
            loweredBody.append(.constValue(result: nullExpr, value: .intLiteral(0)))
            let nullExpr2 = module.arena.appendExpr(.intLiteral(0), type: nil)
            loweredBody.append(.constValue(result: nullExpr2, value: .intLiteral(0)))

            let mapFQName = ["kotlin", "collections", "Map"].map(ctx.interner.intern)
            let candidate: KIRExprID?
            var parameterIsMap = false
            if let symbol,
               ctx.sema?.symbols.symbol(symbol)?.kind == .constructor,
               let signature = ctx.sema?.symbols.functionSignature(for: symbol) {
                candidate = signature.parameterTypes.count == 1 ? arguments.last : nil
                if candidate != nil, let sema = ctx.sema {
                    parameterIsMap = resolveClassTypeSymbol(
                        signature.parameterTypes[0], sema: sema
                    )?.symbol.fqName == mapFQName
                }
            } else {
                candidate = arguments.count == 1 ? arguments[0] : nil
            }
            let copyArgument = candidate.flatMap { argument -> KIRExprID? in
                if parameterIsMap || state.mapExprIDs.contains(argument.rawValue) {
                    return argument
                }
                guard let sema = ctx.sema,
                      let type = module.arena.exprType(argument),
                      let map = sema.symbols.lookup(fqName: mapFQName)
                else { return nil }
                if let source = resolveClassType(type, sema: sema) {
                    return sema.types.isNominalSubtypeSymbol(source.classSymbol, of: map) ? argument : nil
                }
                guard case .typeParam = sema.types.kind(of: type) else { return nil }
                let anyMap = sema.types.make(.classType(ClassType(
                    classSymbol: map, args: [.star, .star], nullability: .nonNull
                )))
                return sema.types.isSubtype(type, anyMap) ? argument : nil
            }
            loweredBody.append(.call(callee: constructorCallee, arguments: [nullExpr, nullExpr2, zeroExpr], result: result, canThrow: false))
            if let copyArgument {
                let putAllResult = module.arena.appendTemporary(type: nil
                )
                loweredBody.append(.call(
                    callee: lookup.kkMutableMapPutAllName,
                    arguments: result.map { [$0, copyArgument] } ?? [copyArgument],
                    result: putAllResult,
                    canThrow: true,
                    thrownResult: thrownResult
                ))
            } else {
                // KUU-4500: `LinkedHashMap(capacity, loadFactor, accessOrder)`
                // is java.util.LinkedHashMap's LRU-order constructor. The box
                // starts insertion-ordered; a separate setter flips it to
                // access-order so `__kk_map_get` / existing-key `put` reorder.
                if mapConstructorName == lookup.linkedHashMapName,
                   let accessOrderArgument = linkedHashMapAccessOrderArgument(
                       symbol: symbol, arguments: arguments, module: module, ctx: ctx
                   ),
                   let result
                {
                    let flagResult = module.arena.appendTemporary(type: nil)
                    loweredBody.append(.call(
                        callee: ctx.interner.intern("__kk_map_set_access_order"),
                        arguments: [result, accessOrderArgument],
                        result: flagResult,
                        canThrow: false
                    ))
                }
            }
            return true
        }

        func emitSortedConstructorCall(
            _ callee: InternedString, copying: Bool, into body: inout KIRLoweringEmitContext
        ) {
            let callArguments: [KIRExprID]
            if copying {
                callArguments = Array(arguments.suffix(1))
            } else if let argument = arguments.last, arguments.count >= 2 {
                callArguments = [argument]
            } else {
                let zeroExpr = module.arena.appendExpr(.intLiteral(0), type: nil)
                body.append(.constValue(result: zeroExpr, value: .intLiteral(0)))
                callArguments = [zeroExpr]
            }
            body.append(.call(
                callee: callee, arguments: callArguments, result: result,
                canThrow: copying, thrownResult: copying ? thrownResult : nil
            ))
        }

        if isTreeSetConstructor(
            callee: callee, symbol: symbol, arguments: arguments, result: result,
            module: module, lookup: lookup, ctx: ctx
        ) {
            switch treeSetConstructorKind(
                symbol: symbol, arguments: arguments, module: module,
                state: state, ctx: ctx
            ) {
            case .emptyOrComparator:
                emitSortedConstructorCall(lookup.kkTreeSetNewName, copying: false, into: &loweredBody)
            case .collection:
                emitSortedConstructorCall(lookup.kkTreeSetNewCollectionName, copying: true, into: &loweredBody)
            case .sortedSet:
                emitSortedConstructorCall(lookup.kkTreeSetNewSortedSetName, copying: true, into: &loweredBody)
            }
            if let result {
                state.setExprIDs.insert(result.rawValue)
            }
            return true
        }

        if isTreeMapConstructor(
            callee: callee, symbol: symbol, arguments: arguments, result: result,
            module: module, lookup: lookup, ctx: ctx
        ) {
            switch treeMapConstructorKind(
                symbol: symbol, arguments: arguments, module: module,
                state: state, ctx: ctx
            ) {
            case .emptyOrComparator:
                emitSortedConstructorCall(lookup.kkTreeMapNewName, copying: false, into: &loweredBody)
            case .map:
                emitSortedConstructorCall(lookup.kkTreeMapNewMapName, copying: true, into: &loweredBody)
            case .sortedMap:
                emitSortedConstructorCall(lookup.kkTreeMapNewSortedMapName, copying: true, into: &loweredBody)
            }
            if let result {
                state.mapExprIDs.insert(result.rawValue)
            }
            return true
        }

        if lookup.setFactoryNames.contains(callee),
           isStdlibCollectionFactory(symbol: symbol, lookup: lookup, ctx: ctx) {
            let count = arguments.count
            if count == 0
                && callee != lookup.mutableSetOfName
                && callee != lookup.hashSetOfName
                && callee != lookup.linkedSetOfName {
                loweredBody.append(.call(callee: lookup.kkEmptySetName, arguments: [], result: result, canThrow: false))
            } else {
                let storage: (array: KIRExprID, count: KIRExprID)
                if count == 0 {
                    // Mutable/hash/linked set factories produce a fresh instance via
                    // the shared set storage, each keeping its own nominal tag:
                    // hashSetOf is a HashSet, mutableSetOf/linkedSetOf a LinkedHashSet
                    // (BUG-254 -- `__kk_set_of` is shared with the read-only `setOf`,
                    // so it must stay on the `Set` identity).
                    let zeroExpr = module.arena.appendExpr(.intLiteral(0), type: nil)
                    loweredBody.append(.constValue(result: zeroExpr, value: .intLiteral(0)))
                    let nullExpr = module.arena.appendExpr(.intLiteral(0), type: nil)
                    loweredBody.append(.constValue(result: nullExpr, value: .intLiteral(0)))
                    storage = (nullExpr, zeroExpr)
                } else {
                    storage = appendRuntimeArrayStorage(
                        arguments: arguments,
                        boxPrimitiveElements: true,
                        module: module,
                        ctx: ctx,
                        lookup: lookup,
                        loweredBody: &loweredBody
                    )
                }
                // KUU-4144: `setOfNotNull(element)` resolves to the
                // single-element overload — `Collections.singleton` for a
                // non-null element, the shared `EmptySet` for null — so it
                // lowers to `__kk_set_of_not_null_single` (which freezes
                // internally). The vararg overload keeps `__kk_set_of_not_null`,
                // a mutable `LinkedHashSet` for any count on the JVM. `setOf`
                // freezes inside `__kk_set_of` by supplied element count.
                let singletonElementOverload = callee == lookup.setOfNotNullName
                    && count == 1
                    && symbol.flatMap {
                        ctx.sema?.symbols.functionSignature(for: $0)
                    }?.valueParameterIsVararg != [true]
                let runtimeCallee = callee == lookup.hashSetOfName
                    ? lookup.kkHashSetOfName
                    : callee == lookup.setOfNotNullName
                    ? (singletonElementOverload ? lookup.kkSetOfNotNullSingleName : lookup.kkSetOfNotNullName)
                    : callee == lookup.mutableSetOfName || callee == lookup.linkedSetOfName
                    ? lookup.kkLinkedHashSetOfName
                    : lookup.kkSetOfName
                loweredBody.append(.call(callee: runtimeCallee, arguments: [storage.array, storage.count], result: result, canThrow: false))
            }
            if let result { state.setExprIDs.insert(result.rawValue) }
            return true
        }

        if lookup.mapFactoryNames.contains(callee),
           isStdlibCollectionFactory(symbol: symbol, lookup: lookup, ctx: ctx) {
            let count = arguments.count
            let runtimeCallee = if callee == lookup.hashMapOfName {
                lookup.kkHashMapOfName
            } else if callee == lookup.mutableMapOfName || callee == lookup.linkedMapOfName {
                lookup.kkLinkedHashMapOfName
            } else {
                lookup.kkMapOfName
            }
            if count == 0
                && callee != lookup.mutableMapOfName
                && callee != lookup.hashMapOfName
                && callee != lookup.linkedMapOfName {
                loweredBody.append(.call(callee: lookup.kkEmptyMapName, arguments: [], result: result, canThrow: false))
            } else if count == 0 {
                let zeroExpr = module.arena.appendExpr(.intLiteral(0), type: nil)
                loweredBody.append(.constValue(result: zeroExpr, value: .intLiteral(0)))
                let nullKeysExpr = module.arena.appendExpr(.intLiteral(0), type: nil)
                loweredBody.append(.constValue(result: nullKeysExpr, value: .intLiteral(0)))
                let nullValsExpr = module.arena.appendExpr(.intLiteral(0), type: nil)
                loweredBody.append(.constValue(result: nullValsExpr, value: .intLiteral(0)))
                loweredBody.append(.call(callee: runtimeCallee, arguments: [nullKeysExpr, nullValsExpr, zeroExpr], result: result, canThrow: false))
            } else {
                let countExpr = module.arena.appendExpr(.intLiteral(Int64(count)), type: nil)
                loweredBody.append(.constValue(result: countExpr, value: .intLiteral(Int64(count))))
                let keysArrayExpr = module.arena.appendTemporary(type: nil
                )
                loweredBody.append(.call(callee: lookup.kkArrayNewName, arguments: [countExpr], result: keysArrayExpr, canThrow: false))
                let valuesArrayExpr = module.arena.appendTemporary(type: nil
                )
                loweredBody.append(.call(callee: lookup.kkArrayNewName, arguments: [countExpr], result: valuesArrayExpr, canThrow: false))
                for (i, arg) in arguments.enumerated() {
                    let idxExpr = module.arena.appendExpr(.intLiteral(Int64(i)), type: nil)
                    loweredBody.append(.constValue(result: idxExpr, value: .intLiteral(Int64(i))))
                    let keyExpr = module.arena.appendTemporary(type: nil
                    )
                    loweredBody.append(.call(callee: lookup.kkPairFirstName, arguments: [arg], result: keyExpr, canThrow: false))
                    let valueExpr = module.arena.appendTemporary(type: nil
                    )
                    loweredBody.append(.call(callee: lookup.kkPairSecondName, arguments: [arg], result: valueExpr, canThrow: false))
                    let setResult = module.arena.appendTemporary(type: nil
                    )
                    loweredBody.append(.call(
                        callee: lookup.kkArraySetName,
                        arguments: [keysArrayExpr, idxExpr, keyExpr],
                        result: setResult,
                        canThrow: false
                    ))
                    let setResult2 = module.arena.appendTemporary(type: nil
                    )
                    loweredBody.append(.call(
                        callee: lookup.kkArraySetName,
                        arguments: [valuesArrayExpr, idxExpr, valueExpr],
                        result: setResult2,
                        canThrow: false
                    ))
                }
                loweredBody.append(.call(
                    callee: runtimeCallee,
                    arguments: [keysArrayExpr, valuesArrayExpr, countExpr],
                    result: result,
                    canThrow: false
                ))
            }
            return true
        }

        return false
    }
}
