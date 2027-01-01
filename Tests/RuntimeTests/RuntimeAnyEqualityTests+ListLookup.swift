#if canImport(Testing)
@testable import Runtime
import Testing

extension RuntimeAnyEqualityTests {
    @Test(arguments: [2, 3], ["contains", "indexOf", "lastIndexOf"])
    func sequenceLookupUsesTheNeedleAsEqualsReceiver(needleValue: Int, operation: String) {
        let equals: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { receiver, other, thrown in
            thrown?.pointee = 0
            let count = kk_array_get(receiver, 1, nil)
            _ = kk_array_set(receiver, 1, count + 1, nil)
            return kk_array_get(receiver, 0, nil) == kk_array_get(other, 0, nil) ? 1 : 0
        }
        let hash: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { receiver, thrown in
            thrown?.pointee = 0
            return kk_array_get(receiver, 0, nil)
        }
        func key(_ value: Int) -> Int {
            let raw = kk_object_new(2, 0x51_7A)
            _ = kk_array_set(raw, 0, value, nil)
            _ = kk_array_set(raw, 1, 0, nil)
            _ = kk_object_register_equals_override(raw, unsafeBitCast(equals, to: Int.self))
            _ = kk_object_register_hashcode_override(raw, unsafeBitCast(hash, to: Int.self))
            return raw
        }
        let items = [key(1), key(2), key(2)]
        let needle = key(needleValue)
        let sequence = __kk_sequence_of(runtimeMakeArrayRaw(items))
        func lookup(_ sequence: Int, _ needle: Int) -> Int {
            switch operation {
            case "contains": kk_sequence_contains(sequence, needle)
            case "indexOf": kk_sequence_indexOf(sequence, needle)
            default: kk_sequence_lastIndexOf(sequence, needle)
            }
        }
        let hit = needleValue == 2
        let negativeResult = operation == "contains" ? 0 : -1
        #expect(lookup(sequence, needle) == (hit ? (operation == "lastIndexOf" ? 2 : 1) : negativeResult))
        #expect(kk_array_get(needle, 1, nil) == (hit && operation != "lastIndexOf" ? 2 : 3))
        #expect(items.map { kk_array_get($0, 1, nil) } == [0, 0, 0])

        // Retain existing same-handle/null and erased enum compatibility.
        let null = runtimeNullSentinelInt
        let one = __kk_sequence_of(runtimeMakeArrayRaw([items[0], null]))
        _ = kk_array_set(items[0], 1, 0, nil)
        #expect(lookup(one, items[0]) == (operation == "contains" ? 1 : 0))
        #expect(lookup(one, null) == 1)
        #expect(kk_array_get(items[0], 1, nil) == 0)
        #expect(lookup(__kk_empty_sequence(), needle) == negativeResult)
        let entry = kk_enum_box_ordinal(1, runtimeMakeStringRaw("ONE"), Int(runtimeStableNominalTypeID(fqName: "test.SequenceLookupEnum")))
        let matchResult = operation == "contains" ? 1 : 0
        #expect(lookup(__kk_sequence_of(runtimeMakeArrayRaw([entry])), 1) == matchResult)
        #expect(lookup(__kk_sequence_of(runtimeMakeArrayRaw([1])), entry) == matchResult)
    }
}

private let listLookupEquals: @convention(c) (
    Int, Int, UnsafeMutablePointer<Int>?
) -> Int = { receiver, other, outThrown in
    outThrown?.pointee = 0
    return kk_array_get(receiver, 0, nil) == other ? 1 : 0
}

private let arrayLookupCountingEquals: @convention(c) (
    Int, Int, UnsafeMutablePointer<Int>?
) -> Int = { receiver, other, outThrown in
    outThrown?.pointee = 0
    let count = kk_array_get(receiver, 1, nil)
    _ = kk_array_set(receiver, 1, count + 1, nil)
    return kk_array_get(receiver, 0, nil) == kk_array_get(other, 0, nil) ? 1 : 0
}

private let arrayLookupStableHash: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { receiver, outThrown in
    outThrown?.pointee = 0
    return kk_array_get(receiver, 0, nil)
}

extension RuntimeAnyEqualityTests {
    @Test(arguments: [2, 3])
    func mapContainsValueUsesTheNeedleAsEqualsReceiver(needleValue: Int) throws {
        func key(_ value: Int) -> Int {
            let raw = kk_object_new(2, 0x51_81)
            _ = kk_array_set(raw, 0, value, nil)
            _ = kk_array_set(raw, 1, 0, nil)
            _ = kk_object_register_equals_override(raw, unsafeBitCast(arrayLookupCountingEquals, to: Int.self))
            _ = kk_object_register_hashcode_override(raw, unsafeBitCast(arrayLookupStableHash, to: Int.self))
            return raw
        }
        for kind in ["hash", "linked", "tree", "identity"] {
            let first = key(1), second = key(2), duplicate = key(2), needle = key(needleValue)
            let items = [first, second, duplicate]
            let keys = runtimeMakeArrayRaw([1, 2, 3])
            let values = runtimeMakeArrayRaw(items)
            let map: Int
            switch kind {
            case "hash":
                map = kk_hash_map_of(keys, values, 3)
            case "linked":
                map = kk_linked_hash_map_of(keys, values, 3)
            case "tree":
                map = kk_tree_map_new(0)
                for (index, item) in items.enumerated() {
                    var thrown = 0
                    _ = kk_mutable_map_put(map, index + 1, item, &thrown)
                    try #require(thrown == 0)
                }
            default:
                map = registerRuntimeObject(RuntimeMapBox(keys: [1, 2, 3], values: items, usesReferenceEquality: true))
            }
            let identity = kind == "identity"
            #expect(kk_map_contains_value(map, needle) == (!identity && needleValue == 2 ? 1 : 0))
            #expect(kk_array_get(needle, 1, nil) == (identity ? 0 : needleValue == 2 ? 2 : 3))
            #expect(items.map { kk_array_get($0, 1, nil) } == [0, 0, 0])
            #expect(kk_map_contains_value(map, first) == 1)
            #expect(kk_array_get(first, 1, nil) == 0)
        }

        let first = key(1), needle = key(needleValue)
        let null = runtimeNullSentinelInt
        let controls = registerRuntimeObject(RuntimeMapBox(keys: [1, 2], values: [first, null]))
        #expect(kk_map_contains_value(controls, null) == 1)
        #expect(kk_map_contains_value(controls, first) == 1)
        #expect(kk_array_get(first, 1, nil) == 0)
        #expect(kk_map_contains_value(registerRuntimeObject(RuntimeMapBox(keys: [], values: [])), needle) == 0)
        let entry = kk_enum_box_ordinal(1, runtimeMakeStringRaw("ONE"), Int(runtimeStableNominalTypeID(fqName: "test.MapValueLookupEnum")))
        #expect(kk_map_contains_value(registerRuntimeObject(RuntimeMapBox(keys: [1], values: [entry])), 1) == 1)
        #expect(kk_map_contains_value(registerRuntimeObject(RuntimeMapBox(keys: [1], values: [1])), entry) == 1)
    }

    @Test
    func listLookupUsesTheProbeAsEqualsReceiver() {
        let stored = kk_object_new(1, 0x51_78)
        let probe = kk_object_new(1, 0x51_78)
        _ = kk_array_set(stored, 0, runtimeNullSentinelInt, nil)
        _ = kk_array_set(probe, 0, stored, nil)
        for value in [stored, probe] {
            _ = kk_object_register_equals_override(value, unsafeBitCast(listLookupEquals, to: Int.self))
        }
        let values = registerRuntimeObject(RuntimeListBox(elements: [stored, stored]))
        #expect(kk_op_contains(values, probe) == 1)
        #expect(kk_list_index_of(values, probe, nil) == 0)
        #expect(kk_list_lastIndexOf(values, probe, nil) == 1)

        let reverse = registerRuntimeObject(RuntimeListBox(elements: [probe]))
        #expect(kk_op_contains(reverse, stored) == 0)
        #expect(kk_list_index_of(reverse, stored, nil) == -1)
        #expect(kk_list_lastIndexOf(reverse, stored, nil) == -1)
    }

    @Test(arguments: [2, 3])
    func listBackedRemoveUsesTheNeedleAsEqualsReceiver(needleValue: Int) throws {
        func key(_ value: Int) -> Int {
            let raw = kk_object_new(2, 0x51_82)
            _ = kk_array_set(raw, 0, value, nil)
            _ = kk_array_set(raw, 1, 0, nil)
            _ = kk_object_register_equals_override(raw, unsafeBitCast(arrayLookupCountingEquals, to: Int.self))
            _ = kk_object_register_hashcode_override(raw, unsafeBitCast(arrayLookupStableHash, to: Int.self))
            return raw
        }
        func remove(_ raw: Int, _ needle: Int, listDispatch: Bool) throws -> Int {
            var thrown = runtimeAllocateIllegalStateException(message: "stale")
            let result = listDispatch
                ? kk_mutable_list_remove_dispatch(raw, needle, &thrown)
                : kk_mutable_collection_remove_throwing(raw, needle, &thrown)
            try #require(thrown == 0)
            return kk_unbox_bool(result)
        }
        for kind in ["collection", "list", "values", "identityValues"] {
            let first = key(1), second = key(2), duplicate = key(2), needle = key(needleValue)
            let items = [first, second, duplicate]
            let identity = kind == "identityValues"
            let map: Int?
            let raw: Int
            if kind == "values" || identity {
                let mapRaw = registerRuntimeObject(RuntimeMapBox(keys: [1, 2, 3], values: items, usesReferenceEquality: identity))
                map = mapRaw
                raw = kk_map_values(mapRaw)
            } else {
                map = nil
                raw = kk_array_list_of(runtimeMakeArrayRaw(items), 3)
            }
            let hit = !identity && needleValue == 2
            #expect(try remove(raw, needle, listDispatch: kind == "list") == (hit ? 1 : 0))
            #expect(kk_array_get(needle, 1, nil) == (identity ? 0 : hit ? 2 : 3))
            #expect(items.map { kk_array_get($0, 1, nil) } == [0, 0, 0])
            let list = try #require(runtimeListBox(from: raw))
            #expect(list.elements == (hit ? [first, duplicate] : items))
            if let map {
                #expect(runtimeMapBox(from: map)?.keys == (hit ? [1, 3] : [1, 2, 3]))
            }
            // Same-handle lookup does not invoke the equality override, even
            // for reference-equality map values views.
            _ = kk_array_set(first, 1, 0, nil)
            #expect(try remove(raw, first, listDispatch: kind == "list") == 1)
            #expect(kk_array_get(first, 1, nil) == 0)
        }

        for listDispatch in [false, true] {
            let null = runtimeNullSentinelInt
            let raw = kk_array_list_of(runtimeMakeArrayRaw([null]), 1)
            #expect(try remove(raw, null, listDispatch: listDispatch) == 1)
            #expect(try remove(raw, null, listDispatch: listDispatch) == 0)
            let entry = kk_enum_box_ordinal(1, runtimeMakeStringRaw("ONE"), Int(runtimeStableNominalTypeID(fqName: "test.ListRemoveEnum")))
            #expect(try remove(kk_array_list_of(runtimeMakeArrayRaw([entry]), 1), 1, listDispatch: listDispatch) == 1)
            #expect(try remove(kk_array_list_of(runtimeMakeArrayRaw([1]), 1), entry, listDispatch: listDispatch) == 1)
        }
    }

    @Test(arguments: [2, 3])
    func arrayLookupUsesTheNeedleAsEqualsReceiver(needleValue: Int) {
        func key(_ value: Int) -> Int {
            let raw = kk_object_new(2, 0x51_79)
            _ = kk_array_set(raw, 0, value, nil)
            _ = kk_array_set(raw, 1, 0, nil)
            _ = kk_object_register_equals_override(raw, unsafeBitCast(arrayLookupCountingEquals, to: Int.self))
            _ = kk_object_register_hashcode_override(raw, unsafeBitCast(arrayLookupStableHash, to: Int.self))
            return raw
        }
        let first = key(1), second = key(2), duplicate = key(2), needle = key(needleValue)
        let items = [first, second, duplicate]
        let array = runtimeMakeArrayRaw(items)
        _ = kk_array_tag_type(array, Int(runtimeStableNominalTypeID(fqName: "kotlin.Array")))
        #expect(kk_op_contains(array, needle) == (needleValue == 2 ? 1 : 0))
        #expect(kk_array_get(needle, 1, nil) == (needleValue == 2 ? 2 : 3))
        #expect(items.map { kk_array_get($0, 1, nil) } == [0, 0, 0])

        // Preserve the existing identity/null short-circuit; the lookup
        // compatibility relation also recognizes boxed enum ordinals.
        let null = runtimeNullSentinelInt
        let controls = runtimeMakeArrayRaw([first, null])
        _ = kk_array_set(first, 1, 0, nil)
        #expect(kk_op_contains(controls, first) == 1)
        #expect(kk_op_contains(controls, null) == 1)
        #expect(kk_array_get(first, 1, nil) == 0)
        #expect(kk_op_contains(runtimeMakeArrayRaw([]), needle) == 0)
        let primitive = runtimeMakeArrayRaw([1, 2, 3])
        _ = kk_array_tag_type(primitive, Int(runtimeStableNominalTypeID(fqName: "kotlin.IntArray")))
        #expect(kk_op_contains(primitive, 2) == 1)
        #expect(kk_op_contains(primitive, 4) == 0)
        let entry = kk_enum_box_ordinal(1, runtimeMakeStringRaw("ONE"), Int(runtimeStableNominalTypeID(fqName: "test.ArrayLookupEnum")))
        #expect(kk_op_contains(runtimeMakeArrayRaw([entry]), 1) == 1)
        #expect(kk_op_contains(runtimeMakeArrayRaw([1]), entry) == 1)
    }
}
#endif
