@testable import Runtime
import Testing

@Suite(.runtimeIsolation(.gcAndMetadata))
struct RuntimeIdentityHashMapTests {
    @Test
    func referenceKeysAndLiveViewsDoNotUseStructuralEquality() throws {
        // Equal runtime strings independently pin the native indexing policy;
        // the end-to-end Kotlin fixture uses equal nominal source objects.
        let a = registerRuntimeObject(RuntimeStringBox("key"))
        let b = registerRuntimeObject(RuntimeStringBox("key"))
        let v = registerRuntimeObject(RuntimeStringBox("value"))
        let equalV = registerRuntimeObject(RuntimeStringBox("value"))
        #expect(runtimeValuesEqual(a, b) && a != b)
        let raw = kk_object_new(0, Int(runtimeStableNominalTypeID(fqName: "java.util.IdentityHashMap")))
        _ = kk_identity_hash_map_init(raw)
        let map = try #require(runtimeMapBox(from: raw))
        var thrown = 0
        #expect(kk_mutable_map_put(raw, a, v, &thrown) == runtimeNullSentinelInt)
        #expect(kk_map_get(raw, b) == runtimeNullSentinelInt)
        #expect(kk_mutable_map_put(raw, b, equalV, &thrown) == runtimeNullSentinelInt)
        #expect(map.count == 2 && thrown == 0)
        #expect(kk_mutable_map_put(raw, a, equalV, &thrown) == v)
        #expect(kk_map_get(raw, a) == equalV)
        let keys = try #require(runtimeSetBox(from: kk_map_keys(raw)))
        let values = kk_map_values(raw)
        #expect(keys.contains(rawValue: a) && keys.contains(rawValue: b))
        #expect(kk_op_contains(values, v) == 0)
        #expect(kk_op_contains(values, equalV) == 1)
        #expect(kk_unbox_bool(kk_mutable_collection_remove_throwing(values, v, &thrown)) == 0)
        #expect(keys.remove(rawValue: b) && map.count == 1)
        #expect(kk_unbox_bool(kk_mutable_collection_remove_throwing(values, equalV, &thrown)) == 1)
        #expect(map.isEmpty && keys.isEmpty && thrown == 0)

        let ordinary = RuntimeMapBox(keys: [], values: [])
        ordinary.put(key: a, value: v)
        #expect(ordinary.put(key: b, value: equalV) == v)
        #expect(ordinary.count == 1)
    }
}

@testable import Runtime
import Testing

@Suite(.runtimeIsolation(.gcAndMetadata))
struct RuntimeHashMapSubclassTests {
    @Test(arguments: ["kotlin.collections.HashMap", "kotlin.collections.LinkedHashMap"])
    func subclassUsesPersistentMapStorage(parentName: String) throws {
        let parentID = runtimeStableNominalTypeID(fqName: parentName)
        let childID = runtimeStableNominalTypeID(fqName: "test.KUU1941." + parentName)
        // Metadata isolation clears built-in edges; mirror the hierarchy
        // registered by compiled Kotlin modules for LinkedHashMap.
        if parentID != hashMapRuntimeTypeID {
            runtimeRegisterTypeEdge(childTypeID: parentID, parentTypeID: hashMapRuntimeTypeID)
        }
        runtimeRegisterTypeEdge(childTypeID: childID, parentTypeID: parentID)
        let raw = kk_object_new(1, Int(childID))
        _ = kk_array_set(raw, 0, 42, nil)

        let storage = kk_hash_map_storage(raw)
        let backing = try #require(runtimeMapBox(from: storage))
        #expect(storage != raw)
        #expect(kk_object_type_id(raw) == Int(childID))
        #expect(kk_hash_map_storage(raw) == storage)
        #expect(kk_hash_map_storage(storage) == storage)
        #expect(runtimeMapBox(from: raw) == nil)
        #expect(!backing.sorted)
        #expect(runtimeMapBox(from: storage) === backing)
        var thrown = 0
        #expect(kk_mutable_map_put(storage, 7, 9, &thrown) == runtimeNullSentinelInt)
        #expect(thrown == 0)
        #expect(kk_map_get(storage, 7) == 9)
        #expect(kk_map_size(storage) == 1)
        #expect(kk_mutable_map_put(storage, 7, 11, &thrown) == 9)
        #expect(kk_map_get(storage, 7) == 11)
        #expect(kk_array_get(raw, 0, nil) == 42)

        let separate = kk_object_new(0, Int(childID))
        let separateStorage = kk_hash_map_storage(separate)
        #expect(kk_map_size(separateStorage) == 0)
        #expect(runtimeMapBox(from: separateStorage) !== backing)
        #expect(kk_mutable_map_remove(storage, 7, &thrown) == 11)
        #expect(thrown == 0)
        #expect(kk_map_size(storage) == 0)
    }

    @Test
    func freezeTraversesSubclassFieldsAndMapStorage() throws {
        let childID = runtimeStableNominalTypeID(fqName: "test.KUU1941.FrozenMap")
        runtimeRegisterTypeEdge(childTypeID: childID, parentTypeID: hashMapRuntimeTypeID)
        let raw = kk_object_new(1, Int(childID))
        let field = kk_object_new(0, 0)
        let key = registerRuntimeObject(RuntimeStringBox("key"))
        let value = kk_object_new(0, 0)
        let storage = kk_hash_map_storage(raw)
        _ = kk_array_set(raw, 0, field, nil)
        var thrown = 0
        _ = kk_mutable_map_put(storage, key, value, &thrown)
        _ = kk_mutable_map_put(storage, raw, raw, &thrown)
        #expect(thrown == 0)
        _ = runtimeFreezeObject(raw)
        for reference in [raw, storage, field, key, value] {
            #expect(kk_is_frozen(reference) == 1)
        }
    }

    @Test
    func customMutableMapDoesNotAcquireHashMapStorage() {
        let childID = runtimeStableNominalTypeID(fqName: "test.KUU1941.CustomMap")
        runtimeRegisterTypeEdge(childTypeID: childID, parentTypeID: mutableMapRuntimeTypeID)
        let raw = kk_object_new(0, Int(childID))
        #expect(runtimeMapBox(from: raw) == nil)
    }
}
