
extension CollectionLiteralLoweringSupport {
    func collectInitialCollectionExprIDs(
        function: KIRFunction,
        lookup: CollectionLiteralLookupTables,
        arena: KIRArena,
        sema: SemaModule?,
        interner: StringInterner,
        state: inout CollectionRewriteState
    ) {
        var charValuedExprIDs: Set<Int32> = []
        var ulongValuedExprIDs: Set<Int32> = []
        for instruction in function.body {
            switch instruction {
            case let .call(_, callee, _, result, _, _, _, _):
                if callee == lookup.kkBoxCharName, let result {
                    charValuedExprIDs.insert(result.rawValue)
                }
            case let .constValue(result, .charLiteral):
                charValuedExprIDs.insert(result.rawValue)
            case let .constValue(result, .ulongLiteral):
                ulongValuedExprIDs.insert(result.rawValue)
            case let .copy(from, to):
                if charValuedExprIDs.contains(from.rawValue) {
                    charValuedExprIDs.insert(to.rawValue)
                }
                if ulongValuedExprIDs.contains(from.rawValue) {
                    ulongValuedExprIDs.insert(to.rawValue)
                }
            default:
                break
            }
        }

        if let sema {
            // Keep literal/copy propagation before adding static ULong facts.
            // The intervening scan only touches local scalar sets, not collection
            // state; seed both kinds now from one immutable type lookup per ID.
            seedStaticCollectionAndULongFacts(
                referencedExprIDs: collectReferencedExprIDs(function: function),
                lookup: lookup,
                arena: arena,
                sema: sema,
                state: &state,
                ulongValuedExprIDs: &ulongValuedExprIDs
            )
        }

        for instruction in function.body {
            switch instruction {
            case let .call(symbol, callee, arguments, result, _, _, _, _):
                handleCallInstruction(
                    symbol: symbol, callee: callee, arguments: arguments, result: result,
                    arena: arena, sema: sema, interner: interner,
                    lookup: lookup, charValuedExprIDs: charValuedExprIDs,
                    ulongValuedExprIDs: ulongValuedExprIDs,
                    state: &state
                )
            case let .virtualCall(symbol, callee, receiver, _, result, _, _, _):
                handleVirtualCallInstruction(
                    symbol: symbol, callee: callee, receiver: receiver, result: result,
                    lookup: lookup, sema: sema,
                    state: &state
                )
            case let .copy(from, to):
                state.seedCopy(from: from, to: to)
                // Branches of an `if`/`when` that reuse the same expression
                // slot can each seed a different, mutually exclusive
                // Sequence provenance; the union above cannot tell that
                // apart from agreeing evidence (RF-LOWER-STATE-009).
                state.resolveSequenceProvenanceConflicts(at: to)
            case let .constValue(result, .stringLiteral):
                state.stringExprIDs.insert(result.rawValue)
            default:
                break
            }
        }
    }

    private func handleCallInstruction(
        symbol: SymbolID?,
        callee: InternedString,
        arguments: [KIRExprID],
        result: KIRExprID?,
        arena: KIRArena,
        sema: SemaModule?,
        interner: StringInterner,
        lookup: CollectionLiteralLookupTables,
        charValuedExprIDs: Set<Int32>,
        ulongValuedExprIDs: Set<Int32>,
        state: inout CollectionRewriteState
    ) {
        classifyFactoryCall(
            symbol: symbol, callee: callee, result: result, lookup: lookup,
            arena: arena, sema: sema, interner: interner,
            state: &state
        )
        if let result,
           callee == lookup.kkOpRangeToName || callee == lookup.kkOpRangeUntilName
           || callee == lookup.kkOpULongRangeUntilName
           || callee == lookup.kkOpDownToName || callee == lookup.kkOpStepName
        {
            state.rangeExprIDs.insert(result.rawValue)
            if arguments.contains(where: { charValuedExprIDs.contains($0.rawValue) }) {
                state.charRangeExprIDs.insert(result.rawValue)
            }
            if arguments.contains(where: { ulongValuedExprIDs.contains($0.rawValue) }) {
                state.ulongRangeExprIDs.insert(result.rawValue)
            }
            if callee == lookup.kkOpStepName, let source = arguments.first {
                if state.charRangeExprIDs.contains(source.rawValue) {
                    state.charRangeExprIDs.insert(result.rawValue)
                }
                if state.ulongRangeExprIDs.contains(source.rawValue) {
                    state.ulongRangeExprIDs.insert(result.rawValue)
                }
            }
        }
        if let result, lookup.stringProducingCallees.contains(callee) {
            state.stringExprIDs.insert(result.rawValue)
        }
        if let result,
           lookup.sequenceRuntimeBridgeReturningNames.contains(callee)
               || (lookup.sequenceTextProducerNames.contains(callee)
                   && !selectedCallReturnsUntrackedNominal(symbol: symbol, sema: sema, lookup: lookup))
        {
            state.sequenceExprIDs.insert(result.rawValue)
        }
        // KUU-3850: The public `kotlin.sequences` factories cannot join the
        // name set above because `generateSequence` is overload-sensitive —
        // its `(seedFunction, nextFunction)` overload constructs a source
        // `object : Sequence` while every other overload returns the
        // RuntimeSequenceBox produced by private `__kk_sequence_*` bridges.
        // Classify them from the resolved declaration instead.
        if let result, let sema, let symbol,
           let decl = sema.symbols.symbol(symbol),
           let classification = classifySequenceFactoryDecl(
               decl,
               symbol: symbol,
               sema: sema,
               interner: interner
           )
        {
            switch classification {
            case .sequence:
                state.sequenceExprIDs.insert(result.rawValue)
            case .sequenceSourceObject:
                state.sequenceSourceObjectExprIDs.insert(result.rawValue)
            default:
                break
            }
        }
        propagateCollectionOperation(
            symbol: symbol, callee: callee, arguments: arguments, result: result,
            lookup: lookup, sema: sema, state: &state
        )
    }

    private func classifyFactoryCall(
        symbol: SymbolID?,
        callee: InternedString,
        result: KIRExprID?,
        lookup: CollectionLiteralLookupTables,
        arena: KIRArena,
        sema: SemaModule?,
        interner: StringInterner,
        state: inout CollectionRewriteState
    ) {
        guard let result else { return }
        // Sorted-set construction must not tag ordinary user objects just
        // because their selected factory or constructor uses a familiar name.
        // Unbound compatibility calls retain the existing classification.
        // For all other callee names, the copied record cannot affect this
        // check. Retain reads if a caller is explicitly recording resolver dependencies.
        if let symbol, let sema,
           callee == lookup.sortedSetOfName || callee == lookup.treeSetName
               || sema.symbols.isRecordingOverloadReads,
           let declaration = sema.symbols.symbol(symbol)
        {
            if callee == lookup.sortedSetOfName,
               declaration.kind != .function
                   || declaration.fqName != [lookup.kotlinName, interner.intern("collections"), callee]
            {
                return
            }
            if callee == lookup.treeSetName {
                let owner = [interner.intern("java"), interner.intern("util"), callee]
                switch declaration.kind {
                case .constructor:
                    guard declaration.fqName == owner + [lookup.initName] else { return }
                case .class, .typeAlias:
                    guard declaration.fqName == owner else { return }
                default:
                    return
                }
            }
        }
        let mutableMapConstructorName = stdlibMutableMapConstructorName(
            symbol: symbol,
            callee: callee,
            result: result,
            lookup: lookup,
            arena: arena,
            sema: sema,
            interner: interner
        )
        // The constructor rewrite already distinguishes the stdlib
        // ArrayList from a user function/class with the same short name.
        if lookup.mutableListConstructorNames.contains(callee),
           !isStdlibArrayListConstructor(
               symbol: symbol, callee: callee, lookup: lookup, sema: sema, interner: interner
           )
        {
            return
        }
        if lookup.mutableSetConstructorNames.contains(callee),
           !isStdlibCollectionConstructor(
               symbol: symbol, className: callee, result: result,
               arena: arena, sema: sema, interner: interner
           ) {
            return
        }
        if lookup.mutableMapConstructorNames.contains(callee), mutableMapConstructorName == nil {
            return
        }
        // Only the same canonical factory declarations accepted by the
        // construction rewrite can seed runtime collection provenance.
        if (lookup.listFactoryNames.contains(callee)
            && isStdlibCollectionFactory(symbol: symbol, lookup: lookup, sema: sema))
            || lookup.mutableListConstructorNames.contains(callee)
            || callee == lookup.kkListOfName
            || callee == lookup.kkArrayListOfName
            || callee == lookup.kkStringSplitName
            || callee == lookup.kkArrayToListName
        {
            state.listExprIDs.insert(result.rawValue)
        } else if (lookup.setFactoryNames.contains(callee)
                    && isStdlibCollectionFactory(symbol: symbol, lookup: lookup, sema: sema))
                    || lookup.mutableSetConstructorNames.contains(callee)
                    || callee == lookup.kkSetOfName
                    || callee == lookup.kkLinkedHashSetOfName
                    || callee == lookup.kkSetOfNotNullName
                    || callee == lookup.treeSetName
                    || callee == lookup.sortedSetOfName
                    || callee == lookup.kkTreeSetNewName
                    || callee == lookup.kkTreeSetNewCollectionName
                    || callee == lookup.kkTreeSetNewSortedSetName {
            state.setExprIDs.insert(result.rawValue)
        } else if (lookup.mapFactoryNames.contains(callee)
                    && isStdlibCollectionFactory(symbol: symbol, lookup: lookup, sema: sema))
                    || mutableMapConstructorName != nil
                    || callee == lookup.kkMapOfName
                    || callee == lookup.treeMapName
                    || callee == lookup.sortedMapOfName
                    || callee == lookup.kkTreeMapNewName
                    || callee == lookup.kkTreeMapNewMapName
                    || callee == lookup.kkTreeMapNewSortedMapName {
            // Only canonical selected sorted-map declarations establish
            // map provenance. Keep unknown symbols and ABI calls unchanged.
            if let symbol, let sema,
               callee == lookup.sortedMapOfName || callee == lookup.treeMapName
                   || sema.symbols.isRecordingOverloadReads,
               let declaration = sema.symbols.symbol(symbol)
            {
                if callee == lookup.sortedMapOfName,
                   declaration.kind != .function
                       || declaration.fqName != [lookup.kotlinName, interner.intern("collections"), callee]
                {
                    return
                }
                if callee == lookup.treeMapName {
                    let owner = [interner.intern("java"), interner.intern("util"), callee]
                    switch declaration.kind {
                    case .constructor:
                        guard declaration.fqName == owner + [lookup.initName] else { return }
                    case .class, .typeAlias:
                        guard declaration.fqName == owner else { return }
                    default:
                        return
                    }
                }
            }
            state.mapExprIDs.insert(result.rawValue)
        } else if lookup.arrayOfFactoryNames.contains(callee)
            || callee == lookup.kkArrayNewName
            || callee == lookup.kkArrayOfName
        {
            state.arrayExprIDs.insert(result.rawValue)
        }
    }

    private func classifySequenceFactoryDecl(
        _ decl: SemanticSymbol,
        symbol: SymbolID,
        sema: SemaModule,
        interner: StringInterner
    ) -> CollectionLiteralLoweringSupport.Classification? {
        guard decl.kind == .function,
              decl.fqName.count == 3,
              decl.fqName[0] == interner.intern("kotlin"),
              decl.fqName[1] == interner.intern("sequences")
        else {
            return nil
        }
        let simpleName = decl.fqName[2]
        if simpleName == interner.intern("generateSequence") {
            if let signature = sema.symbols.functionSignature(for: symbol),
               signature.parameterTypes.count == 2,
               let firstParameter = signature.parameterTypes.first,
               case .functionType = sema.types.kind(of: firstParameter)
            {
                return .sequenceSourceObject
            }
            return .sequence
        }
        if simpleName == interner.intern("sequenceOf")
            || simpleName == interner.intern("emptySequence")
        {
            return .sequence
        }
        if simpleName == interner.intern("Sequence") {
            return .sequenceSourceObject
        }
        return nil
    }

    private func propagateCollectionOperation(
        symbol: SymbolID?,
        callee: InternedString,
        arguments: [KIRExprID],
        result: KIRExprID?,
        lookup: CollectionLiteralLookupTables,
        sema: SemaModule?,
        state: inout CollectionRewriteState
    ) {
        guard let result, let source = arguments.first,
              let operation = lookup.directCallOperations[callee]
        else {
            return
        }

        let input = CollectionCallPropagationInput(
            operation: operation,
            listReceiver: state.listExprIDs.contains(source.rawValue),
            mapReceiver: state.mapExprIDs.contains(source.rawValue),
            rangeReceiver: state.rangeExprIDs.contains(source.rawValue)
        )
        let propagation = LeanParser.bindings?.scalars.collectionCallPropagation
        // The Lean noReceiverFacts theorem proves that every operation is a
        // no-op without tracked receiver facts. Keep the missing-binding error.
        if propagation != nil, !input.listReceiver, !input.mapReceiver, !input.rangeReceiver {
            return
        }
        let facts = requireLeanResult(propagation?.call(input))
        if facts.addList,
           !selectedCallReturnsUntrackedNominal(symbol: symbol, sema: sema, lookup: lookup)
        {
            state.listExprIDs.insert(result.rawValue)
        }
        if facts.addMap,
           !selectedCallReturnsUntrackedNominal(symbol: symbol, sema: sema, lookup: lookup)
        {
            state.mapExprIDs.insert(result.rawValue)
        }
    }

    /// Name-based propagation cannot turn a selected source declaration
    /// returning an ordinary nominal object into a runtime collection.
    /// Unknown, generic and synthetic compatibility results are unchanged.
    private func selectedCallReturnsUntrackedNominal(
        symbol: SymbolID?,
        sema: SemaModule?,
        lookup: CollectionLiteralLookupTables
    ) -> Bool {
        guard let symbol, let sema,
              sema.symbols.isSourceBackedSymbol(symbol),
              !sema.symbols.isSyntheticStubSymbol(symbol),
              let signature = sema.symbols.functionSignature(for: symbol),
              case .classType = sema.types.kind(of: signature.returnType),
              let (_, returnClass) = resolveClassTypeSymbol(signature.returnType, sema: sema)
        else {
            return false
        }
        return trackedStaticTypeKind(of: returnClass, lookup: lookup) == nil
    }

    private func handleVirtualCallInstruction(
        symbol: SymbolID?,
        callee: InternedString,
        receiver: KIRExprID,
        result: KIRExprID?,
        lookup: CollectionLiteralLookupTables,
        sema: SemaModule?,
        state: inout CollectionRewriteState
    ) {
        guard let result else { return }
        if callee == lookup.asSequenceName
        {
            let isSourceBacked = {
                guard let sema, let symbol, sema.symbols.symbol(symbol) != nil else { return false }
                return sema.symbols.isSourceBackedSymbol(symbol)
            }()
            if !isSourceBacked {
                state.sequenceExprIDs.insert(result.rawValue)
            } else if let sema, let symbol,
                      isKnownSourceObjectConstructingAsSequenceReceiver(
                          symbol: symbol, sema: sema, lookup: lookup
                      )
            {
                state.sequenceSourceObjectExprIDs.insert(result.rawValue)
            }
            return
        }
        if callee == lookup.kkStringSplitName
        {
            state.listExprIDs.insert(result.rawValue)
            return
        }

        let receiverRaw = receiver.rawValue
        if state.sequenceExprIDs.contains(receiverRaw) {
            if callee == lookup.toListName {
                state.listExprIDs.insert(result.rawValue)
            } else if callee == lookup.mapName || callee == lookup.filterName || callee == lookup.takeName
                || callee == lookup.flatMapName || callee == lookup.flatMapIndexedName || callee == lookup.dropName
                || callee == lookup.distinctName || callee == lookup.zipName
                || callee == lookup.shuffledName
            {
                state.sequenceExprIDs.insert(result.rawValue)
            }
            return
        }

        if state.mapExprIDs.contains(receiverRaw) {
            if callee == lookup.mapName || callee == lookup.toListName {
                state.listExprIDs.insert(result.rawValue)
            } else if callee == lookup.filterName || callee == lookup.mapValuesName || callee == lookup.mapKeysName
                        || callee == lookup.filterKeysName || callee == lookup.filterValuesName {
                state.mapExprIDs.insert(result.rawValue)
            }
            return
        }

        if state.listExprIDs.contains(receiverRaw) {
            if callee == lookup.groupByName || callee == lookup.associateByName
                || callee == lookup.associateWithName || callee == lookup.associateName
                || callee == lookup.associateByToName || callee == lookup.associateWithToName
                || callee == lookup.groupByToName
            {
                state.mapExprIDs.insert(result.rawValue)
            } else if callee == lookup.takeName || callee == lookup.dropName
                || callee == lookup.reversedName || callee == lookup.asReversedName || callee == lookup.sortedName || callee == lookup.distinctName
                || callee == lookup.shuffledName
                || callee == lookup.scanName || callee == lookup.runningFoldName
            {
                state.listExprIDs.insert(result.rawValue)
            }
        }

        if state.rangeExprIDs.contains(receiverRaw) {
            if callee == lookup.reversedName {
                state.rangeExprIDs.insert(result.rawValue)
                if state.charRangeExprIDs.contains(receiverRaw) {
                    state.charRangeExprIDs.insert(result.rawValue)
                }
                if state.ulongRangeExprIDs.contains(receiverRaw) {
                    state.ulongRangeExprIDs.insert(result.rawValue)
                }
            } else if callee == lookup.toListName || callee == lookup.mapName {
                state.listExprIDs.insert(result.rawValue)
            }
        }

        if state.stringExprIDs.contains(receiverRaw) {
            if callee == lookup.mapName || callee == lookup.filterName {
                state.stringExprIDs.insert(result.rawValue)
            }
        }
    }

    private func collectReferencedExprIDs(function: KIRFunction) -> Set<Int32> {
        var referencedExprIDs: Set<Int32> = []
        for instruction in function.body {
            switch instruction {
            case let .call(_, _, arguments, result, _, _, _, _):
                for arg in arguments { referencedExprIDs.insert(arg.rawValue) }
                if let result { referencedExprIDs.insert(result.rawValue) }
            case let .virtualCall(_, _, receiver, arguments, result, _, _, _):
                referencedExprIDs.insert(receiver.rawValue)
                for arg in arguments { referencedExprIDs.insert(arg.rawValue) }
                if let result { referencedExprIDs.insert(result.rawValue) }
            case let .copy(from, to):
                referencedExprIDs.insert(from.rawValue)
                referencedExprIDs.insert(to.rawValue)
            case let .constValue(result, _):
                referencedExprIDs.insert(result.rawValue)
            case let .returnValue(expr):
                referencedExprIDs.insert(expr.rawValue)
            default:
                break
            }
        }
        return referencedExprIDs
    }

    private func seedStaticCollectionAndULongFacts(
        referencedExprIDs: Set<Int32>,
        lookup: CollectionLiteralLookupTables,
        arena: KIRArena,
        sema: SemaModule,
        state: inout CollectionRewriteState,
        ulongValuedExprIDs: inout Set<Int32>
    ) {
        let types = sema.types
        let symbols = sema.symbols

        for rawID in referencedExprIDs {
            let exprID = KIRExprID(rawValue: rawID)
            guard let typeID = arena.exprType(exprID) else { continue }
            if types.makeNonNullable(typeID) == types.ulongType {
                ulongValuedExprIDs.insert(rawID)
            }
            if state.listExprIDs.contains(rawID) || state.setExprIDs.contains(rawID)
                || state.mapExprIDs.contains(rawID) || state.arrayExprIDs.contains(rawID)
                || state.sequenceExprIDs.contains(rawID) || state.stringExprIDs.contains(rawID)
                || state.sequenceTypeExprIDs.contains(rawID)
            {
                continue
            }
            classifyExprByTypeID(
                expr: exprID, typeID: typeID,
                types: types, symbols: symbols, lookup: lookup,
                state: &state
            )
        }
    }

    private func classifyExprByTypeID(
        expr: KIRExprID,
        typeID: TypeID,
        types: TypeSystem,
        symbols: SymbolTable,
        lookup: CollectionLiteralLookupTables,
        state: inout CollectionRewriteState
    ) {
        let kind = types.kind(of: typeID)
        if case .stringStruct = kind {
            state.tag(expr, as: .string)
            return
        }
        guard case let .classType(classType) = kind else { return }

        let classSymbol = classType.classSymbol
        guard let symInfo = symbols.symbol(classSymbol),
              let trackedKind = trackedStaticTypeKind(of: symInfo, lookup: lookup)
        else {
            return
        }
        state.tag(expr, as: trackedKind)
    }
}
