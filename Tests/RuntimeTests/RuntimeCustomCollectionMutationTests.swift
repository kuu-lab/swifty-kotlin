@testable import Runtime
import RuntimeABI
import Testing

private let customBulkCollectionSize: KKFunctionEntryPoint1 = { receiver, thrown in
    let box = tryCast(UnsafeMutableRawPointer(bitPattern: receiver)!, to: RuntimeObjectBox.self)!
    box.elements[1] += 1
    if box.elements[8] != 0 {
        _ = kk_mutable_list_removeAt(box.elements[8], 0, thrown)
    }
    thrown?.pointee = box.elements[6]
    return kk_collection_size(box.elements[0])
}

private let customBulkCollectionIterator: KKFunctionEntryPoint1 = { receiver, thrown in
    let box = tryCast(UnsafeMutableRawPointer(bitPattern: receiver)!, to: RuntimeObjectBox.self)!
    box.elements[2] += 1
    thrown?.pointee = box.elements[5]
    return kk_list_iterator(box.elements[0])
}

private let customBulkCollectionContains: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = {
    receiver, value, thrown in
    let box = tryCast(UnsafeMutableRawPointer(bitPattern: receiver)!, to: RuntimeObjectBox.self)!
    box.elements[3] += 1
    if box.elements[7] != 0, value == 3 {
        _ = kk_mutable_list_removeAt(box.elements[7], 0, thrown)
    }
    if box.elements[4] != 0 && value == 3 {
        thrown?.pointee = box.elements[4]
        return 0
    }
    thrown?.pointee = 0
    return kk_op_contains(box.elements[0], value)
}

private func makeCustomBulkCollection(
    _ values: [Int], containsFailure: Int = 0, iteratorFailure: Int = 0,
    sizeFailure: Int = 0, reentrantList: Int = 0, reentrantSizeList: Int = 0
) -> (Int, RuntimeObjectBox) {
    let raw = kk_object_new(9, 0)
    let box = tryCast(UnsafeMutableRawPointer(bitPattern: raw)!, to: RuntimeObjectBox.self)!
    box.elements[0] = runtimeTestMakeList(values)
    box.elements[4] = containsFailure
    box.elements[5] = iteratorFailure
    box.elements[6] = sizeFailure
    box.elements[7] = reentrantList
    box.elements[8] = reentrantSizeList
    let collection = runtimeStableNominalTypeID(fqName: "kotlin.collections.Collection")
    let iterable = runtimeStableNominalTypeID(fqName: "kotlin.collections.Iterable")
    _ = kk_object_register_itable_iface(raw, Int(collection), 0)
    _ = kk_object_register_itable_method(raw, 0, RuntimeCollectionInterfaceSlots.Collection.size, unsafeBitCast(customBulkCollectionSize, to: Int.self))
    _ = kk_object_register_itable_method(raw, 0, RuntimeCollectionInterfaceSlots.Collection.contains, unsafeBitCast(customBulkCollectionContains, to: Int.self))
    _ = kk_object_register_itable_iface(raw, Int(iterable), 1)
    _ = kk_object_register_itable_method(raw, 1, 0, unsafeBitCast(customBulkCollectionIterator, to: Int.self))
    return (raw, box)
}

private let matchingEntrySourceKey: KKFunctionEntryPoint1 = { raw, thrown in
    guard let box = resolveRuntimeHandle(raw, as: RuntimeObjectBox.self) else { return runtimeNullSentinelInt }
    box.elements[2] = box.elements[2] * 10 + 1
    thrown?.pointee = 0
    return box.elements[0]
}

private let matchingEntrySourceValue: KKFunctionEntryPoint1 = { raw, thrown in
    guard let box = resolveRuntimeHandle(raw, as: RuntimeObjectBox.self) else { return runtimeNullSentinelInt }
    box.elements[2] = box.elements[2] * 10 + 2
    thrown?.pointee = 0
    return box.elements[1]
}

private func recordSourceCall(
    _ receiver: Int, _ argument: Int, _ thrown: UnsafeMutablePointer<Int>?, resultOffset: Int
) -> Int {
    let box = tryCast(UnsafeMutableRawPointer(bitPattern: receiver)!, to: RuntimeObjectBox.self)!
    box.elements[1] += 1
    box.elements[2] = argument
    box.elements[3] = thrown?.pointee ?? -1
    thrown?.pointee = box.elements[0]
    return argument + resultOffset
}

@Suite(.runtimeIsolation(.all))
struct RuntimeCustomCollectionMutationTests {
    @Test(arguments: [false, true])
    func entrySetMatchingPreservesStructuralAndIdentityGetterOrder(identity: Bool) throws {
        let key = registerRuntimeObject(RuntimeStringBox("key"))
        let keyRoot = RuntimeGCRootedValue(key)
        let equalKey = registerRuntimeObject(RuntimeStringBox("key"))
        let equalKeyRoot = RuntimeGCRootedValue(equalKey)
        let value = registerRuntimeObject(RuntimeStringBox("value"))
        let valueRoot = RuntimeGCRootedValue(value)
        let equalValue = registerRuntimeObject(RuntimeStringBox("value"))
        let equalValueRoot = RuntimeGCRootedValue(equalValue)
        let mapRaw: Int
        if identity {
            mapRaw = kk_object_new(0, Int(runtimeStableNominalTypeID(fqName: "java.util.IdentityHashMap")))
            _ = kk_identity_hash_map_init(mapRaw)
        } else {
            mapRaw = registerRuntimeObject(RuntimeMapBox(keys: [], values: []))
        }
        let mapRoot = RuntimeGCRootedValue(mapRaw)
        let map = try #require(runtimeMapBox(from: mapRaw))
        let entriesRaw = kk_map_entries(mapRaw)
        let entriesRoot = RuntimeGCRootedValue(entriesRaw)
        let entries = try #require(runtimeSetBox(from: entriesRaw))
        let typeID = runtimeStableNominalTypeID(fqName: "test.MatchingSourceEntry")
        let interfaceID = runtimeStableNominalTypeID(fqName: "kotlin.collections.Map.Entry")
        let source = kk_object_new(3, Int(typeID))
        let sourceRoot = RuntimeGCRootedValue(source)
        defer { withExtendedLifetime([keyRoot, equalKeyRoot, valueRoot, equalValueRoot, mapRoot, entriesRoot, sourceRoot]) {} }
        let box = try #require(resolveRuntimeHandle(source, as: RuntimeObjectBox.self))
        _ = kk_type_register_iface(Int(typeID), Int(interfaceID))
        _ = kk_object_register_itable_iface(source, Int(interfaceID), 0)
        _ = kk_object_register_itable_method(source, 0, 0, unsafeBitCast(matchingEntrySourceKey, to: Int.self))
        _ = kk_object_register_itable_method(source, 0, 1, unsafeBitCast(matchingEntrySourceValue, to: Int.self))

        for (candidateKey, candidateValue, expected) in [
            (key, 42, false), (equalKey, equalValue, !identity), (key, value, true),
        ] {
            _ = map.put(key: key, value: value)
            _ = kk_array_set(source, 0, candidateKey, nil)
            _ = kk_array_set(source, 1, candidateValue, nil)
            box.elements[2] = 0
            #expect(entries.contains(rawValue: source) == expected)
            #expect(box.elements[2] == 12)
            box.elements[2] = 0
            #expect(entries.remove(rawValue: source) == expected)
            #expect(box.elements[2] == 12)
            #expect(map.count == (expected ? 0 : 1))
        }

        _ = map.put(key: key, value: value)
        let detached = runtimeMapEntryNew(key: equalKey, value: equalValue)
        #expect(entries.contains(rawValue: detached) == !identity)
        #expect(entries.remove(rawValue: detached) == !identity)
        #expect(map.count == (identity ? 1 : 0))
        _ = map.remove(key: key)
        _ = map.put(key: runtimeNullSentinelInt, value: runtimeNullSentinelInt)
        let nullEntry = runtimeMapEntryNew(key: runtimeNullSentinelInt, value: runtimeNullSentinelInt)
        #expect(entries.contains(rawValue: nullEntry))
        #expect(entries.remove(rawValue: nullEntry))
        #expect(map.isEmpty)

        _ = map.put(key: key, value: value)
        map.freeze()
        box.elements[2] = 0
        #expect(entries.contains(rawValue: source))
        #expect(box.elements[2] == 12)
        box.elements[2] = 0
        #expect(!entries.remove(rawValue: source))
        #expect(box.elements[2] == 0)
        #expect(map.count == 1)
    }

    @Test
    func sourceListGetAndAddWrappersPreserveSelectedSlotAndThrownResult() throws {
        typealias Entry = @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int
        typealias Call = (Int, Int, UnsafeMutablePointer<Int>?) -> Int?
        let listGet: Entry = { receiver, argument, thrown in
            recordSourceCall(receiver, argument, thrown, resultOffset: 10)
        }
        let collectionAdd: Entry = { receiver, argument, thrown in
            recordSourceCall(receiver, argument, thrown, resultOffset: 20)
        }
        let setAdd: Entry = { receiver, argument, thrown in
            recordSourceCall(receiver, argument, thrown, resultOffset: 30)
        }
        let calls: [(String, Int, Entry, Call, Int)] = [
            ("kotlin.collections.List", RuntimeCollectionInterfaceSlots.List.get, listGet, runtimeSourceListGet, 10),
            ("kotlin.collections.MutableCollection", RuntimeCollectionInterfaceSlots.MutableCollection.add,
             collectionAdd, runtimeSourceMutableCollectionAdd, 20),
            ("kotlin.collections.MutableSet", RuntimeCollectionInterfaceSlots.MutableSet.add,
             setAdd, runtimeSourceMutableSetAdd, 30),
        ]
        let raw = kk_object_new(4, 0)
        let box = try #require(tryCast(UnsafeMutableRawPointer(bitPattern: raw)!, to: RuntimeObjectBox.self))
        let missing = kk_object_new(0, 0)
        for (tableSlot, entry) in calls.enumerated() {
            let (name, methodSlot, callback, _, _) = entry
            let typeID = runtimeStableNominalTypeID(fqName: name)
            _ = kk_object_register_itable_iface(raw, Int(typeID), tableSlot)
            _ = kk_object_register_itable_method(raw, tableSlot, methodSlot, unsafeBitCast(callback, to: Int.self))
        }
        let failure = runtimeAllocateIllegalStateException(message: "source collection call")
        for (_, _, _, call, resultOffset) in calls {
            var thrown = -99
            let count = box.elements[1]
            box.elements[0] = 0
            #expect(call(missing, 41, &thrown) == nil)
            #expect(thrown == -99)
            #expect(call(raw, 42, &thrown) == 42 + resultOffset)
            #expect(thrown == -99)
            #expect(Array(box.elements[1...3]) == [count + 1, 42, 0])
            #expect(call(raw, 43, nil) == 43 + resultOffset)
            #expect(Array(box.elements[1...3]) == [count + 2, 43, 0])
            box.elements[0] = failure
            #expect(call(raw, 44, &thrown) == 44 + resultOffset)
            #expect(thrown == failure)
            #expect(Array(box.elements[1...3]) == [count + 3, 44, 0])
        }
    }

    @Test
    func mutableListSourceMutationsPreserveSlotAndThrownResult() throws {
        typealias Entry = @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int
        typealias Checked = (Int, Int, UnsafeMutablePointer<Int>?) -> Int
        typealias Legacy = (Int, Int) -> Int
        let remove: Entry = { recordSourceCall($0, $1, $2, resultOffset: 100) }
        let clear: KKFunctionEntryPoint1 = { recordSourceCall($0, -42, $1, resultOffset: 200) }
        let removeAll: Entry = { recordSourceCall($0, $1, $2, resultOffset: 300) }
        let retainAll: Entry = { recordSourceCall($0, $1, $2, resultOffset: 400) }
        let raw = kk_object_new(4, 0)
        let missing = kk_object_new(0, 0)
        let failure = runtimeAllocateIllegalStateException(message: "source list mutation")
        let roots = [raw, missing, failure].map(RuntimeGCRootedValue.init)
        defer { withExtendedLifetime(roots) {} }
        let box = try #require(resolveRuntimeHandle(raw, as: RuntimeObjectBox.self))
        _ = kk_object_register_itable_iface(raw, Int(runtimeMutableListInterfaceTypeID), 0)
        _ = kk_object_register_itable_method(raw, 0, 7, unsafeBitCast(remove, to: Int.self))
        _ = kk_object_register_itable_method(raw, 0, 8, unsafeBitCast(clear, to: Int.self))
        _ = kk_object_register_itable_method(raw, 0, 9, unsafeBitCast(removeAll, to: Int.self))
        _ = kk_object_register_itable_method(raw, 0, 10, unsafeBitCast(retainAll, to: Int.self))
        let cases: [(Int, Int, Int, Checked, Legacy)] = [
            (7, 42, 142, kk_mutable_list_remove_checked, kk_mutable_list_remove),
            (8, -42, 158, { raw, _, thrown in kk_mutable_list_clear_checked(raw, thrown) },
             { raw, _ in kk_mutable_list_clear(raw) }),
            (9, 42, 342, kk_mutable_list_removeAll_checked, kk_mutable_list_removeAll),
            (10, 42, 442, kk_mutable_list_retainAll_checked, kk_mutable_list_retainAll),
        ]
        for (slot, operand, expected, checked, legacy) in cases {
            let count = box.elements[1]
            box.elements[0] = 0
            var thrown = -99
            let missingChecked = checked(missing, 42, &thrown)
            #expect(thrown == 0)
            let missingLegacy = legacy(missing, 42)
            if slot == 8 {
                #expect(missingChecked == 0 && missingLegacy == 0)
            } else {
                #expect(kk_unbox_bool(missingChecked) == 0 && kk_unbox_bool(missingLegacy) == 0)
            }
            #expect(box.elements[1] == count)

            thrown = -99
            #expect(checked(raw, 42, &thrown) == expected)
            #expect(thrown == 0)
            #expect(Array(box.elements[1...3]) == [count + 1, operand, 0])
            #expect(legacy(raw, 42) == expected)
            #expect(Array(box.elements[1...3]) == [count + 2, operand, 0])

            box.elements[0] = failure
            thrown = -99
            #expect(checked(raw, 42, &thrown) == expected)
            #expect(thrown == failure)
            #expect(Array(box.elements[1...3]) == [count + 3, operand, 0])
        }
        let count = box.elements[1]
        var thrown = -99
        #expect(kk_mutable_list_remove_dispatch(raw, 42, &thrown) == 142)
        #expect(thrown == failure)
        #expect(Array(box.elements[1...3]) == [count + 1, 42, 0])
    }

    @Test
    func listsReadSourceIteratorForInsertionAndContainsForFiltering() throws {
        let list = registerRuntimeObject(RuntimeListBox(elements: [1, 3]))
        let box = try #require(runtimeListBox(from: list))
        let (input, source) = makeCustomBulkCollection([2])
        var thrown = -1
        #expect(kk_unbox_bool(kk_mutable_list_addAll_checked(list, input, &thrown)) == 1)
        #expect(box.elements == [1, 3, 2])
        #expect(kk_unbox_bool(kk_mutable_list_addAll_at(list, 1, input, &thrown)) == 1)
        #expect(box.elements == [1, 2, 3, 2])
        #expect(Array(source.elements[1...3]) == [2, 2, 0])
        #expect(kk_unbox_bool(kk_mutable_list_removeAll_checked(list, input, &thrown)) == 1)
        #expect(box.elements == [1, 3])
        #expect(kk_unbox_bool(kk_mutable_list_retainAll_checked(list, input, &thrown)) == 1)
        #expect(box.elements.isEmpty)
        #expect(Array(source.elements[1...3]) == [2, 2, 6])
        #expect(thrown == 0)
    }

    @Test
    func setsAndMapKeysChooseTheSourceCollectionOperation() throws {
        let set = registerRuntimeObject(RuntimeSetBox(elements: [1, 2, 3]))
        let setBox = try #require(runtimeSetBox(from: set))
        let (input, source) = makeCustomBulkCollection([2, 4])
        var thrown = -1
        #expect(kk_unbox_bool(kk_mutable_collection_addAll_throwing(set, input, &thrown)) == 1)
        #expect(setBox.elements == [1, 2, 3, 4])
        #expect(Array(source.elements[1...3]) == [0, 1, 0])
        #expect(kk_mutable_set_removeAll(set, input, &thrown) == 1)
        #expect(setBox.elements == [1, 3])
        #expect(Array(source.elements[1...3]) == [1, 2, 0])
        #expect(kk_mutable_set_removeAll(set, input, &thrown) == 0)
        #expect(Array(source.elements[1...3]) == [2, 2, 2])

        let map = registerRuntimeObject(RuntimeMapBox(keys: [1, 2, 3], values: [10, 20, 30]))
        let mapBox = try #require(runtimeMapBox(from: map))
        let keys = kk_map_keys(map)
        #expect(kk_mutable_collection_removeAll_throwing(keys, input, &thrown) != 0)
        #expect(mapBox.keys == [1, 3])
        #expect(kk_mutable_collection_retainAll_throwing(keys, input, &thrown) != 0)
        #expect(mapBox.keys.isEmpty)
        #expect(thrown == 0)
    }

    @Test
    func sourceExceptionsAreNotSwallowedAndEarlierRemovalsRemain() throws {
        let failure = runtimeAllocateIllegalStateException(message: "custom collection")
        let list = registerRuntimeObject(RuntimeListBox(elements: [1, 2, 3, 4]))
        let box = try #require(runtimeListBox(from: list))
        let (badIterator, _) = makeCustomBulkCollection([5], iteratorFailure: failure)
        var thrown = -1
        #expect(kk_mutable_list_addAll_checked(list, badIterator, &thrown) == 0)
        #expect(thrown == failure)
        #expect(box.elements == [1, 2, 3, 4])
        let (badContains, source) = makeCustomBulkCollection([2], containsFailure: failure)
        #expect(kk_mutable_list_removeAll_checked(list, badContains, &thrown) == 0)
        #expect(thrown == failure)
        #expect(box.elements == [1, 3, 4])
        #expect(source.elements[3] == 3)
    }

    @Test
    func sourceSizeFailureStopsBeforeIteratorAndReentrantFilterCannotUseStaleIndices() throws {
        let failure = runtimeAllocateIllegalStateException(message: "size")
        let list = registerRuntimeObject(RuntimeListBox(elements: [1, 2, 3, 4]))
        let box = try #require(runtimeListBox(from: list))
        let (badSize, sizeSource) = makeCustomBulkCollection([5], sizeFailure: failure)
        var thrown = -1
        #expect(kk_mutable_list_addAll_checked(list, badSize, &thrown) == 0)
        #expect(thrown == failure)
        #expect(Array(sizeSource.elements[1...3]) == [1, 0, 0])
        #expect(box.elements == [1, 2, 3, 4])

        let (reentrant, _) = makeCustomBulkCollection([2], reentrantList: list)
        #expect(kk_mutable_list_removeAll_checked(list, reentrant, &thrown) == 0)
        let exception = try #require(runtimeThrowableBox(from: thrown))
        #expect(runtimeThrowableBoxHasExactType(exception, RuntimeConcurrentModificationExceptionBox.self))
        #expect(box.elements == [2, 3, 4])
    }

    @Test
    func indexedInsertionRejectsReentrantSourceSizeMutation() throws {
        let list = registerRuntimeObject(RuntimeListBox(elements: [1, 2, 3]))
        let box = try #require(runtimeListBox(from: list))
        let (input, source) = makeCustomBulkCollection([7], reentrantSizeList: list)
        var thrown = -1
        #expect(kk_mutable_list_addAll_at(list, 1, input, &thrown) == 0)
        let exception = try #require(runtimeThrowableBox(from: thrown))
        #expect(runtimeThrowableBoxHasExactType(exception, RuntimeConcurrentModificationExceptionBox.self))
        #expect(box.elements == [2, 3])
        #expect(Array(source.elements[1...3]) == [1, 1, 0])
    }

    @Test
    func sortedSetFilterDetectsSameCountMutationOfBackingRoot() throws {
        // A mutation wholly outside the range leaves both visible and root
        // counts unchanged. The backing structural version must still detect it.
        let contains: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { receiver, _, thrown in
            let box = tryCast(UnsafeMutableRawPointer(bitPattern: receiver)!, to: RuntimeObjectBox.self)!
            box.elements[1] += 1
            _ = kk_mutable_set_remove(box.elements[0], 5, thrown)
            _ = kk_mutable_collection_add(box.elements[0], 6)
            return 1
        }
        for operation in [kk_mutable_set_removeAll, kk_mutable_set_retainAll] {
            let root = kk_tree_set_new(0)
            for value in [1, 2, 3, 4, 5] { _ = kk_mutable_collection_add(root, value) }
            var thrown = 0
            let view = kk_sorted_set_head_set(root, 4, &thrown)
            #expect(thrown == 0)
            let input = kk_object_new(2, 0)
            let box = try #require(tryCast(UnsafeMutableRawPointer(bitPattern: input)!, to: RuntimeObjectBox.self))
            box.elements[0] = root
            let collection = runtimeStableNominalTypeID(fqName: "kotlin.collections.Collection")
            _ = kk_object_register_itable_iface(input, Int(collection), 0)
            _ = kk_object_register_itable_method(input, 0, RuntimeCollectionInterfaceSlots.Collection.contains,
                                                   unsafeBitCast(contains, to: Int.self))

            #expect(operation(view, input, &thrown) == 0)
            let failure = try #require(runtimeThrowableBox(from: thrown))
            #expect(runtimeThrowableBoxHasExactType(failure, RuntimeConcurrentModificationExceptionBox.self))
            #expect(box.elements[1] == 1)
            #expect(runtimeSetBox(from: root)?.elements == [1, 2, 3, 4, 6])
            #expect(runtimeSetBox(from: view)?.elements == [1, 2, 3])
        }
    }

    @Test
    func sourceContainsReceivesTypedCharABI() throws {
        let list = registerRuntimeObject(RuntimeListBox(values: [
            RuntimeValue(charScalar: 65), RuntimeValue(charScalar: 66),
        ]))
        let box = try #require(runtimeListBox(from: list))
        let (input, source) = makeCustomBulkCollection([kk_box_char(65)])
        var thrown = -1
        #expect(kk_unbox_bool(kk_mutable_list_removeAll_checked(list, input, &thrown)) == 1)
        #expect(thrown == 0)
        #expect(box.values.count == 1)
        let remaining = try #require(box.values.first)
        #expect(remaining.tag == RuntimeValue.charTag)
        #expect(remaining.payload0 == 66)
        #expect(source.elements[3] == 2)
    }

    @Test
    func checksFixedSizeAndReadOnlyBeforeMutatingAndWritesThroughLiveSubList() throws {
        let (present, source) = makeCustomBulkCollection([2])
        let (absent, _) = makeCustomBulkCollection([5])
        let fixed = kk_array_asList(runtimeTestMakeArray([1, 2, 3]))
        var thrown = -1
        #expect(kk_unbox_bool(kk_mutable_list_removeAll_checked(fixed, absent, &thrown)) == 0)
        #expect(thrown == 0)
        #expect(kk_mutable_list_removeAll_checked(fixed, present, &thrown) == 0)
        let unsupported = try #require(runtimeThrowableBox(from: thrown))
        #expect(runtimeThrowableBoxHasExactType(unsupported, RuntimeUnsupportedOperationExceptionBox.self))
        #expect(runtimeListBox(from: fixed)?.elements == [1, 2, 3])

        let frozen = __kk_builder_list_new(1)
        _ = kk_mutable_list_add(frozen, 2, nil)
        _ = __kk_builder_list_freeze(frozen)
        let accessesBefore = Array(source.elements[1...3])
        #expect(kk_mutable_list_removeAll_checked(frozen, present, &thrown) == 0)
        #expect(thrown != 0)
        #expect(Array(source.elements[1...3]) == accessesBefore)
        #expect(runtimeListBox(from: frozen)?.elements == [2])

        let base = registerRuntimeObject(RuntimeListBox(elements: [1, 2, 3, 4]))
        let view = kk_list_subList(base, 1, 3, &thrown)
        #expect(kk_unbox_bool(kk_mutable_list_removeAll_checked(view, present, &thrown)) == 1)
        #expect(thrown == 0)
        #expect(runtimeListBox(from: base)?.elements == [1, 3, 4])
        #expect(runtimeListBox(from: view)?.elements == [3])
    }

}
