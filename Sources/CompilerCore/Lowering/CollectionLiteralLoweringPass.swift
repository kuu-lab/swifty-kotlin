extension CollectionLiteralConstructionLoweringPass {

    func rewriteFileCall(
        symbol: SymbolID?,
        callee: InternedString,
        arguments: [KIRExprID],
        result: KIRExprID?,
        canThrow: Bool,
        thrownResult: KIRExprID?,
        module: KIRModule,
        lookup: CollectionLiteralLookupTables,
        loweredBody: inout KIRLoweringEmitContext
    ) -> Bool {
        // STDLIB-IO-FN-040: covers `__kk_buffered_reader_useLines`, the synthetic
        // stub for `kotlin.io.Reader.useLines` (resolved against `BufferedReader`).
        // STDLIB-IO-FN-017: covers `__kk_buffered_reader_forEachLine`, the synthetic
        // stub for `kotlin.io.Reader.forEachLine` (resolved against `BufferedReader`).
        // When the KIR callee is already rewritten via externalLinkName,
        // the lambda argument must be supplemented with closureRaw (0)
        // so the runtime receives (receiverRaw, fnPtr, closureRaw, outThrown).
        if callee == lookup.kkBufferedReaderUseLinesName
            || callee == lookup.kkBufferedReaderForEachLineName
        {
            let zeroExpr = module.arena.appendExpr(.intLiteral(0), type: nil)
            loweredBody.append(.constValue(result: zeroExpr, value: .intLiteral(0)))
            loweredBody.append(.call(
                symbol: symbol,
                callee: callee,
                arguments: arguments + [zeroExpr],
                result: result,
                canThrow: canThrow,
                thrownResult: thrownResult
            ))
            return true
        }

        return false
    }
}

extension CollectionLiteralConstructionLoweringPass {
    func rewriteHigherOrderCollectionCall(
        callee: InternedString,
        arguments: [KIRExprID],
        result: KIRExprID?,
        canThrow: Bool,
        thrownResult: KIRExprID?,
        module: KIRModule,
        ctx: KIRContext,
        lookup: CollectionLiteralLookupTables,
        state: inout CollectionRewriteState,
        loweredBody: inout KIRLoweringEmitContext
    ) -> Bool {
        if let receiverCandidate = arguments.first {
            classifyTrackedExprByStaticType(
                receiverCandidate,
                module: module,
                sema: ctx.sema,
                lookup: lookup,
                state: &state
            )
        }

        if rewriteCoreHigherOrderCollectionCall(
            callee: callee,
            arguments: arguments,
            result: result,
            canThrow: canThrow,
            thrownResult: thrownResult,
            module: module,
            lookup: lookup,
            state: &state,
            loweredBody: &loweredBody
        ) {
            return true
        }

        if rewriteTransformHigherOrderCollectionCall(
            callee: callee,
            arguments: arguments,
            result: result,
            canThrow: canThrow,
            thrownResult: thrownResult,
            module: module,
            ctx: ctx,
            lookup: lookup,
            state: &state,
            loweredBody: &loweredBody
        ) {
            return true
        }

        if rewriteAccumulationHigherOrderCollectionCall(
            callee: callee,
            arguments: arguments,
            result: result,
            canThrow: canThrow,
            thrownResult: thrownResult,
            module: module,
            lookup: lookup,
            state: &state,
            loweredBody: &loweredBody
        ) {
            return true
        }

        return false
    }
}

extension CollectionLiteralConstructionLoweringPass {
    func rewriteAccumulationHigherOrderCollectionCall(
        callee: InternedString,
        arguments: [KIRExprID],
        result: KIRExprID?,
        canThrow: Bool,
        thrownResult: KIRExprID?,
        module: KIRModule,
        lookup: CollectionLiteralLookupTables,
        state: inout CollectionRewriteState,
        loweredBody: inout KIRLoweringEmitContext
    ) -> Bool {
        let operation: LeanSequenceAccumulationRewritePlanner.Operation
        if callee == lookup.kkSequenceReduceIndexedName {
            operation = .reduceIndexed
        } else if callee == lookup.kkSequenceReduceIndexedOrNullName {
            operation = .reduceIndexedOrNull
        } else {
            return false
        }

        let isTrackedRuntimeSequence = arguments.first.map {
            state.sequenceExprIDs.contains($0.rawValue)
        } ?? false
        guard let argumentCount = UInt8(exactly: arguments.count) else { return false }
        let decision = LeanSequenceAccumulationRewritePlanner.authoritativeDecision(
            .init(
                operation: operation,
                isTrackedRuntimeSequence: isTrackedRuntimeSequence,
                argumentCount: Int(argumentCount)
            )
        )

        let kkName: InternedString
        switch decision.action {
        case .notApplicable:
            return false
        case .reduceIndexed:
            kkName = lookup.kkSequenceReduceIndexedName
        case .reduceIndexedOrNull:
            kkName = lookup.kkSequenceReduceIndexedOrNullName
        }

        guard arguments.count >= 2, let receiverID = arguments.first else { return false }
        let lambdaID = arguments[1]
        let closureRawID: KIRExprID
        switch decision.closureEnvironment {
        case .synthesizeZero:
            let emptyEnvironment = module.arena.appendExpr(.intLiteral(0), type: nil)
            loweredBody.append(.constValue(result: emptyEnvironment, value: .intLiteral(0)))
            closureRawID = emptyEnvironment
        case .forwardArgument:
            guard arguments.count == 3 else { return false }
            closureRawID = arguments[2]
        }

        let callResult = result ?? module.arena.appendTemporary(type: nil)
        loweredBody.append(.call(
            callee: kkName,
            arguments: [receiverID, lambdaID, closureRawID],
            result: callResult,
            canThrow: canThrow,
            thrownResult: thrownResult
        ))
        return true
    }
}

extension CollectionLiteralConstructionLoweringPass {

    func rewriteRuntimeAdapterCall(
        callee: InternedString,
        arguments: [KIRExprID],
        result: KIRExprID?,
        canThrow: Bool,
        thrownResult: KIRExprID?,
        module: KIRModule,
        lookup: CollectionLiteralLookupTables,
        state: inout CollectionRewriteState,
        loweredBody: inout KIRLoweringEmitContext
    ) -> Bool {
        if callee == lookup.kkListSortedWithName, arguments.count == 2 {
            let receiverID = arguments[0]
            let comparatorExpr = arguments[1]
            let zeroExpr = module.arena.appendExpr(.intLiteral(0), type: nil)
            loweredBody.append(.constValue(result: zeroExpr, value: .intLiteral(0)))
            loweredBody.append(.call(
                callee: lookup.kkListSortedWithName,
                arguments: [receiverID, comparatorExpr, zeroExpr],
                result: result,
                canThrow: canThrow,
                thrownResult: thrownResult
            ))
            if let result {
                state.listExprIDs.insert(result.rawValue)
            }
            return true
        }

        return false
    }
}

extension CollectionLiteralConstructionLoweringPass {
    func rewriteSequenceCollectionCall(
        symbol: SymbolID?,
        callee: InternedString,
        arguments: [KIRExprID],
        result: KIRExprID?,
        canThrow: Bool,
        thrownResult: KIRExprID?,
        instruction: KIRInstruction,
        module: KIRModule,
        ctx: KIRContext,
        lookup: CollectionLiteralLookupTables,
        state: inout CollectionRewriteState,
        loweredBody: inout KIRLoweringEmitContext
    ) -> Bool {
        if rewriteSequencePipelineCall(
            symbol: symbol,
            callee: callee,
            arguments: arguments,
            result: result,
            instruction: instruction,
            module: module,
            ctx: ctx,
            lookup: lookup,
            state: &state,
            loweredBody: &loweredBody
        ) {
            return true
        }

        if rewriteSequenceTerminalCall(
            symbol: symbol,
            callee: callee,
            arguments: arguments,
            result: result,
            canThrow: canThrow,
            thrownResult: thrownResult,
            module: module,
            ctx: ctx,
            lookup: lookup,
            state: &state,
            loweredBody: &loweredBody
        ) {
            return true
        }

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

        return false
    }
}

struct ArrayLookupNames {
    let arrayOfName: InternedString
    let emptyArrayName: InternedString
    let intArrayOfName: InternedString
    let longArrayOfName: InternedString
    let shortArrayOfName: InternedString
    let byteArrayOfName: InternedString
    let ubyteArrayOfName: InternedString
    let ushortArrayOfName: InternedString
    let uintArrayOfName: InternedString
    let ulongArrayOfName: InternedString
    let doubleArrayOfName: InternedString
    let floatArrayOfName: InternedString
    let booleanArrayOfName: InternedString
    let charArrayOfName: InternedString
    let kkEmptyArrayName: InternedString
    let kkArraySizeName: InternedString
    let kkArrayNewName: InternedString
    let kkArraySetName: InternedString
    let kkArrayToListName: InternedString
    let kkArrayCopyOfName: InternedString
    let kkListAsSequenceName: InternedString
    let kkArrayAsSequenceName: InternedString
    let kkArrayOfName: InternedString
    let arrayOfFactoryNames: Set<InternedString>

    init(interner: StringInterner) {
        arrayOfName = interner.intern("arrayOf")
        emptyArrayName = interner.intern("emptyArray")
        intArrayOfName = interner.intern("intArrayOf")
        longArrayOfName = interner.intern("longArrayOf")
        shortArrayOfName = interner.intern("shortArrayOf")
        byteArrayOfName = interner.intern("byteArrayOf")
        ubyteArrayOfName = interner.intern("ubyteArrayOf")
        ushortArrayOfName = interner.intern("ushortArrayOf")
        uintArrayOfName = interner.intern("uintArrayOf")
        ulongArrayOfName = interner.intern("ulongArrayOf")
        doubleArrayOfName = interner.intern("doubleArrayOf")
        floatArrayOfName = interner.intern("floatArrayOf")
        booleanArrayOfName = interner.intern("booleanArrayOf")
        charArrayOfName = interner.intern("charArrayOf")
        kkEmptyArrayName = interner.intern("kk_empty_array")
        kkArraySizeName = interner.intern("__kk_array_size")
        kkArrayNewName = interner.intern("kk_array_new")
        kkArraySetName = interner.intern("kk_array_set")
        kkArrayToListName = interner.intern("__kk_array_toList")
        kkArrayCopyOfName = interner.intern("__kk_array_copyOf")
        kkListAsSequenceName = interner.intern("kk_list_asSequence")
        kkArrayAsSequenceName = interner.intern("kk_array_asSequence")
        kkArrayOfName = interner.intern("kk_array_of")
        arrayOfFactoryNames = [arrayOfName, emptyArrayName, intArrayOfName, longArrayOfName, shortArrayOfName, byteArrayOfName, ubyteArrayOfName, ushortArrayOfName, uintArrayOfName, ulongArrayOfName, doubleArrayOfName, floatArrayOfName, booleanArrayOfName, charArrayOfName]
    }
}

struct FileIOLookupNames {
    let kkBufferedReaderForEachLineName: InternedString
    let kkBufferedReaderUseLinesName: InternedString

    init(interner: StringInterner) {
        kkBufferedReaderForEachLineName = interner.intern("__kk_buffered_reader_forEachLine")
        kkBufferedReaderUseLinesName = interner.intern("__kk_buffered_reader_useLines")
    }
}

struct ListLookupNames {
    let listOfName: InternedString
    let mutableListOfName: InternedString
    let arrayListOfName: InternedString
    let emptyListName: InternedString
    let arrayListName: InternedString
    let kkListOfName: InternedString
    let kkArrayListOfName: InternedString
    let kkEmptyListName: InternedString
    let kkListSizeName: InternedString
    let kkListGetName: InternedString
    let kkListIsEmptyName: InternedString
    let kkListIteratorName: InternedString
    let kkListIteratorHasNextName: InternedString
    let kkListIteratorNextName: InternedString
    let kkListIteratorHasPreviousName: InternedString
    let kkListIteratorPreviousName: InternedString
    let kkListIteratorNextIndexName: InternedString
    let kkListIteratorPreviousIndexName: InternedString
    let kkCollectionToArrayListName: InternedString
    let kkCollectionToCollectionName: InternedString
    let kkListGroupByName: InternedString
    let kkListGroupByTransformName: InternedString
    let kkListAssociateByName: InternedString
    let kkListAssociateByTransformName: InternedString
    let kkListAssociateWithName: InternedString
    let kkListAssociateName: InternedString
    let kkListAssociateByToName: InternedString
    let kkListAssociateWithToName: InternedString
    let kkListGroupByToName: InternedString
    let kkListZipBridgeName: InternedString
    let kkListZipTransformBridgeName: InternedString
    let kkListZipWithNextBridgeName: InternedString
    let kkListZipWithNextTransformBridgeName: InternedString
    let kkListUnzipName: InternedString
    let kkListChunkedBridgeName: InternedString
    let kkListChunkedTransformBridgeName: InternedString
    let kkListWindowedBridgeName: InternedString
    let kkListWindowedTransformBridgeName: InternedString
    let kkListSortedWithName: InternedString
    let kkListPartitionName: InternedString
    let listIteratorMemberName: InternedString
    let hasPreviousName: InternedString
    let previousName: InternedString
    let nextIndexName: InternedString
    let previousIndexName: InternedString
    let listFactoryNames: Set<InternedString>
    let mutableListConstructorNames: Set<InternedString>

    init(interner: StringInterner) {
        listOfName = interner.intern("listOf")
        mutableListOfName = interner.intern("mutableListOf")
        arrayListOfName = interner.intern("arrayListOf")
        emptyListName = interner.intern("emptyList")
        arrayListName = interner.intern("ArrayList")
        kkListOfName = interner.intern("__kk_list_of")
        kkArrayListOfName = interner.intern("__kk_array_list_of")
        kkEmptyListName = interner.intern("__kk_emptyList")
        kkListSizeName = interner.intern("__kk_list_size")
        kkListGetName = interner.intern("__kk_list_get")
        kkListIsEmptyName = interner.intern("kk_list_is_empty")
        kkListIteratorName = interner.intern("kk_list_iterator")
        kkListIteratorHasNextName = interner.intern("kk_list_iterator_hasNext")
        kkListIteratorNextName = interner.intern("kk_list_iterator_next")
        kkListIteratorHasPreviousName = interner.intern("kk_list_iterator_hasPrevious")
        kkListIteratorPreviousName = interner.intern("kk_list_iterator_previous")
        kkListIteratorNextIndexName = interner.intern("kk_list_iterator_nextIndex")
        kkListIteratorPreviousIndexName = interner.intern("kk_list_iterator_previousIndex")
        kkCollectionToArrayListName = interner.intern("__kk_collection_toArrayList")
        kkCollectionToCollectionName = interner.intern("__kk_collection_toCollection")
        kkListGroupByName = .invalid
        kkListGroupByTransformName = .invalid
        kkListAssociateByName = .invalid
        kkListAssociateByTransformName = .invalid
        kkListAssociateWithName = .invalid
        kkListAssociateName = .invalid
        kkListAssociateByToName = .invalid
        kkListAssociateWithToName = .invalid
        kkListGroupByToName = .invalid
        kkListZipBridgeName = interner.intern("__kk_list_zip")
        kkListZipTransformBridgeName = interner.intern("__kk_list_zip_transform")
        kkListZipWithNextBridgeName = interner.intern("__kk_list_zipWithNext")
        kkListZipWithNextTransformBridgeName = interner.intern("__kk_list_zipWithNextTransform")
        kkListUnzipName = .invalid
        kkListChunkedBridgeName = interner.intern("__kk_list_chunked")
        kkListChunkedTransformBridgeName = interner.intern("__kk_list_chunked_transform")
        kkListWindowedBridgeName = interner.intern("__kk_list_windowed")
        kkListWindowedTransformBridgeName = interner.intern("__kk_list_windowed_transform")
        kkListSortedWithName = interner.intern("kk_list_sortedWith")
        kkListPartitionName = .invalid
        listIteratorMemberName = interner.intern("listIterator")
        hasPreviousName = interner.intern("hasPrevious")
        previousName = interner.intern("previous")
        nextIndexName = interner.intern("nextIndex")
        previousIndexName = interner.intern("previousIndex")
        listFactoryNames = [listOfName, mutableListOfName, arrayListOfName, emptyListName]
        mutableListConstructorNames = [arrayListName]
    }
}

struct MapLookupNames {
    let mapOfName: InternedString
    let mutableMapOfName: InternedString
    let hashMapOfName: InternedString
    let linkedMapOfName: InternedString
    let emptyMapName: InternedString
    let hashMapName: InternedString
    let linkedHashMapName: InternedString
    let treeMapName: InternedString
    let sortedMapOfName: InternedString
    let kkTreeMapNewName: InternedString
    let kkTreeMapNewMapName: InternedString
    let kkTreeMapNewSortedMapName: InternedString
    let kkEmptyMapName: InternedString
    let kkMapOfName: InternedString
    let kkHashMapOfName: InternedString
    let kkLinkedHashMapOfName: InternedString
    let kkMapSizeName: InternedString
    let kkMapGetName: InternedString
    let kkMapIsEmptyName: InternedString
    let kkMapIteratorName: InternedString
    let kkMapIteratorHasNextName: InternedString
    let kkMapIteratorNextName: InternedString
    let kkMutableMapPutAllName: InternedString
    let mapFactoryNames: Set<InternedString>
    let mutableMapConstructorNames: Set<InternedString>

    init(interner: StringInterner) {
        mapOfName = interner.intern("mapOf")
        mutableMapOfName = interner.intern("mutableMapOf")
        hashMapOfName = interner.intern("hashMapOf")
        linkedMapOfName = interner.intern("linkedMapOf")
        emptyMapName = interner.intern("emptyMap")
        hashMapName = interner.intern("HashMap")
        linkedHashMapName = interner.intern("LinkedHashMap")
        treeMapName = interner.intern("TreeMap")
        sortedMapOfName = interner.intern("sortedMapOf")
        kkTreeMapNewName = interner.intern("__kk_tree_map_new")
        kkTreeMapNewMapName = interner.intern("__kk_tree_map_new_map")
        kkTreeMapNewSortedMapName = interner.intern("__kk_tree_map_new_sorted_map")
        kkEmptyMapName = interner.intern("__kk_emptyMap")
        kkMapOfName = interner.intern("__kk_map_of")
        kkHashMapOfName = interner.intern("__kk_hash_map_of")
        kkLinkedHashMapOfName = interner.intern("__kk_linked_hash_map_of")
        kkMapSizeName = interner.intern("__kk_map_size")
        kkMapGetName = interner.intern("__kk_map_get")
        kkMapIsEmptyName = interner.intern("__kk_map_is_empty")
        kkMapIteratorName = interner.intern("__kk_map_iterator")
        kkMapIteratorHasNextName = interner.intern("__kk_map_iterator_hasNext")
        kkMapIteratorNextName = interner.intern("__kk_map_iterator_next")
        kkMutableMapPutAllName = interner.intern("__kk_mutable_map_putAll")
        mapFactoryNames = [mapOfName, mutableMapOfName, hashMapOfName, linkedMapOfName, emptyMapName]
        mutableMapConstructorNames = [hashMapName, linkedHashMapName]
    }
}

struct SetLookupNames {
    let setOfName: InternedString
    let setOfNotNullName: InternedString
    let mutableSetOfName: InternedString
    let linkedSetOfName: InternedString
    let hashSetOfName: InternedString
    let emptySetName: InternedString
    let hashSetName: InternedString
    let linkedHashSetName: InternedString
    let treeSetName: InternedString
    let sortedSetOfName: InternedString
    let kkTreeSetNewName: InternedString
    let kkTreeSetNewCollectionName: InternedString
    let kkTreeSetNewSortedSetName: InternedString
    let kkEmptySetName: InternedString
    let kkSetOfName: InternedString
    let kkSetOfNotNullName: InternedString
    let kkSetOfNotNullSingleName: InternedString
    let kkSetSizeName: InternedString
    let kkSetContainsName: InternedString
    let kkSetIsEmptyName: InternedString
    let kkIterableToMutableSetName: InternedString
    let kkHashSetOfName: InternedString
    let kkLinkedHashSetOfName: InternedString
    let kkIterableToHashSetName: InternedString
    let kkMutableSetAddName: InternedString
    let kkMutableSetRemoveName: InternedString
    let setFactoryNames: Set<InternedString>
    let mutableSetConstructorNames: Set<InternedString>

    init(interner: StringInterner) {
        setOfName = interner.intern("setOf")
        setOfNotNullName = interner.intern("setOfNotNull")
        mutableSetOfName = interner.intern("mutableSetOf")
        linkedSetOfName = interner.intern("linkedSetOf")
        hashSetOfName = interner.intern("hashSetOf")
        emptySetName = interner.intern("emptySet")
        hashSetName = interner.intern("HashSet")
        linkedHashSetName = interner.intern("LinkedHashSet")
        treeSetName = interner.intern("TreeSet")
        sortedSetOfName = interner.intern("sortedSetOf")
        kkTreeSetNewName = interner.intern("__kk_tree_set_new")
        kkTreeSetNewCollectionName = interner.intern("__kk_tree_set_new_collection")
        kkTreeSetNewSortedSetName = interner.intern("__kk_tree_set_new_sorted_set")
        kkEmptySetName = interner.intern("__kk_emptySet")
        kkSetOfName = interner.intern("__kk_set_of")
        kkSetOfNotNullName = interner.intern("__kk_set_of_not_null")
        kkSetOfNotNullSingleName = interner.intern("__kk_set_of_not_null_single")
        kkSetSizeName = interner.intern("__kk_set_size")
        kkSetContainsName = interner.intern("__kk_set_contains")
        kkSetIsEmptyName = interner.intern("__kk_set_is_empty")
        kkIterableToMutableSetName = interner.intern("__kk_iterable_toMutableSet")
        kkHashSetOfName = interner.intern("__kk_hash_set_of")
        kkLinkedHashSetOfName = interner.intern("__kk_linked_hash_set_of")
        kkIterableToHashSetName = interner.intern("__kk_iterable_toHashSet")
        kkMutableSetAddName = interner.intern("__kk_mutable_set_add")
        kkMutableSetRemoveName = interner.intern("__kk_mutable_set_remove")
        setFactoryNames = [setOfName, setOfNotNullName, mutableSetOfName, hashSetOfName, linkedSetOfName, emptySetName]
        mutableSetConstructorNames = [hashSetName, linkedHashSetName]
    }
}

struct StaticTypeClassificationNames {
    struct Entry {
        let kind: CollectionLiteralTrackedStaticTypeKind
        let package: [InternedString]
    }

    let trackedKindBySimpleName: [InternedString: Entry]

    let sourceObjectConstructingAsSequenceReceivers: Set<[InternedString]>

    init(interner: StringInterner) {
        let kotlinPackage = [interner.intern("kotlin")]
        let collectionsPackage = kotlinPackage + [interner.intern("collections")]
        let sequencesPackage = kotlinPackage + [interner.intern("sequences")]
        let javaUtilPackage = [interner.intern("java"), interner.intern("util")]

        var byName: [InternedString: Entry] = [:]
        for name in [
            "List", "MutableList", "ArrayList", "AbstractList", "AbstractMutableList",
        ] {
            byName[interner.intern(name)] = Entry(kind: .list, package: collectionsPackage)
        }
        for name in [
            "Set", "MutableSet", "HashSet", "LinkedHashSet", "AbstractSet", "AbstractMutableSet",
        ] {
            byName[interner.intern(name)] = Entry(kind: .set, package: collectionsPackage)
        }
        for name in [
            "Map", "MutableMap", "HashMap", "LinkedHashMap", "AbstractMap", "AbstractMutableMap",
        ] {
            byName[interner.intern(name)] = Entry(kind: .map, package: collectionsPackage)
        }
        for name in ["SortedSet", "NavigableSet", "TreeSet"] {
            byName[interner.intern(name)] = Entry(kind: .set, package: javaUtilPackage)
        }
        for name in ["SortedMap", "NavigableMap", "TreeMap"] {
            byName[interner.intern(name)] = Entry(kind: .map, package: javaUtilPackage)
        }
        for name in [
            "Array", "IntArray", "LongArray", "DoubleArray", "FloatArray",
            "BooleanArray", "CharArray", "ByteArray", "ShortArray",
            "UByteArray", "UShortArray", "UIntArray", "ULongArray",
        ] {
            byName[interner.intern(name)] = Entry(kind: .array, package: kotlinPackage)
        }
        byName[interner.intern("Sequence")] = Entry(kind: .sequence, package: sequencesPackage)
        byName[interner.intern("String")] = Entry(kind: .string, package: kotlinPackage)
        trackedKindBySimpleName = byName

        sourceObjectConstructingAsSequenceReceivers = [
            collectionsPackage + [interner.intern("Iterable")],
            collectionsPackage + [interner.intern("Iterator")],
            collectionsPackage + [interner.intern("Map")],
            kotlinPackage + [interner.intern("CharSequence")],
        ]
    }
}

struct StringLookupNames {
    let kkStringSplitName: InternedString
    let stringProducingCallees: Set<InternedString>

    init(interner: StringInterner) {
        kkStringSplitName = interner.intern("__kk_string_split")
        stringProducingCallees = [
            interner.intern("__kk_string_concat_flat"),
            interner.intern("__kk_string_intern"),
            interner.intern("kk_string_lowercase"),
            interner.intern("kk_string_uppercase"),
            interner.intern("kk_string_replace_flat"),
            interner.intern("kk_string_replaceFirst_flat"),
        ]
    }
}

extension CollectionLiteralLoweringSupport {
    func sequenceRuntimeRepresentationForCall(
        symbol: SymbolID?,
        receiver: KIRExprID?,
        state: CollectionRewriteState,
        module: KIRModule,
        sema: SemaModule?,
        interner: StringInterner
    ) -> SequenceRuntimeRepresentation {
        guard let receiver else {
            return .notSequence
        }

        let representation = state.sequenceRuntimeRepresentation(of: receiver)
        guard representation == .unknown, let sema else {
            return representation
        }

        let receiverType: TypeID?
        if let symbol {
            // A resolved top-level function has no receiver. Do not mistake
            // its first ordinary argument for an extension receiver merely
            // because that argument happens to have static type Sequence.
            guard let signature = sema.symbols.functionSignature(for: symbol) else {
                return representation
            }
            guard let signatureReceiverType = signature.receiverType else {
                return .notSequence
            }
            receiverType = signatureReceiverType
        } else {
            receiverType = module.arena.exprType(receiver)
        }
        guard let receiverType else { return representation }
        guard let (_, receiverSymbol) = resolveClassTypeSymbol(receiverType, sema: sema) else {
            return representation
        }
        let sequenceFQName = [
            interner.intern("kotlin"),
            interner.intern("sequences"),
            interner.intern("Sequence"),
        ]
        return receiverSymbol.fqName == sequenceFQName ? .unknown : .notSequence
    }
}

enum CollectionLiteralTrackedStaticTypeKind {
    case list
    case set
    case map
    case array
    case sequence
    case string
}

extension CollectionLiteralLoweringSupport {
    func classifyTrackedExprByStaticType(
        _ expr: KIRExprID,
        module: KIRModule,
        sema: SemaModule?,
        lookup: CollectionLiteralLookupTables,
        state: inout CollectionRewriteState
    ) {
        let raw = expr.rawValue
        if state.listExprIDs.contains(raw) || state.setExprIDs.contains(raw)
            || state.mapExprIDs.contains(raw) || state.arrayExprIDs.contains(raw)
            || state.sequenceExprIDs.contains(raw) || state.stringExprIDs.contains(raw)
            || state.sequenceTypeExprIDs.contains(raw)
        {
            return
        }
        guard let sema,
              let typeID = module.arena.exprType(expr)
        else {
            return
        }
        let nonNullType = sema.types.makeNonNullable(typeID)
        guard let (_, symbol) = resolveClassTypeSymbol(nonNullType, sema: sema) else {
            return
        }
        // Route every tracked kind through `Classification.init(_:)` (via
        // `state.tag`) instead of a hand-written switch that inserts into a
        // raw set here: a second, independent mapping is how `.sequence`'s
        // case could silently insert into `sequenceExprIDs` (the confirmed-
        // `RuntimeSequenceBox` set) instead of `sequenceTypeExprIDs` once the
        // Sequence case below started returning non-nil again
        // (RF-LOWER-STATE-009). `seedCollectionExprIDsFromStaticTypes` in
        // +PreScan.swift already goes through `state.tag` for this reason.
        guard let trackedKind = trackedStaticTypeKind(of: symbol, lookup: lookup) else {
            return
        }
        state.tag(expr, as: trackedKind)
    }

    func trackedStaticTypeKind(
        of symbol: SemanticSymbol,
        lookup: CollectionLiteralLookupTables
    ) -> CollectionLiteralTrackedStaticTypeKind? {
        let names = lookup.staticTypeClassification
        if symbol.fqName.isEmpty {
            guard symbol.flags.contains(.synthetic),
                  let entry = names.trackedKindBySimpleName[symbol.name]
            else {
                return nil
            }
            return entry.kind
        }
        guard let simpleName = symbol.fqName.last,
              let entry = names.trackedKindBySimpleName[simpleName],
              symbol.fqName.count == entry.package.count + 1,
              symbol.fqName.dropLast().elementsEqual(entry.package)
        else {
            return nil
        }
        return entry.kind
    }

    func trackedStaticTypeKind(
        of expr: KIRExprID,
        module: KIRModule,
        sema: SemaModule?,
        lookup: CollectionLiteralLookupTables
    ) -> CollectionLiteralTrackedStaticTypeKind? {
        guard let sema,
              let typeID = module.arena.exprType(expr)
        else {
            return nil
        }
        let nonNullType = sema.types.makeNonNullable(typeID)
        guard let (_, symbol) = resolveClassTypeSymbol(nonNullType, sema: sema) else {
            return nil
        }
        return trackedStaticTypeKind(of: symbol, lookup: lookup)
    }

    func isKnownSourceObjectConstructingAsSequenceReceiver(
        symbol: SymbolID,
        sema: SemaModule,
        lookup: CollectionLiteralLookupTables
    ) -> Bool {
        guard let signature = sema.symbols.functionSignature(for: symbol),
              let receiverType = signature.receiverType,
              let (_, classSymbol) = resolveClassTypeSymbol(receiverType, sema: sema)
        else {
            return false
        }
        return lookup.staticTypeClassification.sourceObjectConstructingAsSequenceReceivers
            .contains(classSymbol.fqName)
    }
}

extension CollectionVirtualCallRewriteLoweringPass {
    func rewriteCollectionPropertyVirtualCall(
        callee: InternedString,
        receiver: KIRExprID,
        arguments: [KIRExprID],
        result: KIRExprID?,
        lookup: CollectionLiteralLookupTables,
        state: CollectionRewriteState,
        loweredBody: inout KIRLoweringEmitContext
    ) -> Bool {
        if callee == lookup.sizeName || callee == lookup.countName, arguments.isEmpty {
            if state.contains(.list, receiver) {
                loweredBody.append(.call(callee: lookup.kkListSizeName, arguments: [receiver], result: result, canThrow: false))
                return true
            }
            if state.contains(.set, receiver) {
                loweredBody.append(.call(callee: lookup.kkSetSizeName, arguments: [receiver], result: result, canThrow: false))
                return true
            }
            if state.contains(.map, receiver) {
                loweredBody.append(.call(callee: lookup.kkMapSizeName, arguments: [receiver], result: result, canThrow: false))
                return true
            }
            if state.contains(.array, receiver) {
                loweredBody.append(.call(callee: lookup.kkArraySizeName, arguments: [receiver], result: result, canThrow: false))
                return true
            }
        }

        if callee == lookup.containsName, arguments.count == 1 {
            if state.contains(.set, receiver) {
                loweredBody.append(.call(callee: lookup.kkSetContainsName, arguments: [receiver] + arguments, result: result, canThrow: false))
                return true
            }
        }

        if callee == lookup.isEmptyName, arguments.isEmpty {
            if state.contains(.list, receiver) {
                loweredBody.append(.call(callee: lookup.kkListIsEmptyName, arguments: [receiver], result: result, canThrow: false))
                return true
            }
            if state.contains(.set, receiver) {
                loweredBody.append(.call(callee: lookup.kkSetIsEmptyName, arguments: [receiver], result: result, canThrow: false))
                return true
            }
            if state.contains(.map, receiver) {
                loweredBody.append(.call(callee: lookup.kkMapIsEmptyName, arguments: [receiver], result: result, canThrow: false))
                return true
            }
        }

        return false
    }
}

final class CollectionLiteralLoweringPass: LoweringPass {
    static let name = "CollectionLiteralLowering"
    static let requiredStage: KIRStage = .desugared
    static let producedStage: KIRStage = .desugared

    func run(module: KIRModule, ctx: KIRContext) throws {
        try CollectionLiteralLoweringRegistry(interner: ctx.interner)
            .run(module: module, ctx: ctx, recordAs: Self.name)
    }
}

enum LeanSequenceFlatMapPlanner {
    enum Operation: UInt8 {
        case flatMap = 0
        case flatMapIndexed = 1
    }

    enum CallbackForm: UInt8 {
        case packedFunctionValue = 0
        case expandedCalleeEnvironment = 1
    }

    enum Action: UInt8 {
        case preserve = 0
        case unpackPackedFunctionValue = 1
        case useExpandedCalleeEnvironment = 2
    }

    struct Plan: Equatable {
        let action: Action
        let resultIsSequence: Bool
    }

    static func plan(
        operation: Operation,
        callbackForm: CallbackForm,
        receiverIsSequence: Bool,
        receiverIsArray: Bool,
        isSequenceStdlibFunction: Bool
    ) -> Plan? {
        guard let encoded = LeanParser.sequenceFlatMapPlan(
            operation: operation.rawValue,
            callbackForm: callbackForm.rawValue,
            receiverIsSequence: receiverIsSequence ? 1 : 0,
            receiverIsArray: receiverIsArray ? 1 : 0,
            isSequenceStdlibFunction: isSequenceStdlibFunction ? 1 : 0
        ),
              let action = Action(rawValue: encoded.action),
              encoded.resultIsSequence <= 1
        else {
            return nil
        }
        return Plan(action: action, resultIsSequence: encoded.resultIsSequence == 1)
    }

    static func authoritativePlan(
        operation: Operation,
        callbackForm: CallbackForm,
        receiverIsSequence: Bool,
        receiverIsArray: Bool,
        isSequenceStdlibFunction: Bool
    ) -> Plan {
        requireLeanResult(plan(
            operation: operation,
            callbackForm: callbackForm,
            receiverIsSequence: receiverIsSequence,
            receiverIsArray: receiverIsArray,
            isSequenceStdlibFunction: isSequenceStdlibFunction
        ))
    }
}

enum LeanToCollectionRewritePlanner {
    enum Runtime: UInt8 {
        case none
        case collection
        case sequence
    }

    enum ResultKind: UInt8 {
        case untracked
        case list
        case set
    }

    struct Input {
        let receiverIsList: Bool
        let receiverIsSet: Bool
        let receiverIsArray: Bool
        let receiverIsSequence: Bool
        let destinationIsList: Bool
        let destinationIsSet: Bool
    }

    struct Plan {
        let runtime: Runtime
        let aliasesDestination: Bool
        let resultKind: ResultKind
    }

    static func plan(_ input: Input) -> Plan {
        let encoded = requireLeanResult(LeanParser.toCollectionRewritePlan(ToCollectionRewritePlanInput(
            receiverList: input.receiverIsList ? 1 : 0,
            receiverSet: input.receiverIsSet ? 1 : 0,
            receiverArray: input.receiverIsArray ? 1 : 0,
            receiverSequence: input.receiverIsSequence ? 1 : 0,
            destinationList: input.destinationIsList ? 1 : 0,
            destinationSet: input.destinationIsSet ? 1 : 0
        )))
        guard encoded & 0xe0 == 0 else {
            preconditionFailure("LeanToCollectionRewritePlanner returned a plan with unknown bits")
        }
        let bits = encoded
        guard let runtime = Runtime(rawValue: bits & 0x03),
              let resultKind = ResultKind(rawValue: (bits >> 3) & 0x03)
        else {
            preconditionFailure("LeanToCollectionRewritePlanner returned an invalid plan")
        }
        return Plan(
            runtime: runtime,
            aliasesDestination: bits & 0x04 != 0,
            resultKind: resultKind
        )
    }
}

enum SourceBackedCalleeResolution: Equatable {
    case unresolved
    case unknownSymbol
    case sourceBacked
    case externalBridge
}

extension SourceBackedCalleeResolution {
    init(symbol: SymbolID?, sema: SemaModule?) {
        guard let symbol, let sema else {
            self = .unresolved
            return
        }
        guard sema.symbols.symbol(symbol) != nil else {
            self = .unknownSymbol
            return
        }
        self = sema.symbols.isSourceBackedSymbol(symbol) ? .sourceBacked : .externalBridge
    }
}

struct SourceBackedCallPreservationPolicy {
    init() {}

    func preserves(
        resolution: SourceBackedCalleeResolution,
        sequenceRuntimeRepresentation: CollectionLiteralLoweringSupport.SequenceRuntimeRepresentation
    ) -> Bool {
        guard resolution == .sourceBacked else {
            return false
        }

        switch sequenceRuntimeRepresentation {
        case .sourceObject, .notSequence:
            return true
        case .runtimeBox, .unknown:
            return false
        }
    }
}
