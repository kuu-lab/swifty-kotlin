@testable import Runtime
import RuntimeABI
import Testing

private let customBulkCollectionSize: KKFunctionEntryPoint1 = { receiver, thrown in
    let box = tryCast(UnsafeMutableRawPointer(bitPattern: receiver)!, to: RuntimeObjectBox.self)!
    box.elements[1] += 1
    thrown?.pointee = 0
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
    if box.elements[4] != 0 && value == 3 {
        thrown?.pointee = box.elements[4]
        return 0
    }
    thrown?.pointee = 0
    return kk_op_contains(box.elements[0], value)
}

private func makeCustomBulkCollection(
    _ values: [Int], containsFailure: Int = 0, iteratorFailure: Int = 0
) -> (Int, RuntimeObjectBox) {
    let raw = kk_object_new(6, 0)
    let box = tryCast(UnsafeMutableRawPointer(bitPattern: raw)!, to: RuntimeObjectBox.self)!
    box.elements[0] = runtimeTestMakeList(values)
    box.elements[4] = containsFailure
    box.elements[5] = iteratorFailure
    let collection = runtimeStableNominalTypeID(fqName: "kotlin.collections.Collection")
    let iterable = runtimeStableNominalTypeID(fqName: "kotlin.collections.Iterable")
    _ = kk_object_register_itable_iface(raw, Int(collection), 0)
    _ = kk_object_register_itable_method(raw, 0, RuntimeCollectionInterfaceSlots.Collection.size, unsafeBitCast(customBulkCollectionSize, to: Int.self))
    _ = kk_object_register_itable_method(raw, 0, RuntimeCollectionInterfaceSlots.Collection.contains, unsafeBitCast(customBulkCollectionContains, to: Int.self))
    _ = kk_object_register_itable_iface(raw, Int(iterable), 1)
    _ = kk_object_register_itable_method(raw, 1, 0, unsafeBitCast(customBulkCollectionIterator, to: Int.self))
    return (raw, box)
}

@Suite(.runtimeIsolation(.all))
struct RuntimeCustomCollectionMutationTests {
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
}
