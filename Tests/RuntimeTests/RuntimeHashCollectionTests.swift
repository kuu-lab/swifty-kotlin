import Foundation
@testable import Runtime
import Testing

@Suite(.runtimeIsolation(.gcOnly))
struct RuntimeHashCollectionTests {
    @Test
    func setVarargFactoriesKeepPrefixNullAndCountSemantics() throws {
        let array = kk_array_new(4)
        _ = kk_array_set(array, 0, 9, nil)
        _ = kk_array_set(array, 1, runtimeNullSentinelInt, nil)
        _ = kk_array_set(array, 2, 9, nil)
        _ = kk_array_set(array, 3, 4, nil)

        #expect(kk_set_of(array, 0) == emptySetSingletonRaw)
        let single = try #require(runtimeSetBox(from: kk_set_of(array, 1)))
        #expect(single.elements == [9])
        #expect(single.isReadOnly)

        let ordinaryRaw = kk_set_of(array, 2)
        let ordinary = try #require(runtimeSetBox(from: ordinaryRaw))
        #expect(ordinary.elements == [9, runtimeNullSentinelInt])
        #expect(!ordinary.isReadOnly)
        #expect(runtimeObjectTypeID(rawValue: ordinaryRaw) == linkedHashSetRuntimeTypeID)

        let hashRaw = kk_hash_set_of(array, 99)
        let hash = try #require(runtimeSetBox(from: hashRaw))
        #expect(hash.elements == [9, runtimeNullSentinelInt, 4])
        #expect(!hash.isReadOnly)
        #expect(runtimeObjectTypeID(rawValue: hashRaw) == hashSetRuntimeTypeID)

        let linkedRaw = kk_linked_hash_set_of(array, 3)
        let linked = try #require(runtimeSetBox(from: linkedRaw))
        #expect(linked.elements == [9, runtimeNullSentinelInt])
        #expect(!linked.isReadOnly)
        #expect(runtimeObjectTypeID(rawValue: linkedRaw) == linkedHashSetRuntimeTypeID)

        let filtered = try #require(runtimeSetBox(from: kk_set_of_not_null(array, 99)))
        #expect(filtered.elements == [9, 4])
        #expect(!filtered.isReadOnly)
        let filteredSingle = try #require(runtimeSetBox(from: kk_set_of_not_null_single(array, 2)))
        #expect(filteredSingle.elements == [9])
        #expect(filteredSingle.isReadOnly)
        #expect(kk_set_of_not_null_single(0, 1) == emptySetSingletonRaw)
        let onlyNull = kk_array_new(1)
        _ = kk_array_set(onlyNull, 0, runtimeNullSentinelInt, nil)
        #expect(kk_set_of_not_null_single(onlyNull, 1) == emptySetSingletonRaw)

        let invalidSingle = try #require(runtimeSetBox(from: kk_set_of(0, 1)))
        #expect(invalidSingle.elements.isEmpty)
        #expect(invalidSingle.isReadOnly)
        let negativeRaw = kk_set_of(array, -1)
        let negative = try #require(runtimeSetBox(from: negativeRaw))
        #expect(negative.elements.isEmpty)
        #expect(!negative.isReadOnly)
        #expect(runtimeObjectTypeID(rawValue: negativeRaw) == linkedHashSetRuntimeTypeID)
        #expect(runtimeSetBox(from: kk_hash_set_of(0, 3))?.elements.isEmpty == true)
        #expect(runtimeSetBox(from: kk_linked_hash_set_of(array, -1))?.elements.isEmpty == true)
        #expect(runtimeSetBox(from: kk_set_of_not_null(array, -1))?.elements.isEmpty == true)
        #expect(kk_set_of_not_null_single(array, -1) == emptySetSingletonRaw)
    }

    @Test
    func runtimeSetIndexUsesKotlinEqualityAndPreservesInsertionOrder() {
        let first = registerRuntimeObject(RuntimeStringBox("same"))
        let equivalent = registerRuntimeObject(RuntimeStringBox("same"))
        let set = RuntimeSetBox(elements: [first])

        #expect(set.contains(rawValue: equivalent))
        #expect(!set.insert(rawValue: equivalent))
        #expect(set.insert(rawValue: 7))
        #expect(set.elements == [first, 7])

        #expect(set.remove(rawValue: equivalent))
        #expect(set.elements == [7])
    }

    @Test
    func boxedNaNPayloadsHaveEqualCollectionKeyHashes() {
        let pairs = [
            (kk_box_float(0x7fc0_0001), kk_box_float(0x7fc0_0002)),
            (kk_box_double_nonnull(0x7ff8_0000_0000_0001), kk_box_double_nonnull(0x7ff8_0000_0000_0002)),
        ]
        for (first, second) in pairs {
            let lhs = RuntimeElementKey(value: first)
            let rhs = RuntimeElementKey(value: second)
            #expect(lhs == rhs)
            #expect(lhs.hashValue == rhs.hashValue)
            #expect(!RuntimeSetBox(elements: [first]).insert(rawValue: second))
        }
    }

    @Test
    func runtimeMapIndexUsesKotlinEqualityAndPreservesInsertionOrder() {
        let first = registerRuntimeObject(RuntimeStringBox("same"))
        let equivalent = registerRuntimeObject(RuntimeStringBox("same"))
        let map = RuntimeMapBox(keys: [first], values: [10])

        #expect(map.index(ofRawKey: equivalent) == 0)
        #expect(map.put(key: equivalent, value: 20) == 10)
        #expect(map.keys == [first])
        #expect(map.values == [20])

        #expect(map.put(key: 7, value: 70) == nil)
        #expect(map.keys == [first, 7])
        #expect(map.values == [20, 70])
        #expect(map.remove(key: equivalent) == 20)
        #expect(map.keys == [7])
        #expect(map.values == [70])
    }

    @Test
    func defaultedMapConstructorsPreserveCallbackAndLiveBacking() throws {
        let probe: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { closure, key, _ in
            guard let state = runtimeArrayBox(from: closure) else { return -1 }
            state[0] += 1
            return key + state[1]
        }
        let fn = unsafeBitCast(probe, to: Int.self)
        let state = RuntimeArrayBox(length: 2)
        state[1] = 100
        let closure = registerRuntimeObject(state)
        let constructors: [((Int, Int, Int) -> Int, Int64)] = [
            (kk_map_withDefault, mapRuntimeTypeID),
            (kk_mutable_map_withDefault, mutableMapRuntimeTypeID),
        ]
        for (make, typeID) in constructors {
            let source = RuntimeMapBox(keys: [1], values: [10])
            let sourceRaw = registerRuntimeObject(source)
            for raw in [sourceRaw, 0, runtimeNullSentinelInt] {
                let calls = state[0]
                let defaultedRaw = make(raw, fn, closure)
                let defaulted = try #require(runtimeMapBox(from: defaultedRaw))
                #expect(runtimeObjectTypeID(rawValue: defaultedRaw) == typeID)
                #expect(defaulted.defaultValueFnPtr == fn)
                #expect(defaulted.defaultValueClosureRaw == closure)
                #expect(state[0] == calls)
                #expect(defaulted.keys == (raw == sourceRaw ? [1] : []))
                #expect(defaulted.values == (raw == sourceRaw ? [10] : []))
                #expect(kk_map_has_default(defaultedRaw) == 1)
                var thrown = 99
                #expect(kk_map_implicit_default(defaultedRaw, 7, &thrown) == 107)
                #expect(thrown == 0)
                #expect(state[0] == calls + 1)
                if raw == sourceRaw {
                    _ = source.put(key: 2, value: 20)
                    #expect(defaulted.keys == [1, 2])
                    #expect(defaulted.values == [10, 20])
                    _ = defaulted.put(key: 3, value: 30)
                    #expect(source.keys == [1, 2, 3])
                    #expect(source.values == [10, 20, 30])
                }
            }
            let noDefault = make(0, 0, 0)
            #expect(kk_map_has_default(noDefault) == 0)
        }
    }

    @Test
    func runtimeMapKeysViewIsLiveAndWritesThroughOnRemoval() throws {
        let mapRaw = registerRuntimeObject(RuntimeMapBox(keys: [1], values: [10]))
        let map = try #require(runtimeMapBox(from: mapRaw))
        let keysRaw = registerRuntimeObject(RuntimeSetBox(mapKeysOf: mapRaw))
        let keys = try #require(runtimeSetBox(from: keysRaw))

        #expect(keys.elements == [1])
        _ = map.put(key: 2, value: 20)
        #expect(keys.elements == [1, 2], "the keys view must reflect map mutations made after it was created")

        #expect(keys.remove(rawValue: 1))
        #expect(map.keys == [2], "removing through the keys view must remove the key from the map")
        #expect(keys.elements == [2])
    }

    @Test
    func runtimeMapValuesViewIsLiveAndWritesThroughOnRemoval() throws {
        // Two entries share the value 10 so removal must be index-driven
        // (kotlinc removes the first matching entry by iteration order),
        // not a value-array diff that can't tell which key went.
        let mapRaw = registerRuntimeObject(RuntimeMapBox(keys: [1, 2], values: [10, 10]))
        let map = try #require(runtimeMapBox(from: mapRaw))
        let valuesRaw = registerRuntimeObject(RuntimeListBox(mapValuesOf: mapRaw))
        let values = try #require(runtimeListBox(from: valuesRaw))

        #expect(values.isMapValuesView)
        #expect(values.elements == [10, 10])
        _ = map.put(key: 3, value: 30)
        #expect(values.elements == [10, 10, 30], "the values view must reflect map mutations made after it was created")

        #expect(values.removeMapBackedValue(at: 0))
        #expect(map.keys == [2, 3], "removing through the values view must remove the matching key from the map")
        #expect(values.elements == [10, 30])
    }

    @Test
    func runtimeMapDoesNotUseCanonicalEquivalenceForStringKeys() {
        let composed = registerRuntimeObject(RuntimeStringBox("é"))
        let decomposed = registerRuntimeObject(RuntimeStringBox("e\u{301}"))
        let map = RuntimeMapBox(keys: [composed], values: [1])

        #expect(!runtimeValuesEqual(composed, decomposed))
        #expect(map.index(ofRawKey: decomposed) == nil)
    }

    @Test
    func equalCollectionsHaveEqualRuntimeHashes() {
        let firstKey = registerRuntimeObject(RuntimeStringBox("first"))
        let secondKey = registerRuntimeObject(RuntimeStringBox("second"))
        let equivalentFirstKey = registerRuntimeObject(RuntimeStringBox("first"))
        let equivalentSecondKey = registerRuntimeObject(RuntimeStringBox("second"))

        let firstList = registerRuntimeObject(RuntimeListBox(elements: [firstKey, secondKey]))
        let secondList = registerRuntimeObject(RuntimeListBox(elements: [equivalentFirstKey, equivalentSecondKey]))
        #expect(runtimeValuesEqual(firstList, secondList))
        #expect(runtimeValueHash(firstList) == runtimeValueHash(secondList))

        let firstSet = registerRuntimeObject(RuntimeSetBox(elements: [firstKey, secondKey]))
        let secondSet = registerRuntimeObject(RuntimeSetBox(elements: [equivalentSecondKey, equivalentFirstKey]))
        #expect(runtimeValuesEqual(firstSet, secondSet))
        #expect(runtimeValueHash(firstSet) == runtimeValueHash(secondSet))

        let firstMap = registerRuntimeObject(RuntimeMapBox(keys: [firstKey, secondKey], values: [1, 2]))
        let secondMap = registerRuntimeObject(RuntimeMapBox(keys: [equivalentSecondKey, equivalentFirstKey], values: [2, 1]))
        #expect(runtimeValuesEqual(firstMap, secondMap))
        #expect(runtimeValueHash(firstMap) == runtimeValueHash(secondMap))
    }

    @Test
    func indexedCollectionsHandleLargeInputs() {
        let count = 100_000
        let set = RuntimeSetBox(elements: [])
        let map = RuntimeMapBox(keys: [], values: [])

        for value in 0 ..< count {
            _ = set.insert(rawValue: value)
            _ = map.put(key: value, value: value * 3)
        }

        #expect(set.count == count)
        #expect(map.count == count)

        var checksum = 0
        var value = 0
        while value < count {
            #expect(set.contains(rawValue: value))
            guard let index = map.index(ofRawKey: value), let mapped = map.rawValue(at: index) else {
                Issue.record("Indexed map lookup failed for \(value)")
                return
            }
            checksum += mapped
            value += 997
        }

        #expect(checksum == 15_104_550)
    }

    @Test
    func runtimeSetAndMapOperateLinearlyWithCollidingStrings() {
        // Generate strings with identical Kotlin 32-bit hashCode:
        // "Aa" and "BB" both have hashCode = 2112.
        // Combining 12 pairs produces 2^12 = 4096 distinct strings with identical Kotlin hashCode.
        let pairA = "Aa"
        let pairB = "BB"
        let depth = 12
        let count = 1 << depth // 4096

        var collidingStrings: [String] = []
        collidingStrings.reserveCapacity(count)
        for i in 0 ..< count {
            var s = ""
            for bit in 0 ..< depth {
                s += ((i >> bit) & 1 == 0) ? pairA : pairB
            }
            collidingStrings.append(s)
        }

        let stringHandles = collidingStrings.map { registerRuntimeObject(RuntimeStringBox($0)) }

        // 1. Verify public hashCode compatibility: all 4096 strings must produce the identical 32-bit Kotlin hashCode.
        let expectedPublicHash = kk_any_hashCode(stringHandles[0], 0)
        for handle in stringHandles {
            #expect(kk_any_hashCode(handle, 0) == expectedPublicHash)
            #expect(runtimeValueHash(handle) == expectedPublicHash)
        }

        // 2. Measure insertion into RuntimeSetBox and RuntimeMapBox.
        // If internal placement relied on the public 32-bit hash, all 4096 keys would map
        // to a single bucket, degrading to O(N^2) total string comparisons.
        // With internal placement feeding UTF-16 code units directly to Swift's randomized Hasher (KUU-812),
        // all operations complete in linear time O(N).
        let set = RuntimeSetBox(elements: [])
        let map = RuntimeMapBox(keys: [], values: [])

        let startTime = ProcessInfo.processInfo.systemUptime
        for (i, handle) in stringHandles.enumerated() {
            #expect(set.insert(rawValue: handle))
            #expect(map.put(key: handle, value: i) == nil)
        }
        let elapsed = ProcessInfo.processInfo.systemUptime - startTime

        #expect(set.count == count)
        #expect(map.count == count)

        // Lookup verification
        for (i, handle) in stringHandles.enumerated() {
            #expect(set.contains(rawValue: handle))
            guard let idx = map.index(ofRawKey: handle) else {
                Issue.record("Failed to find key in map for index \(i)")
                return
            }
            #expect(map.rawValue(at: idx) == i)
        }

        // 4096 inserts in O(N) takes under 0.2s on modern hardware; O(N^2) with full string checks would take multiple seconds.
        #expect(elapsed < 2)
    }

    @Test
    func runtimeElementKeyMaintainsHashAndEqualityContract() {
        func elementHash(_ value: Int) -> Int {
            var hasher = Hasher()
            RuntimeElementKey(value: value).hash(into: &hasher)
            return hasher.finalize()
        }

        // 1. Equal strings have equal internal hash
        let s1 = registerRuntimeObject(RuntimeStringBox("hello"))
        let s2 = registerRuntimeObject(RuntimeStringBox("hello"))
        #expect(RuntimeElementKey(value: s1) == RuntimeElementKey(value: s2))
        #expect(elementHash(s1) == elementHash(s2))

        // 2. Boxed vs unboxed primitives have equal internal hash when runtimeValuesEqual considers them equal
        let intBox = registerRuntimeObject(RuntimeIntBox(42))
        let rawInt = 42
        #expect(runtimeValuesEqual(intBox, rawInt))
        #expect(RuntimeElementKey(value: intBox) == RuntimeElementKey(value: rawInt))
        #expect(elementHash(intBox) == elementHash(rawInt))

        // Enum boxes cross call sites both as `RuntimeIntBox` carrying
        // `enumClassID` and as raw unboxed ordinals. `==` semantics is strict
        // (KUU-3027: a boxed enum entry never equals the bare ordinal, matching
        // JVM `Enum.equals` reference identity), but hash-collection probing
        // (`runtimeLookupValuesEqual`) still matches them, so a classID-
        // dependent hash would send equal keys to different buckets
        // (regex_option_options_property).
        let enumBox = registerRuntimeObject(RuntimeIntBox(3, enumEntryName: "UNIX_LINES", enumClassID: 0x5EED))
        #expect(!runtimeValuesEqual(enumBox, 3))
        #expect(!runtimeValuesEqual(3, enumBox))
        #expect(runtimeLookupValuesEqual(enumBox, 3))
        #expect(runtimeLookupValuesEqual(3, enumBox))
        #expect(RuntimeElementKey(value: enumBox) == RuntimeElementKey(value: 3))
        #expect(elementHash(enumBox) == elementHash(3))

        let doubleBox = registerRuntimeObject(RuntimeDoubleBox(3.14))
        let rawDouble = Int(bitPattern: UInt(truncatingIfNeeded: Double(3.14).bitPattern))
        #expect(runtimeValuesEqual(doubleBox, rawDouble))
        #expect(RuntimeElementKey(value: doubleBox) == RuntimeElementKey(value: rawDouble))
        #expect(elementHash(doubleBox) == elementHash(rawDouble))

        // 3. Sets with different insertion orders have equal internal hash
        let set1 = registerRuntimeObject(RuntimeSetBox(elements: [s1, intBox]))
        let set2 = registerRuntimeObject(RuntimeSetBox(elements: [intBox, s2]))
        #expect(runtimeValuesEqual(set1, set2))
        #expect(RuntimeElementKey(value: set1) == RuntimeElementKey(value: set2))
        #expect(elementHash(set1) == elementHash(set2))

        // 4. Maps with different entry insertion orders have equal internal hash
        let map1 = registerRuntimeObject(RuntimeMapBox(keys: [s1, intBox], values: [1, 2]))
        let map2 = registerRuntimeObject(RuntimeMapBox(keys: [intBox, s2], values: [2, 1]))
        #expect(runtimeValuesEqual(map1, map2))
        #expect(RuntimeElementKey(value: map1) == RuntimeElementKey(value: map2))
        #expect(elementHash(map1) == elementHash(map2))

        // 5. Lists with equal elements have equal internal hash
        let list1 = registerRuntimeObject(RuntimeListBox(elements: [s1, intBox]))
        let list2 = registerRuntimeObject(RuntimeListBox(elements: [s2, intBox]))
        #expect(runtimeValuesEqual(list1, list2))
        #expect(RuntimeElementKey(value: list1) == RuntimeElementKey(value: list2))
        #expect(elementHash(list1) == elementHash(list2))

        // 6. Tagged Pairs have equal internal hash
        let pair1 = registerRuntimeObject(RuntimePairBox(first: s1, second: intBox))
        runtimeRegisterObjectType(rawValue: pair1, classID: runtimePairNominalTypeID)
        let pair2 = registerRuntimeObject(RuntimePairBox(first: s2, second: intBox))
        runtimeRegisterObjectType(rawValue: pair2, classID: runtimePairNominalTypeID)
        #expect(runtimeValuesEqual(pair1, pair2))
        #expect(RuntimeElementKey(value: pair1) == RuntimeElementKey(value: pair2))
        #expect(elementHash(pair1) == elementHash(pair2))
    }
}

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
