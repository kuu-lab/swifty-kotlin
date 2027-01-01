import Testing
@testable import Runtime

@Suite(.serialized, .runtimeIsolation(.gcAndMetadata))
struct RuntimeArrayDequeCollectionTests {
    private func makeDeque(_ values: [Int]) -> Int {
        let raw = __kk_arraydeque_new()
        for value in values {
            _ = __kk_arraydeque_addLast(raw, value)
        }
        return raw
    }

    @Test
    func capacityConstructorRejectsNegativeCapacity() throws {
        var thrown = 0
        let raw = __kk_arraydeque_new_with_capacity(4, &thrown)
        #expect(thrown == 0)
        #expect(raw != 0)
        #expect(__kk_arraydeque_size(raw) == 0)

        var negativeThrown = 0
        let negative = __kk_arraydeque_new_with_capacity(-1, &negativeThrown)
        #expect(negative == 0)
        let pointer = try #require(UnsafeMutableRawPointer(bitPattern: negativeThrown))
        let exception = try #require(tryCast(pointer, to: RuntimeThrowableBox.self))
        #expect(exception.exceptionFQName == "kotlin.IllegalArgumentException")
    }

    @Test
    func nominalIdentityAndIterableDispatch() throws {
        let raw = makeDeque([1, 2])
        #expect(runtimeObjectTypeID(rawValue: raw) == arrayDequeRuntimeTypeID)
        for name in ["ArrayDeque", "AbstractMutableList", "MutableList", "List", "MutableCollection", "Collection", "Iterable"] {
            let id = runtimeStableNominalTypeID(fqName: "kotlin.collections.\(name)")
            #expect(kk_op_is(raw, Int(6 | (id << 9))) == 1)
        }
        let setID = runtimeStableNominalTypeID(fqName: "kotlin.collections.Set")
        #expect(kk_op_is(raw, Int(6 | (setID << 9))) == 0)
        let iterableID = runtimeStableNominalTypeID(fqName: "kotlin.collections.Iterable")
        let pointer = kk_itable_lookup_dynamic(raw, Int(iterableID), 0)
        try #require(pointer != 0)
        let iterator = unsafeBitCast(pointer, to: (@convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int).self)
        var thrown = 0
        let iter = iterator(raw, &thrown)
        #expect(thrown == 0)
        #expect(kk_list_iterator_next(iter, &thrown) == 1)
        #expect(kk_list_iterator_next(iter, &thrown) == 2)
        #expect(thrown == 0)
        #expect(kk_list_iterator_hasNext(iter) == 0)
    }

    @Test
    func wrappedDequeGrowthPreservesOrderAndModificationCount() {
        func fullWrappedDeque() -> RuntimeArrayDequeBox {
            let box = RuntimeArrayDequeBox(capacity: 1)
            for value in 0..<8 {
                box.pushLast(RuntimeValue(raw: value))
            }
            for expected in 0..<3 {
                #expect(box.popFirst()?.legacyRawValue == expected)
            }
            for value in 8..<11 {
                box.pushLast(RuntimeValue(raw: value))
            }
            #expect(box.count == 8)
            #expect(box.values.map(\.legacyRawValue) == Array(3..<11))
            return box
        }

        let back = fullWrappedDeque()
        let beforeBackGrowth = back.modCount
        back.pushLast(RuntimeValue(raw: 11))
        #expect(back.count == 9)
        #expect(back.values.map(\.legacyRawValue) == Array(3..<12))
        #expect(back.modCount == beforeBackGrowth + 1)

        let front = fullWrappedDeque()
        let beforeFrontGrowth = front.modCount
        front.pushFirst(RuntimeValue(raw: 2))
        #expect(front.count == 9)
        #expect(front.values.map(\.legacyRawValue) == Array(2..<11))
        #expect(front.modCount == beforeFrontGrowth + 1)

        let beforeReplacement = front.modCount
        front.values = Array(20..<29).map { RuntimeValue(raw: $0) }
        #expect(front.values.map(\.legacyRawValue) == Array(20..<29))
        #expect(front.modCount == beforeReplacement)
        front.values = []
        #expect(front.count == 0)
        #expect(front.values.isEmpty)
        #expect(front.modCount == beforeReplacement + 1)
        front.pushFirst(RuntimeValue(raw: 42))
        #expect(front.values.map(\.legacyRawValue) == [42])
        #expect(front.modCount == beforeReplacement + 2)
    }

    @Test
    func listViewsShareRingStorageAndMutationCounter() throws {
        let raw = makeDeque(Array(0..<12))
        for _ in 0..<9 {
            _ = __kk_arraydeque_removeFirst(raw)
        }
        for value in 100..<112 {
            _ = __kk_arraydeque_addLast(raw, value)
        }
        let list = try #require(runtimeListBox(from: raw))
        #expect(list.elements == [9, 10, 11] + Array(100..<112))
        var thrown = 0
        let sub = kk_list_subList(raw, 1, 3, &thrown)
        #expect(thrown == 0)
        #expect(kk_mutable_list_set(sub, 0, 40, &thrown) == 10)
        #expect(__kk_arraydeque_get(raw, 1) == 40)
        _ = kk_mutable_list_add(sub, 50, &thrown)
        #expect(thrown == 0)
        #expect(list.elements == [9, 40, 11, 50] + Array(100..<112))
        #expect(__kk_arraydeque_size(raw) == 16)
        _ = __kk_arraydeque_addFirst(raw, 7)
        #expect(list[0] == 7)
        #expect(list.count == 17)
    }

    @Test
    func iteratorsSeeReplacementsAndDetectDequeStructuralChanges() {
        let raw = makeDeque([1, 2, 3])
        let iter = kk_list_iterator(raw)
        var thrown = 0
        _ = kk_mutable_list_set(raw, 0, 7, &thrown)
        #expect(kk_list_iterator_next(iter, &thrown) == 7)
        #expect(thrown == 0)
        _ = runtimeListIteratorRemove(iter, &thrown)
        #expect(runtimeListBox(from: raw)?.elements == [2, 3])
        #expect(kk_list_iterator_next(iter, &thrown) == 2)
        #expect(thrown == 0)
        _ = __kk_arraydeque_addLast(raw, 4)
        _ = kk_list_iterator_next(iter, &thrown)
        #expect(thrown != 0)
    }

    @Test
    func dequeEqualityHashAndRenderingMatchLists() {
        let raw = makeDeque([1, 2, 3])
        let list = registerRuntimeObject(RuntimeListBox(elements: [1, 2, 3]))
        #expect(runtimeValuesEqual(raw, list))
        #expect(runtimeValuesEqual(list, raw))
        #expect(runtimeValueHash(raw) == runtimeValueHash(list))
        #expect(RuntimeElementKey(value: raw) == RuntimeElementKey(value: list))
        #expect(runtimeElementToString(raw) == "[1, 2, 3]")
    }

    @Test
    func subListValidityTracksDequeStructuralChanges() throws {
        let raw = makeDeque([1, 2, 3])
        var thrown = 0
        let subRaw = kk_list_subList(raw, 0, 2, &thrown)
        let sub = try #require(runtimeListBox(from: subRaw))
        #expect(sub.isValidView)
        _ = kk_mutable_list_set(raw, 0, 9, &thrown)
        #expect(thrown == 0)
        #expect(sub.isValidView)
        #expect(sub.elements == [9, 2])
        _ = kk_mutable_list_add(subRaw, 4, &thrown)
        #expect(thrown == 0)
        #expect(sub.isValidView)
        #expect(sub.elements == [9, 2, 4])
        _ = __kk_arraydeque_addLast(raw, 5)
        #expect(!sub.isValidView)
        _ = kk_list_check_modification(subRaw, &thrown)
        let pointer = try #require(UnsafeMutableRawPointer(bitPattern: thrown))
        let exception = try #require(tryCast(pointer, to: RuntimeThrowableBox.self))
        #expect(exception.exceptionFQName == "kotlin.ConcurrentModificationException")
    }

    @Test
    func subListRejectsReversedRangesWithIllegalArgumentException() throws {
        let raw = makeDeque([1, 2, 3])
        var thrown = 0
        #expect(kk_list_subList(raw, 2, 1, &thrown) == 0)
        let pointer = try #require(UnsafeMutableRawPointer(bitPattern: thrown))
        let exception = try #require(tryCast(pointer, to: RuntimeThrowableBox.self))
        #expect(exception.exceptionFQName == "kotlin.IllegalArgumentException")
    }
}

#if canImport(Testing)
import Testing
@testable import Runtime

@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeCollectionBuildersKSP950Tests {
    @Test
    func nullaryFactoriesKeepEmptyIdentityAndFreshArrayStorage() {
        let list = kk_emptyList()
        let set = kk_emptySet()
        let map = kk_emptyMap()
        #expect(list == kk_emptyList())
        #expect(set == kk_emptySet())
        #expect(map == kk_emptyMap())
        #expect(kk_list_size(list) == 0)
        #expect(kk_set_size(set) == 0)
        #expect(kk_map_size(map) == 0)

        let firstArray = kk_empty_array()
        let secondArray = kk_empty_array()
        #expect(firstArray != secondArray)
        #expect(kk_array_size(firstArray) == 0)
        #expect(kk_array_size(secondArray) == 0)
    }

    @Test
    func testListRemoveChecksFreezeBeforeElementLookup_emptyList() throws {
        let list = __kk_builder_list_new(0)
        _ = __kk_builder_list_freeze(list)
        for element in [1, 2] {
            var thrown = 0
            #expect(kk_unbox_bool(kk_mutable_list_remove_dispatch(list, element, &thrown)) == 0)
            let throwable = try #require(runtimeThrowableBox(from: thrown))
            #expect(runtimeThrowableBoxHasExactType(throwable, RuntimeUnsupportedOperationExceptionBox.self))
            #expect(kk_list_size(list) == 0)
        }
    }

    @Test
    func testListRemoveChecksFreezeBeforeElementLookup_populatedList() throws {
        let list = __kk_builder_list_new(0)
        _ = kk_mutable_list_add(list, 1, nil)
        _ = __kk_builder_list_freeze(list)
        for element in [1, 2] {
            var thrown = 0
            #expect(kk_unbox_bool(kk_mutable_list_remove_dispatch(list, element, &thrown)) == 0)
            let throwable = try #require(runtimeThrowableBox(from: thrown))
            #expect(runtimeThrowableBoxHasExactType(throwable, RuntimeUnsupportedOperationExceptionBox.self))
            #expect(kk_list_size(list) == 1)
        }
    }

    @Test
    func testMutableListRemoveClearsThrownAndRemovesOnlyFirstMatch() {
        let list = __kk_builder_list_new(0)
        _ = kk_mutable_list_add(list, 1, nil)
        _ = kk_mutable_list_add(list, 1, nil)
        var thrown = 123
        #expect(kk_unbox_bool(kk_mutable_list_remove_dispatch(list, 2, &thrown)) == 0)
        #expect(thrown == 0)
        #expect(kk_list_size(list) == 2)
        thrown = 123
        #expect(kk_unbox_bool(kk_mutable_list_remove_dispatch(list, 1, &thrown)) == 1)
        #expect(thrown == 0)
        #expect(kk_list_size(list) == 1)
        #expect(kk_unbox_bool(kk_mutable_list_remove(list, 1)) == 1)
        #expect(kk_list_size(list) == 0)
    }

    @Test
    func testBuilderCapacityFactoriesReturnFreshReadOnlyCollections() throws {
        let list = __kk_builder_list_new(4)
        let secondList = __kk_builder_list_new(4)
        #expect(list != secondList)
        let listTypeID = try #require(runtimeObjectTypeID(rawValue: list))
        for name in ["MutableList", "List", "MutableCollection", "Collection", "RandomAccess"] {
            #expect(runtimeIsAssignable(
                sourceTypeID: listTypeID,
                targetTypeID: runtimeStableNominalTypeID(fqName: "kotlin.collections.\(name)")
            ))
        }
        #expect(!runtimeIsAssignable(sourceTypeID: listTypeID, targetTypeID: arrayListRuntimeTypeID))

        _ = kk_mutable_list_add(list, 1, nil)
        _ = __kk_builder_list_freeze(list)
        #expect(runtimeObjectTypeID(rawValue: list) == listTypeID)
        var listThrown = 0
        _ = kk_mutable_list_add(list, 2, &listThrown)
        #expect(listThrown != 0)
        #expect(kk_list_size(list) == 1)

        let set = __kk_builder_set_new(4)
        let setTypeID = try #require(runtimeObjectTypeID(rawValue: set))
        #expect(runtimeIsAssignable(
            sourceTypeID: setTypeID,
            targetTypeID: runtimeStableNominalTypeID(fqName: "kotlin.collections.MutableSet")
        ))
        _ = kk_mutable_set_add(set, 1, nil)
        _ = __kk_builder_set_freeze(set)
        #expect(runtimeObjectTypeID(rawValue: set) == setTypeID)
        var setThrown = 0
        _ = kk_mutable_set_add(set, 2, &setThrown)
        #expect(setThrown != 0)
        #expect(kk_collection_size(set) == 1)

        let map = __kk_builder_map_new(4)
        _ = kk_mutable_map_put(map, 1, 10, nil)
        _ = __kk_builder_map_freeze(map)
        var mapThrown = 0
        _ = kk_mutable_map_put(map, 2, 20, &mapThrown)
        #expect(mapThrown != 0)
        #expect(kk_map_size(map) == 1)

        var removeThrown = 0
        _ = kk_mutable_map_remove(map, 1, &removeThrown)
        #expect(removeThrown != 0)
        #expect(kk_map_size(map) == 1)

        var clearThrown = 0
        _ = kk_mutable_map_clear(map, &clearThrown)
        #expect(clearThrown != 0)
        #expect(kk_map_size(map) == 1)

        var setThrownAfterFreeze = 0
        _ = kk_mutable_set_remove(set, 1, &setThrownAfterFreeze)
        #expect(setThrownAfterFreeze != 0)
        #expect(kk_collection_size(set) == 1)

        var setClearThrown = 0
        _ = kk_mutable_set_clear(set, &setClearThrown)
        #expect(setClearThrown != 0)
        #expect(kk_collection_size(set) == 1)
    }

    @Test
    func testMapFactoryCountPreservesTagsFreezeAndDuplicateOrder() throws {
        func array(_ words: [Int]) -> Int {
            let box = RuntimeArrayBox(length: words.count)
            box.elements = words
            return registerRuntimeObject(box)
        }
        let keys = array([1, 2, 1])
        let values = array([10, 20, 30])
        let emptyArray = array([])
        #expect(kk_map_of(0, 0, 0) == kk_emptyMap())
        #expect(kk_map_of(keys, values, 0) == kk_emptyMap())

        for raw in [kk_map_of(0, 0, 1), kk_map_of(emptyArray, values, 1)] {
            let map = try #require(runtimeMapBox(from: raw))
            #expect(runtimeObjectTypeID(rawValue: raw) == mapRuntimeTypeID)
            #expect(map.isEffectivelyReadOnly && map.count == 0)
        }
        let singleRaw = kk_map_of(keys, values, 1)
        let single = try #require(runtimeMapBox(from: singleRaw))
        #expect(runtimeObjectTypeID(rawValue: singleRaw) == mapRuntimeTypeID)
        #expect(single.isEffectivelyReadOnly)
        #expect(single.keys == [1] && single.values == [10])

        let negativeRaw = kk_map_of(keys, values, -1)
        let negative = try #require(runtimeMapBox(from: negativeRaw))
        #expect(runtimeObjectTypeID(rawValue: negativeRaw) == linkedHashMapRuntimeTypeID)
        #expect(!negative.isEffectivelyReadOnly && negative.count == 0)

        let multipleRaw = kk_map_of(keys, values, 3)
        let multiple = try #require(runtimeMapBox(from: multipleRaw))
        #expect(runtimeObjectTypeID(rawValue: multipleRaw) == linkedHashMapRuntimeTypeID)
        #expect(!multiple.isEffectivelyReadOnly)
        #expect(multiple.keys == [1, 2] && multiple.values == [30, 20])
        var thrown = -1
        _ = kk_mutable_map_put(multipleRaw, 3, 40, &thrown)
        #expect(thrown == 0 && multiple.keys == [1, 2, 3] && multiple.values == [30, 20, 40])

        let oneValue = array([10])
        for raw in [kk_map_of(keys, oneValue, 3), kk_hash_map_of(keys, oneValue, 3),
                    kk_linked_hash_map_of(keys, oneValue, 3)] {
            let map = try #require(runtimeMapBox(from: raw))
            #expect(map.keys == [1] && map.values == [10])
            #expect(!map.isEffectivelyReadOnly)
        }
        for raw in [kk_hash_map_of(emptyArray, values, 3), kk_linked_hash_map_of(keys, emptyArray, 3)] {
            #expect(try #require(runtimeMapBox(from: raw)).count == 0)
        }
    }

    @Test
    func testMapOfUsesReadOnlyMapTagAndRejectsMutation() {
        let keys = kk_array_new(1)
        let values = kk_array_new(1)
        var thrown = 0
        _ = kk_array_set(keys, 0, 1, &thrown)
        _ = kk_array_set(values, 0, 10, &thrown)
        let map = kk_map_of(keys, values, 1)

        #expect(runtimeObjectTypeID(rawValue: map) == mapRuntimeTypeID)
        #expect(runtimeObjectTypeID(rawValue: map) != mutableMapRuntimeTypeID)

        var putThrown = 0
        _ = kk_mutable_map_put(map, 2, 20, &putThrown)
        #expect(putThrown != 0)
        #expect(kk_map_size(map) == 1)

        var removeThrown = 0
        _ = kk_mutable_map_remove(map, 1, &removeThrown)
        #expect(removeThrown != 0)
        #expect(kk_map_size(map) == 1)

        let empty = kk_emptyMap()
        #expect(runtimeObjectTypeID(rawValue: empty) == mapRuntimeTypeID)
        var emptyClearThrown = 0
        _ = kk_mutable_map_clear(empty, &emptyClearThrown)
        #expect(emptyClearThrown != 0)

        let mutable = kk_linked_hash_map_of(0, 0, 0)
        #expect(runtimeObjectTypeID(rawValue: mutable) == linkedHashMapRuntimeTypeID)
        var mutableThrown = 0
        _ = kk_mutable_map_put(mutable, 1, 10, &mutableThrown)
        #expect(mutableThrown == 0)
        #expect(kk_map_size(mutable) == 1)
    }
}
#endif
