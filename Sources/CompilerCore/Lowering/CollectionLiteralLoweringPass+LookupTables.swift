import RuntimeABI

// Raw values are decoded by CollectionCallPropagation.Operation.ofCode in Lean.
enum CollectionDirectCallOperation: UInt8 {
    case groupBy = 1
    case associateBy = 2
    case associateWith = 3
    case associate = 4
    case associateByTo = 5
    case associateWithTo = 6
    case groupByTo = 7
    case map = 8
    case filter = 9
    case mapValues = 10
    case mapKeys = 11
    case filterKeys = 12
    case filterValues = 13
    case toList = 14
    case take = 15
    case drop = 16
    case reversed = 17
    case asReversed = 18
    case sorted = 19
    case distinct = 20
    case shuffled = 21
    case scan = 22
    case runningFold = 23
    case mapIndexed = 24
    case mapNotNull = 25
    case filterIndexed = 26
    case filterNot = 27
    case chunked = 28
    case windowed = 29
}

// swiftformat:disable redundantMemberwiseInit
final class CollectionLiteralLookupTables {
    let listLookup: ListLookupNames
    let setLookup: SetLookupNames
    let mapLookup: MapLookupNames
    let sequenceLookup: SequenceLookupNames
    let arrayLookup: ArrayLookupNames
    let rangeLookup: RangeLookupNames
    let stringLookup: StringLookupNames
    let fileIOLookup: FileIOLookupNames
    let commonLookup: CommonLookupNames

    private(set) lazy var directCallOperations: [InternedString: CollectionDirectCallOperation] = [
        groupByName: .groupBy,
        associateByName: .associateBy,
        associateWithName: .associateWith,
        associateName: .associate,
        associateByToName: .associateByTo,
        associateWithToName: .associateWithTo,
        groupByToName: .groupByTo,
        mapName: .map,
        filterName: .filter,
        mapValuesName: .mapValues,
        mapKeysName: .mapKeys,
        filterKeysName: .filterKeys,
        filterValuesName: .filterValues,
        toListName: .toList,
        takeName: .take,
        dropName: .drop,
        reversedName: .reversed,
        asReversedName: .asReversed,
        sortedName: .sorted,
        distinctName: .distinct,
        shuffledName: .shuffled,
        scanName: .scan,
        runningFoldName: .runningFold,
        mapIndexedName: .mapIndexed,
        mapNotNullName: .mapNotNull,
        filterIndexedName: .filterIndexed,
        filterNotName: .filterNot,
        chunkedName: .chunked,
        windowedName: .windowed,
    ]

    // Sequence factories whose call site is known to return a
    // RuntimeSequenceBox handle. The public `sequenceOf` / `emptySequence` /
    // `generateSequence` declarations are intentionally not listed: their
    // source bodies include overloads that construct source objects, and a
    // name-only match would erase that distinction. Their results are
    // classified per resolved overload in +PreScan.swift instead (KUU-3850).
    let sequenceRuntimeBridgeReturningNames: Set<InternedString>
    let staticTypeClassification: StaticTypeClassificationNames
    private let collectionHOFRuntimeNames: [CollectionHOFRuntimeKey: InternedString]

    init(interner: StringInterner) {
        listLookup = ListLookupNames(interner: interner)
        setLookup = SetLookupNames(interner: interner)
        mapLookup = MapLookupNames(interner: interner)
        sequenceLookup = SequenceLookupNames(interner: interner)
        arrayLookup = ArrayLookupNames(interner: interner)
        rangeLookup = RangeLookupNames(interner: interner)
        stringLookup = StringLookupNames(interner: interner)
        fileIOLookup = FileIOLookupNames(interner: interner)
        commonLookup = CommonLookupNames(interner: interner)

        sequenceRuntimeBridgeReturningNames = [
            interner.intern("lineSequence"),
            interner.intern("splitToSequence"),
            arrayLookup.kkListAsSequenceName,
            arrayLookup.kkArrayAsSequenceName,
            sequenceLookup.kkSequenceBuilderBuildName,
            interner.intern("__kk_sequence_builder_build_coro"),
            interner.intern("__kk_empty_sequence"),
            interner.intern("__kk_sequence_of"),
            sequenceLookup.kkSequenceOfSingleName,
            interner.intern("__kk_sequence_generate"),
            interner.intern("__kk_sequence_generate_noarg"),
            sequenceLookup.kkSequenceConstrainOnceName,
            sequenceLookup.kkSequenceTakeName,
            sequenceLookup.kkSequenceDropName,
            sequenceLookup.kkSequenceTakeWhileName,
            sequenceLookup.kkSequenceDropWhileName,
        ]
        staticTypeClassification = StaticTypeClassificationNames(interner: interner)
        collectionHOFRuntimeNames = Dictionary(uniqueKeysWithValues: StdlibSurfaceSpec.collectionHOFMembers.flatMap { spec in
            (spec.arity.minimum ... spec.arity.maximum).map { arity in
                (
                    CollectionHOFRuntimeKey(
                        ownerKind: spec.ownerKind,
                        memberName: interner.intern(spec.memberName),
                        arity: arity
                    ),
                    interner.intern(spec.runtimeLinkName)
                )
            }
        })
    }

    var mutableListOfName: InternedString { listLookup.mutableListOfName }
    var arrayListOfName: InternedString { listLookup.arrayListOfName }
    var arrayListName: InternedString { listLookup.arrayListName }
    var kkListOfName: InternedString { listLookup.kkListOfName }
    var kkArrayListOfName: InternedString { listLookup.kkArrayListOfName }
    var kkEmptyListName: InternedString { listLookup.kkEmptyListName }
    var kkListSizeName: InternedString { listLookup.kkListSizeName }
    var kkListGetName: InternedString { listLookup.kkListGetName }
    var kkListIsEmptyName: InternedString { listLookup.kkListIsEmptyName }
    var kkListIteratorName: InternedString { listLookup.kkListIteratorName }
    var kkListIteratorHasNextName: InternedString { listLookup.kkListIteratorHasNextName }
    var kkListIteratorNextName: InternedString { listLookup.kkListIteratorNextName }
    var kkListIteratorHasPreviousName: InternedString { listLookup.kkListIteratorHasPreviousName }
    var kkListIteratorPreviousName: InternedString { listLookup.kkListIteratorPreviousName }
    var kkListIteratorNextIndexName: InternedString { listLookup.kkListIteratorNextIndexName }
    var kkListIteratorPreviousIndexName: InternedString { listLookup.kkListIteratorPreviousIndexName }
    var kkCollectionToArrayListName: InternedString { listLookup.kkCollectionToArrayListName }
    var kkCollectionToCollectionName: InternedString { listLookup.kkCollectionToCollectionName }
    var kkListGroupByName: InternedString { listLookup.kkListGroupByName }
    var kkListGroupByTransformName: InternedString { listLookup.kkListGroupByTransformName }
    var kkListAssociateByName: InternedString { listLookup.kkListAssociateByName }
    var kkListAssociateByTransformName: InternedString { listLookup.kkListAssociateByTransformName }
    var kkListAssociateWithName: InternedString { listLookup.kkListAssociateWithName }
    var kkListAssociateName: InternedString { listLookup.kkListAssociateName }
    var kkListAssociateByToName: InternedString { listLookup.kkListAssociateByToName }
    var kkListAssociateWithToName: InternedString { listLookup.kkListAssociateWithToName }
    var kkListGroupByToName: InternedString { listLookup.kkListGroupByToName }
    var kkListZipBridgeName: InternedString { listLookup.kkListZipBridgeName }
    var kkListZipTransformBridgeName: InternedString { listLookup.kkListZipTransformBridgeName }
    var kkListZipWithNextBridgeName: InternedString { listLookup.kkListZipWithNextBridgeName }
    var kkListZipWithNextTransformBridgeName: InternedString { listLookup.kkListZipWithNextTransformBridgeName }
    var kkListUnzipName: InternedString { listLookup.kkListUnzipName }
    var kkListChunkedBridgeName: InternedString { listLookup.kkListChunkedBridgeName }
    var kkListChunkedTransformBridgeName: InternedString { listLookup.kkListChunkedTransformBridgeName }
    var kkListWindowedBridgeName: InternedString { listLookup.kkListWindowedBridgeName }
    var kkListWindowedTransformBridgeName: InternedString { listLookup.kkListWindowedTransformBridgeName }
    var kkListSortedWithName: InternedString { listLookup.kkListSortedWithName }
    var kkListPartitionName: InternedString { listLookup.kkListPartitionName }
    var listIteratorMemberName: InternedString { listLookup.listIteratorMemberName }
    var hasPreviousName: InternedString { listLookup.hasPreviousName }
    var previousName: InternedString { listLookup.previousName }
    var nextIndexName: InternedString { listLookup.nextIndexName }
    var previousIndexName: InternedString { listLookup.previousIndexName }
    var listFactoryNames: Set<InternedString> { listLookup.listFactoryNames }
    var mutableListConstructorNames: Set<InternedString> { listLookup.mutableListConstructorNames }

    var setOfNotNullName: InternedString { setLookup.setOfNotNullName }
    var mutableSetOfName: InternedString { setLookup.mutableSetOfName }
    var linkedSetOfName: InternedString { setLookup.linkedSetOfName }
    var hashSetOfName: InternedString { setLookup.hashSetOfName }
    var hashSetName: InternedString { setLookup.hashSetName }
    var treeSetName: InternedString { setLookup.treeSetName }
    var sortedSetOfName: InternedString { setLookup.sortedSetOfName }
    var kkTreeSetNewName: InternedString { setLookup.kkTreeSetNewName }
    var kkTreeSetNewCollectionName: InternedString { setLookup.kkTreeSetNewCollectionName }
    var kkTreeSetNewSortedSetName: InternedString { setLookup.kkTreeSetNewSortedSetName }
    var kkEmptySetName: InternedString { setLookup.kkEmptySetName }
    var kkSetOfName: InternedString { setLookup.kkSetOfName }
    var kkSetOfNotNullName: InternedString { setLookup.kkSetOfNotNullName }
    var kkSetOfNotNullSingleName: InternedString { setLookup.kkSetOfNotNullSingleName }
    var kkSetSizeName: InternedString { setLookup.kkSetSizeName }
    var kkSetContainsName: InternedString { setLookup.kkSetContainsName }
    var kkSetIsEmptyName: InternedString { setLookup.kkSetIsEmptyName }
    var kkIterableToMutableSetName: InternedString { setLookup.kkIterableToMutableSetName }
    var kkHashSetOfName: InternedString { setLookup.kkHashSetOfName }
    var kkLinkedHashSetOfName: InternedString { setLookup.kkLinkedHashSetOfName }
    var kkIterableToHashSetName: InternedString { setLookup.kkIterableToHashSetName }
    var kkMutableSetAddName: InternedString { setLookup.kkMutableSetAddName }
    var kkMutableSetRemoveName: InternedString { setLookup.kkMutableSetRemoveName }
    var setFactoryNames: Set<InternedString> { setLookup.setFactoryNames }
    var mutableSetConstructorNames: Set<InternedString> { setLookup.mutableSetConstructorNames }

    var mutableMapOfName: InternedString { mapLookup.mutableMapOfName }
    var hashMapOfName: InternedString { mapLookup.hashMapOfName }
    var linkedMapOfName: InternedString { mapLookup.linkedMapOfName }
    var hashMapName: InternedString { mapLookup.hashMapName }
    var linkedHashMapName: InternedString { mapLookup.linkedHashMapName }
    var treeMapName: InternedString { mapLookup.treeMapName }
    var sortedMapOfName: InternedString { mapLookup.sortedMapOfName }
    var kkTreeMapNewName: InternedString { mapLookup.kkTreeMapNewName }
    var kkTreeMapNewMapName: InternedString { mapLookup.kkTreeMapNewMapName }
    var kkTreeMapNewSortedMapName: InternedString { mapLookup.kkTreeMapNewSortedMapName }
    var kkEmptyMapName: InternedString { mapLookup.kkEmptyMapName }
    var kkMapOfName: InternedString { mapLookup.kkMapOfName }
    var kkHashMapOfName: InternedString { mapLookup.kkHashMapOfName }
    var kkLinkedHashMapOfName: InternedString { mapLookup.kkLinkedHashMapOfName }
    var kkMapSizeName: InternedString { mapLookup.kkMapSizeName }
    var kkMapGetName: InternedString { mapLookup.kkMapGetName }
    var kkMapIsEmptyName: InternedString { mapLookup.kkMapIsEmptyName }
    var kkMapIteratorName: InternedString { mapLookup.kkMapIteratorName }
    var kkMapIteratorHasNextName: InternedString { mapLookup.kkMapIteratorHasNextName }
    var kkMapIteratorNextName: InternedString { mapLookup.kkMapIteratorNextName }
    var kkMutableMapPutAllName: InternedString { mapLookup.kkMutableMapPutAllName }
    var mapFactoryNames: Set<InternedString> { mapLookup.mapFactoryNames }
    var mutableMapConstructorNames: Set<InternedString> { mapLookup.mutableMapConstructorNames }

    var kkSequenceMapName: InternedString { sequenceLookup.kkSequenceMapName }
    var kkSequenceFilterName: InternedString { sequenceLookup.kkSequenceFilterName }
    var kkSequenceRequireNoNullsName: InternedString { sequenceLookup.kkSequenceRequireNoNullsName }
    var kkSequenceToListName: InternedString { sequenceLookup.kkSequenceToListName }
    var kkSequenceConstrainOnceName: InternedString { sequenceLookup.kkSequenceConstrainOnceName }
    var kkSequenceBuilderBuildName: InternedString { sequenceLookup.kkSequenceBuilderBuildName }
    var kkSequenceBuilderYieldName: InternedString { sequenceLookup.kkSequenceBuilderYieldName }
    var kkSequenceBuilderYieldAllName: InternedString { sequenceLookup.kkSequenceBuilderYieldAllName }
    var kkIteratorBuilderBuildName: InternedString { sequenceLookup.kkIteratorBuilderBuildName }
    var kkIteratorBuilderHasNextName: InternedString { sequenceLookup.kkIteratorBuilderHasNextName }
    var kkIteratorBuilderNextName: InternedString { sequenceLookup.kkIteratorBuilderNextName }
    var kkIteratorNextName: InternedString { sequenceLookup.kkIteratorNextName }
    var kkSequenceFlatMapName: InternedString { sequenceLookup.kkSequenceFlatMapName }
    var kkSequenceFlatMapIndexedName: InternedString { sequenceLookup.kkSequenceFlatMapIndexedName }
    var kkSequenceShuffledName: InternedString { sequenceLookup.kkSequenceShuffledName }
    var kkSequenceShuffledRandomName: InternedString { sequenceLookup.kkSequenceShuffledRandomName }
    var kkSequenceToSetName: InternedString { sequenceLookup.kkSequenceToSetName }
    var kkSequenceToMapName: InternedString { sequenceLookup.kkSequenceToMapName }
    var kkSequenceToCollectionName: InternedString { sequenceLookup.kkSequenceToCollectionName }
    var kkSequenceMaxName: InternedString { sequenceLookup.kkSequenceMaxName }
    var kkSequenceMaxOrNullName: InternedString { sequenceLookup.kkSequenceMaxOrNullName }
    var kkSequenceMinOrNullName: InternedString { sequenceLookup.kkSequenceMinOrNullName }
    var kkSequenceFlattenName: InternedString { sequenceLookup.kkSequenceFlattenName }
    var kkSequenceReduceIndexedName: InternedString { sequenceLookup.kkSequenceReduceIndexedName }
    var kkSequenceReduceIndexedOrNullName: InternedString { sequenceLookup.kkSequenceReduceIndexedOrNullName }
    var kkSequencePlusName: InternedString { sequenceLookup.kkSequencePlusName }
    var kkSequencePlusElementName: InternedString { sequenceLookup.kkSequencePlusElementName }
    var kkSequenceMinusName: InternedString { sequenceLookup.kkSequenceMinusName }
    var kkSequenceOfSingleName: InternedString { sequenceLookup.kkSequenceOfSingleName }
    var plusMemberName: InternedString { sequenceLookup.plusMemberName }
    var plusElementName: InternedString { sequenceLookup.plusElementName }
    var minusElementName: InternedString { sequenceLookup.minusElementName }
    var minusMemberName: InternedString { sequenceLookup.minusMemberName }
    var asSequenceName: InternedString { sequenceLookup.asSequenceName }
    var toListName: InternedString { sequenceLookup.toListName }
    var constrainOnceName: InternedString { sequenceLookup.constrainOnceName }
    var toCollectionName: InternedString { sequenceLookup.toCollectionName }
    var toSetName: InternedString { sequenceLookup.toSetName }
    var toMapName: InternedString { sequenceLookup.toMapName }
    var takeName: InternedString { sequenceLookup.takeName }
    var yieldName: InternedString { sequenceLookup.yieldName }
    var yieldAllName: InternedString { sequenceLookup.yieldAllName }
    var kkSequenceTakeName: InternedString { sequenceLookup.kkSequenceTakeName }
    var kkSequenceDropName: InternedString { sequenceLookup.kkSequenceDropName }
    var kkSequenceTakeWhileName: InternedString { sequenceLookup.kkSequenceTakeWhileName }
    var kkSequenceDropWhileName: InternedString { sequenceLookup.kkSequenceDropWhileName }
    var kkSequenceFirstName: InternedString { sequenceLookup.kkSequenceFirstName }
    var kkSequenceFirstOrNullName: InternedString { sequenceLookup.kkSequenceFirstOrNullName }
    var kkSequenceLastName: InternedString { sequenceLookup.kkSequenceLastName }
    var kkSequenceLastOrNullName: InternedString { sequenceLookup.kkSequenceLastOrNullName }
    var kkSequenceCountName: InternedString { sequenceLookup.kkSequenceCountName }

    var emptyArrayName: InternedString { arrayLookup.emptyArrayName }
    var kkEmptyArrayName: InternedString { arrayLookup.kkEmptyArrayName }
    var kkArraySizeName: InternedString { arrayLookup.kkArraySizeName }
    var kkArrayNewName: InternedString { arrayLookup.kkArrayNewName }
    var kkArraySetName: InternedString { arrayLookup.kkArraySetName }
    var kkArrayToListName: InternedString { arrayLookup.kkArrayToListName }
    var kkArrayCopyOfName: InternedString { arrayLookup.kkArrayCopyOfName }
    var kkListAsSequenceName: InternedString { arrayLookup.kkListAsSequenceName }
    var kkArrayAsSequenceName: InternedString { arrayLookup.kkArrayAsSequenceName }
    var kkArrayOfName: InternedString { arrayLookup.kkArrayOfName }
    var arrayOfFactoryNames: Set<InternedString> { arrayLookup.arrayOfFactoryNames }

    var kkRangeIteratorName: InternedString { rangeLookup.kkRangeIteratorName }
    var kkRangeHasNextName: InternedString { rangeLookup.kkRangeHasNextName }
    var kkRangeNextName: InternedString { rangeLookup.kkRangeNextName }
    var kkOpRangeToName: InternedString { rangeLookup.kkOpRangeToName }
    var kkOpRangeUntilName: InternedString { rangeLookup.kkOpRangeUntilName }
    var kkOpULongRangeUntilName: InternedString { rangeLookup.kkOpULongRangeUntilName }
    var kkOpDownToName: InternedString { rangeLookup.kkOpDownToName }
    var kkOpStepName: InternedString { rangeLookup.kkOpStepName }
    var kkRangeFirstName: InternedString { rangeLookup.kkRangeFirstName }
    var kkRangeLastName: InternedString { rangeLookup.kkRangeLastName }
    var kkRangeEndExclusiveName: InternedString { rangeLookup.kkRangeEndExclusiveName }
    var kkRangeCountName: InternedString { rangeLookup.kkRangeCountName }
    var kkRangeToListName: InternedString { rangeLookup.kkRangeToListName }
    var kkRangeForEachName: InternedString { rangeLookup.kkRangeForEachName }
    var kkRangeMapName: InternedString { rangeLookup.kkRangeMapName }
    var kkRangeMapIndexedName: InternedString { rangeLookup.kkRangeMapIndexedName }
    var kkRangeMapNotNullName: InternedString { rangeLookup.kkRangeMapNotNullName }
    var kkRangeFilterName: InternedString { rangeLookup.kkRangeFilterName }
    var kkRangeFilterIndexedName: InternedString { rangeLookup.kkRangeFilterIndexedName }
    var kkRangeFilterNotName: InternedString { rangeLookup.kkRangeFilterNotName }
    var kkRangeReduceName: InternedString { rangeLookup.kkRangeReduceName }
    var kkRangeReduceIndexedName: InternedString { rangeLookup.kkRangeReduceIndexedName }
    var kkRangeFoldName: InternedString { rangeLookup.kkRangeFoldName }
    var kkRangeFoldIndexedName: InternedString { rangeLookup.kkRangeFoldIndexedName }
    var kkRangeFindName: InternedString { rangeLookup.kkRangeFindName }
    var kkRangeFindLastName: InternedString { rangeLookup.kkRangeFindLastName }
    var kkRangeFirstPredicateName: InternedString { rangeLookup.kkRangeFirstPredicateName }
    var kkRangeFirstOrNullPredicateName: InternedString { rangeLookup.kkRangeFirstOrNullPredicateName }
    var kkRangeLastPredicateName: InternedString { rangeLookup.kkRangeLastPredicateName }
    var kkRangeLastOrNullPredicateName: InternedString { rangeLookup.kkRangeLastOrNullPredicateName }
    var kkRangeAnyName: InternedString { rangeLookup.kkRangeAnyName }
    var kkRangeAllName: InternedString { rangeLookup.kkRangeAllName }
    var kkRangeNoneName: InternedString { rangeLookup.kkRangeNoneName }
    var kkRangeChunkedName: InternedString { rangeLookup.kkRangeChunkedName }
    var kkRangeWindowedName: InternedString { rangeLookup.kkRangeWindowedName }
    var kkRangeStepName: InternedString { rangeLookup.kkRangeStepName }
    var kkRangeReversedName: InternedString { rangeLookup.kkRangeReversedName }
    var kkRangeIsEmptyName: InternedString { rangeLookup.kkRangeIsEmptyName }
    var kkRangeSumName: InternedString { rangeLookup.kkRangeSumName }
    var kkRangeTakeName: InternedString { rangeLookup.kkRangeTakeName }
    var kkRangeDropName: InternedString { rangeLookup.kkRangeDropName }
    var kkRangeAverageName: InternedString { rangeLookup.kkRangeAverageName }
    var kkRangeSortedName: InternedString { rangeLookup.kkRangeSortedName }
    var kkBoxCharName: InternedString { rangeLookup.kkBoxCharName }
    var kkCharRangeToListName: InternedString { rangeLookup.kkCharRangeToListName }
    var kkCharRangeForEachName: InternedString { rangeLookup.kkCharRangeForEachName }
    var kkULongRangeStepName: InternedString { rangeLookup.kkULongRangeStepName }
    var kkULongRangeIteratorName: InternedString { rangeLookup.kkULongRangeIteratorName }
    var kkULongRangeHasNextName: InternedString { rangeLookup.kkULongRangeHasNextName }
    var kkULongRangeNextName: InternedString { rangeLookup.kkULongRangeNextName }

    var kkStringSplitName: InternedString { stringLookup.kkStringSplitName }
    var stringProducingCallees: Set<InternedString> { stringLookup.stringProducingCallees }

    var kkBufferedReaderForEachLineName: InternedString { fileIOLookup.kkBufferedReaderForEachLineName }
    var kkBufferedReaderUseLinesName: InternedString { fileIOLookup.kkBufferedReaderUseLinesName }

    var sumName: InternedString { commonLookup.sumName }
    var sizeName: InternedString { commonLookup.sizeName }
    var getName: InternedString { commonLookup.getName }
    var containsName: InternedString { commonLookup.containsName }
    var isEmptyName: InternedString { commonLookup.isEmptyName }
    var countName: InternedString { commonLookup.countName }
    var addName: InternedString { commonLookup.addName }
    var removeName: InternedString { commonLookup.removeName }
    var firstName: InternedString { commonLookup.firstName }
    var lastName: InternedString { commonLookup.lastName }
    var startName: InternedString { commonLookup.startName }
    var endInclusiveName: InternedString { commonLookup.endInclusiveName }
    var endExclusiveName: InternedString { commonLookup.endExclusiveName }
    var stepName: InternedString { commonLookup.stepName }
    var iteratorName: InternedString { commonLookup.iteratorName }
    var mapName: InternedString { commonLookup.mapName }
    var filterName: InternedString { commonLookup.filterName }
    var filterNotName: InternedString { commonLookup.filterNotName }
    var mapNotNullName: InternedString { commonLookup.mapNotNullName }
    var requireNoNullsName: InternedString { commonLookup.requireNoNullsName }
    var mapToName: InternedString { commonLookup.mapToName }
    var flatMapToName: InternedString { commonLookup.flatMapToName }
    var mapNotNullToName: InternedString { commonLookup.mapNotNullToName }
    var mapIndexedToName: InternedString { commonLookup.mapIndexedToName }
    var mapIndexedNotNullToName: InternedString { commonLookup.mapIndexedNotNullToName }
    var flatMapIndexedToName: InternedString { commonLookup.flatMapIndexedToName }
    var forEachName: InternedString { commonLookup.forEachName }
    var flatMapName: InternedString { commonLookup.flatMapName }
    var flatMapIndexedName: InternedString { commonLookup.flatMapIndexedName }
    var anyName: InternedString { commonLookup.anyName }
    var noneName: InternedString { commonLookup.noneName }
    var allName: InternedString { commonLookup.allName }
    var foldName: InternedString { commonLookup.foldName }
    var reduceName: InternedString { commonLookup.reduceName }
    var scanName: InternedString { commonLookup.scanName }
    var runningFoldName: InternedString { commonLookup.runningFoldName }
    var groupByName: InternedString { commonLookup.groupByName }
    var findName: InternedString { commonLookup.findName }
    var findLastName: InternedString { commonLookup.findLastName }
    var associateByName: InternedString { commonLookup.associateByName }
    var associateWithName: InternedString { commonLookup.associateWithName }
    var associateName: InternedString { commonLookup.associateName }
    var associateToName: InternedString { commonLookup.associateToName }
    var associateByToName: InternedString { commonLookup.associateByToName }
    var associateWithToName: InternedString { commonLookup.associateWithToName }
    var groupByToName: InternedString { commonLookup.groupByToName }
    var mapValuesName: InternedString { commonLookup.mapValuesName }
    var mapKeysName: InternedString { commonLookup.mapKeysName }
    var filterKeysName: InternedString { commonLookup.filterKeysName }
    var filterValuesName: InternedString { commonLookup.filterValuesName }
    var zipName: InternedString { commonLookup.zipName }
    var zipWithNextName: InternedString { commonLookup.zipWithNextName }
    var unzipName: InternedString { commonLookup.unzipName }
    var onEachName: InternedString { commonLookup.onEachName }
    var onEachIndexedName: InternedString { commonLookup.onEachIndexedName }
    var mapIndexedName: InternedString { commonLookup.mapIndexedName }
    var mapIndexedNotNullName: InternedString { commonLookup.mapIndexedNotNullName }
    var foldIndexedName: InternedString { commonLookup.foldIndexedName }
    var reduceIndexedName: InternedString { commonLookup.reduceIndexedName }
    var filterIndexedName: InternedString { commonLookup.filterIndexedName }
    var maxName: InternedString { commonLookup.maxName }
    var maxOrNullName: InternedString { commonLookup.maxOrNullName }
    var minOrNullName: InternedString { commonLookup.minOrNullName }
    var dropName: InternedString { commonLookup.dropName }
    var reversedName: InternedString { commonLookup.reversedName }
    var asReversedName: InternedString { commonLookup.asReversedName }
    var sortedName: InternedString { commonLookup.sortedName }
    var averageName: InternedString { commonLookup.averageName }
    var distinctName: InternedString { commonLookup.distinctName }
    var shuffledName: InternedString { commonLookup.shuffledName }
    var flattenName: InternedString { commonLookup.flattenName }
    var chunkedName: InternedString { commonLookup.chunkedName }
    var windowedName: InternedString { commonLookup.windowedName }
    var partitionName: InternedString { commonLookup.partitionName }
    var takeWhileName: InternedString { commonLookup.takeWhileName }
    var dropWhileName: InternedString { commonLookup.dropWhileName }
    var takeLastWhileName: InternedString { commonLookup.takeLastWhileName }
    var dropLastWhileName: InternedString { commonLookup.dropLastWhileName }
    var firstOrNullName: InternedString { commonLookup.firstOrNullName }
    var lastOrNullName: InternedString { commonLookup.lastOrNullName }
    var emptyListFQName: [InternedString] { commonLookup.emptyListFQName }
    var emptyArrayFQName: [InternedString] { commonLookup.emptyArrayFQName }
    var emptySetFQName: [InternedString] { commonLookup.emptySetFQName }
    var emptyMapFQName: [InternedString] { commonLookup.emptyMapFQName }
    var listOfFQName: [InternedString] { commonLookup.listOfFQName }
    var setOfFQName: [InternedString] { commonLookup.setOfFQName }
    var setOfNotNullFQName: [InternedString] { commonLookup.setOfNotNullFQName }
    var mapOfFQName: [InternedString] { commonLookup.mapOfFQName }
    var mutableListOfFQName: [InternedString] { commonLookup.mutableListOfFQName }
    var arrayListOfFQName: [InternedString] { commonLookup.arrayListOfFQName }
    var mutableSetOfFQName: [InternedString] { commonLookup.mutableSetOfFQName }
    var linkedSetOfFQName: [InternedString] { commonLookup.linkedSetOfFQName }
    var hashSetOfFQName: [InternedString] { commonLookup.hashSetOfFQName }
    var mutableMapOfFQName: [InternedString] { commonLookup.mutableMapOfFQName }
    var hashMapOfFQName: [InternedString] { commonLookup.hashMapOfFQName }
    var linkedMapOfFQName: [InternedString] { commonLookup.linkedMapOfFQName }
    var listOfNotNullFQName: [InternedString] { commonLookup.listOfNotNullFQName }
    var kotlinName: InternedString { commonLookup.kotlinName }
    var initName: InternedString { commonLookup.initName }
    var kkPairFirstName: InternedString { commonLookup.kkPairFirstName }
    var kkPairSecondName: InternedString { commonLookup.kkPairSecondName }

    func collectionHOFRuntimeName(
        ownerKind: StdlibSurfaceOwnerKind,
        callee: InternedString,
        arity: Int
    ) -> InternedString? {
        collectionHOFRuntimeNames[CollectionHOFRuntimeKey(ownerKind: ownerKind, memberName: callee, arity: arity)]
    }
}

// swiftformat:enable redundantMemberwiseInit

private struct CollectionHOFRuntimeKey: Hashable {
    let ownerKind: StdlibSurfaceOwnerKind
    let memberName: InternedString
    let arity: Int
}
