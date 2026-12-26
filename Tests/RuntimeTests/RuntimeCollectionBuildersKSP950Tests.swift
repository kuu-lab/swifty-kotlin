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
