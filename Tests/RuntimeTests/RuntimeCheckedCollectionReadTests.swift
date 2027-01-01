@testable import Runtime
import RuntimeABI
import Testing

private let mapGetTypeID = runtimeStableNominalTypeID(fqName: "kotlin.collections.Map")

private let mapGet: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, key, _ in
    key == 7 ? 19 : runtimeNullSentinelInt
}
private let throwingMapGet: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { receiver, _, outThrown in
    if let pointer = UnsafeMutableRawPointer(bitPattern: receiver),
       let box = tryCast(pointer, to: RuntimeObjectBox.self) {
        runtimeSetThrown(outThrown, box.elements[0])
    }
    return 99
}

private func makeGetMap(
    _ getter: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int,
    exception: Int = 0
) -> Int {
    let receiver = kk_object_new(1, 0)
    if let pointer = UnsafeMutableRawPointer(bitPattern: receiver),
       let box = tryCast(pointer, to: RuntimeObjectBox.self) {
        box.elements[0] = exception
    }
    _ = kk_object_register_itable_iface(receiver, Int(mapGetTypeID), 0)
    _ = kk_object_register_itable_method(receiver, 0, 1, unsafeBitCast(getter, to: Int.self))
    return receiver
}

@Suite(.runtimeIsolation(.all))
struct RuntimeCheckedMapGetTests {
    @Test
    func checkedAndLegacyMapLookupsAgreeOnValuesAndMissingKeys() {
        let map = registerRuntimeObject(RuntimeMapBox(keys: [7], values: [19]))
        for receiver in [map, makeGetMap(mapGet)] {
            var thrown = 99
            #expect(kk_map_get(receiver, 7) == 19)
            #expect(kk_map_get_checked(receiver, 7, &thrown) == 19)
            #expect(thrown == 0)
            thrown = 99
            #expect(kk_map_get_checked(receiver, 8, &thrown) == runtimeNullSentinelInt)
            #expect(thrown == 0)
        }
    }

    @Test
    func mapContainsOnlyFallsBackWhenSourceMethodIsAbsent() throws {
        let receiver = kk_object_new(3, 0)
        let box = try #require(tryCast(UnsafeMutableRawPointer(bitPattern: receiver)!, to: RuntimeObjectBox.self))
        box.elements[0] = registerRuntimeObject(RuntimeSetBox(elements: [7]))
        box.elements[1] = registerRuntimeObject(RuntimeListBox(elements: [19]))
        box.elements[2] = 0
        let keysGetter: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { raw, thrown in
            thrown?.pointee = 0
            let box = tryCast(UnsafeMutableRawPointer(bitPattern: raw)!, to: RuntimeObjectBox.self)!
            box.elements[2] += 1
            return box.elements[0]
        }
        let valuesGetter: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { raw, thrown in
            thrown?.pointee = 0
            let box = tryCast(UnsafeMutableRawPointer(bitPattern: raw)!, to: RuntimeObjectBox.self)!
            box.elements[2] += 1
            return box.elements[1]
        }
        let contains: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, query, thrown in
            thrown?.pointee = 0
            return query == 8 || query == 20 ? 1 : 0
        }
        _ = kk_object_register_itable_iface(receiver, Int(mapGetTypeID), 0)
        _ = kk_object_register_itable_method(receiver, 0, RuntimeCollectionInterfaceSlots.Map.keys, unsafeBitCast(keysGetter, to: Int.self))
        _ = kk_object_register_itable_method(receiver, 0, RuntimeCollectionInterfaceSlots.Map.values, unsafeBitCast(valuesGetter, to: Int.self))
        #expect(kk_map_contains_key(receiver, 7) == 1)
        #expect(kk_map_contains_value(receiver, 19) == 1)
        #expect(box.elements[2] == 2)

        _ = kk_object_register_itable_method(receiver, 0, RuntimeCollectionInterfaceSlots.Map.containsKey, unsafeBitCast(contains, to: Int.self))
        _ = kk_object_register_itable_method(receiver, 0, RuntimeCollectionInterfaceSlots.Map.containsValue, unsafeBitCast(contains, to: Int.self))
        #expect(kk_map_contains_key(receiver, 7) == 0)
        #expect(kk_map_contains_value(receiver, 19) == 0)
        #expect(kk_map_contains_key(receiver, 8) == 1)
        #expect(kk_map_contains_value(receiver, 20) == 1)
        #expect(box.elements[2] == 2)
    }

    @Test
    func mapGetKeepsAccessOrderForPresentNullButNotMissingKey() {
        let box = RuntimeMapBox(keys: [1, 2], values: [runtimeNullSentinelInt, 20])
        let map = registerRuntimeObject(box)
        _ = kk_map_set_access_order(map, 1)
        #expect(kk_map_get(map, 3) == runtimeNullSentinelInt)
        #expect(box.keys == [1, 2])
        #expect(kk_map_get(map, 1) == runtimeNullSentinelInt)
        #expect(box.keys == [2, 1])
    }

    @Test
    func checkedMapLookupForwardsOriginalException() {
        let exception = runtimeAllocateException(message: "get")
        let map = makeGetMap(throwingMapGet, exception: exception)
        let pointer = UnsafeMutableRawPointer(bitPattern: map)!
        let box = tryCast(pointer, to: RuntimeObjectBox.self)!
        // A native backing store must not bypass a source get override.
        box.backingMapBox = RuntimeMapBox(keys: [7], values: [19])
        var thrown = 0
        #expect(kk_map_get_checked(map, 7, &thrown) == runtimeNullSentinelInt)
        #expect(thrown == exception)
    }
}

private let mapSizeTypeID = runtimeStableNominalTypeID(fqName: "kotlin.collections.Map")

// Mirrors the compiler ABI for a normal source Map.size property getter.
private let mapSizeGetter: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { _, _ in 7 }
private let throwingMapSizeGetter: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { receiver, outThrown in
    if let pointer = UnsafeMutableRawPointer(bitPattern: receiver),
       let box = tryCast(pointer, to: RuntimeObjectBox.self) {
        runtimeSetThrown(outThrown, box.elements[0])
    }
    return 99
}

private func makeSizeMap(
    _ getter: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int,
    exception: Int = 0
) -> Int {
    let receiver = kk_object_new(1, 0)
    if let pointer = UnsafeMutableRawPointer(bitPattern: receiver),
       let box = tryCast(pointer, to: RuntimeObjectBox.self) {
        box.elements[0] = exception
    }
    _ = kk_object_register_itable_iface(receiver, Int(mapSizeTypeID), 0)
    _ = kk_object_register_itable_method(receiver, 0, 6, unsafeBitCast(getter, to: Int.self))
    return receiver
}

@Suite(.runtimeIsolation(.all))
struct RuntimeCheckedMapSizeTests {
    @Test
    func checkedSizePreservesBuiltinAndVirtualGetterReads() throws {
        let builtin = registerRuntimeObject(RuntimeMapBox(keys: [7], values: [19]))
        let custom = makeSizeMap(mapSizeGetter)
        var thrown = 99
        #expect(kk_map_size(builtin) == 1)
        #expect(kk_map_size_checked(builtin, &thrown) == 1)
        #expect(thrown == 0)
        #expect(kk_map_size(custom) == 7)
        let pointer = try #require(UnsafeMutableRawPointer(bitPattern: custom))
        let box = try #require(tryCast(pointer, to: RuntimeObjectBox.self))
        box.backingMapBox = RuntimeMapBox(keys: [7], values: [19])
        thrown = 99
        #expect(kk_map_size_checked(custom, &thrown) == 7)
        #expect(thrown == 0)
    }

    @Test
    func checkedSizeForwardsOriginalGetterException() throws {
        let exception = runtimeAllocateException(message: "size")
        let receiver = makeSizeMap(throwingMapSizeGetter, exception: exception)
        let pointer = try #require(UnsafeMutableRawPointer(bitPattern: receiver))
        let box = try #require(tryCast(pointer, to: RuntimeObjectBox.self))
        box.backingMapBox = RuntimeMapBox(keys: [7], values: [19])
        var thrown = 0
        #expect(kk_map_size_checked(receiver, &thrown) == 0)
        #expect(thrown == exception)
    }
}

private let collectionSizeTypeID = runtimeStableNominalTypeID(fqName: "kotlin.collections.Collection")

// Mirrors the compiler's C ABI for an ordinary Collection<Int>.size getter.
private let collectionSizeGetter: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { receiver, _ in
    if let pointer = UnsafeMutableRawPointer(bitPattern: receiver),
       let box = tryCast(pointer, to: RuntimeObjectBox.self) {
        box.elements[1] += 1
    }
    return 7
}
private let collectionSizeThrowingGetter: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { receiver, outThrown in
    if let pointer = UnsafeMutableRawPointer(bitPattern: receiver),
       let box = tryCast(pointer, to: RuntimeObjectBox.self) {
        box.elements[1] += 1
        runtimeSetThrown(outThrown, box.elements[0])
    }
    return 99
}

private func makeSizeCollection(
    _ getter: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int,
    exception: Int = 0,
    withListBacking: Bool = false
) -> Int {
    let receiver = kk_object_new(2, 0)
    if withListBacking {
        _ = kk_array_list_init(receiver)
        _ = kk_mutable_list_add(receiver, 3, nil)
    }
    if let pointer = UnsafeMutableRawPointer(bitPattern: receiver),
       let box = tryCast(pointer, to: RuntimeObjectBox.self) {
        box.elements[0] = exception
        box.elements[1] = 0
    }
    _ = kk_object_register_itable_iface(receiver, Int(collectionSizeTypeID), 0)
    _ = kk_object_register_itable_method(receiver, 0, RuntimeCollectionInterfaceSlots.Collection.size,
                                         unsafeBitCast(getter, to: Int.self))
    return receiver
}

@Suite(.runtimeIsolation(.all))
struct RuntimeCheckedCollectionSizeTests {
    @Test
    func successfulReadsUseSameSizesAndClearThrowChannel() {
        var thrown = 99
        let list = runtimeMakeListRaw([1, 2])
        let custom = makeSizeCollection(collectionSizeGetter)
        #expect(kk_collection_size(list) == 2)
        #expect(kk_collection_size_checked(list, &thrown) == 2)
        #expect(thrown == 0)
        #expect(kk_collection_size(custom) == 7)
        thrown = 99
        #expect(kk_collection_size_checked(custom, &thrown) == 7)
        #expect(thrown == 0)
    }

    @Test
    func checkedSizeForwardsOriginalGetterException() {
        let exception = runtimeAllocateException(message: "size")
        let receiver = makeSizeCollection(collectionSizeThrowingGetter, exception: exception)
        var thrown = 0
        #expect(kk_collection_size_checked(receiver, &thrown) == 0)
        #expect(thrown == exception)
    }
}

@Suite(.runtimeIsolation(.all))
struct RuntimeCheckedCollectionIsEmptyTests {
    @Test
    func successfulReadsClearThrownAndRespectAnIndependentOverride() {
        let receiver = makeSizeCollection(collectionSizeGetter)
        var thrown = 99
        #expect(kk_collection_isEmpty_checked(runtimeMakeListRaw([]), &thrown) == 1)
        #expect(thrown == 0)
        #expect(kk_collection_isEmpty_checked(receiver, &thrown) == 0)

        // The source method reports empty even though the size getter returns seven.
        let isEmpty: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { _, _ in 1 }
        _ = kk_object_register_itable_method(receiver, 0, RuntimeCollectionInterfaceSlots.Collection.isEmpty,
                                             unsafeBitCast(isEmpty, to: Int.self))
        thrown = 99
        #expect(kk_collection_isEmpty_checked(receiver, &thrown) == 1)
        #expect(thrown == 0)
        #expect(kk_collection_isEmpty(receiver) == 1)
    }

    @Test(arguments: [false, true])
    func forwardsOriginalExceptionWithoutRetryingSize(hasOverride: Bool) throws {
        let exception = runtimeAllocateIllegalStateException(message: "empty-stop")
        let receiver = makeSizeCollection(
            hasOverride ? collectionSizeGetter : collectionSizeThrowingGetter,
            exception: exception
        )
        if hasOverride {
            _ = kk_object_register_itable_method(receiver, 0, RuntimeCollectionInterfaceSlots.Collection.isEmpty,
                                                 unsafeBitCast(collectionSizeThrowingGetter, to: Int.self))
        }
        let box = try #require(tryCast(UnsafeMutableRawPointer(bitPattern: receiver)!, to: RuntimeObjectBox.self))
        var thrown = 99
        #expect(kk_collection_isEmpty_checked(receiver, &thrown) == 0)
        #expect(thrown == exception)
        #expect(box.elements[1] == 1)
    }
}

@Suite(.runtimeIsolation(.all))
struct RuntimeCheckedListSizeTests {
    @Test(arguments: [false, true])
    func sourceSizeWinsOverAttachedNativeBacking(backed: Bool) throws {
        let receiver = makeSizeCollection(collectionSizeGetter, withListBacking: backed)
        let box = try #require(tryCast(UnsafeMutableRawPointer(bitPattern: receiver)!, to: RuntimeObjectBox.self))
        var thrown = 99
        if backed {
            // Legacy entry points retain their backing-first ABI behavior.
            #expect(kk_list_size(receiver) == 1)
            #expect(kk_collection_size(receiver) == 1)
            #expect(kk_collection_size_checked(receiver, &thrown) == 1)
            #expect(box.elements[1] == 0)
        }
        #expect(kk_list_size_checked(receiver, &thrown) == 7)
        #expect(thrown == 0)
        #expect(box.elements[1] == 1)
    }

    @Test(arguments: [false, true])
    func sourceSizeForwardsOriginalExceptionWithoutFallback(backed: Bool) throws {
        let exception = runtimeAllocateIllegalStateException(message: "List.size")
        let receiver = makeSizeCollection(collectionSizeThrowingGetter, exception: exception, withListBacking: backed)
        let box = try #require(tryCast(UnsafeMutableRawPointer(bitPattern: receiver)!, to: RuntimeObjectBox.self))
        var thrown = 99
        #expect(kk_list_size_checked(receiver, &thrown) == 0)
        #expect(thrown == exception)
        #expect(box.elements[1] == 1)
    }

    @Test
    func nativeListAndViewPreserveCountAndRejectStaleView() throws {
        let list = registerRuntimeObject(RuntimeListBox(elements: [11, 13, 17]), typeID: arrayListRuntimeTypeID)
        var thrown = 99
        #expect(kk_list_size_checked(list, &thrown) == 3)
        #expect(thrown == 0)
        let view = kk_list_subList(list, 1, 3, &thrown)
        #expect(thrown == 0)
        #expect(kk_list_size_checked(view, &thrown) == 2)
        #expect(thrown == 0)
        _ = kk_mutable_list_add(list, 19, &thrown)
        #expect(thrown == 0)
        #expect(kk_list_size_checked(list, &thrown) == 4)
        #expect(thrown == 0)
        #expect(kk_list_size_checked(view, &thrown) == 0)
        let exception = try #require(runtimeThrowableBox(from: thrown))
        #expect(runtimeThrowableBoxHasExactType(exception, RuntimeConcurrentModificationExceptionBox.self))
    }

    @Test
    func missingSizeContractSignalsFailure() throws {
        let receiver = kk_object_new(0, 0)
        var thrown = 0
        #expect(kk_list_size_checked(receiver, &thrown) == 0)
        let exception = try #require(runtimeThrowableBox(from: thrown))
        #expect(runtimeThrowableBoxHasExactType(exception, RuntimeIllegalStateExceptionBox.self))
    }
}

// Normal source-defined Iterable.iterator implementations, using the same
// registered interface call ABI used by generated source classes.
private let sourceSetIterator: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { _, _ in
    kk_list_iterator(registerRuntimeObject(RuntimeSetBox(elements: [9, 7])))
}
private let sourceSetIteratorFailure: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { _, outThrown in
    runtimeSetThrown(outThrown, runtimeAllocateIllegalStateException(message: "custom iterator"))
    return 0
}

private func makeSourceIterable(
    iterator: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int,
    withListBacking: Bool = false,
    exception: Int? = nil
) -> Int {
    let receiver = kk_object_new(exception == nil ? 0 : 1, 0)
    if withListBacking {
        _ = kk_array_list_init(receiver)
        _ = kk_mutable_list_add(receiver, 3, nil)
    }
    if let exception, let ptr = UnsafeMutableRawPointer(bitPattern: receiver),
       let box = tryCast(ptr, to: RuntimeObjectBox.self) {
        box.elements[0] = exception
    }
    let iterableID = Int(runtimeStableNominalTypeID(fqName: "kotlin.collections.Iterable"))
    _ = kk_object_register_itable_iface(receiver, iterableID, 0)
    _ = kk_object_register_itable_method(receiver, 0, 0, unsafeBitCast(iterator, to: Int.self))
    return receiver
}

@Suite(.runtimeIsolation(.all))
struct RuntimeCheckedSetIteratorTests {
    @Test
    func checkedIteratorUsesSourceImplementationAndPropagatesException() {
        let custom = makeSourceIterable(iterator: sourceSetIterator)
        var thrown = 0
        let cursor = kk_set_iterator_checked(custom, &thrown)
        #expect(thrown == 0)
        #expect(kk_iterator_next(cursor, &thrown) == 9)
        #expect(thrown == 0)
        #expect(kk_iterator_next(cursor, &thrown) == 7)
        #expect(thrown == 0)
        #expect(kk_iterator_hasNext(cursor) == 0)

        let failing = makeSourceIterable(iterator: sourceSetIteratorFailure)
        #expect(kk_set_iterator_checked(failing, &thrown) == 0)
        #expect(thrown != 0)
    }

    @Test
    func checkedIteratorPreservesBuiltinSetOrder() throws {
        let set = registerRuntimeObject(RuntimeSetBox(elements: [7, 19]))
        var thrown = 0
        let cursor = kk_set_iterator_checked(set, &thrown)
        #expect(thrown == 0)
        #expect(kk_iterator_hasNext(cursor) != 0)
        #expect(kk_iterator_next(cursor, &thrown) == 7)
        #expect(thrown == 0)
        #expect(kk_iterator_hasNext(cursor) != 0)
        #expect(kk_iterator_next(cursor, &thrown) == 19)
        #expect(thrown == 0)
        #expect(kk_iterator_hasNext(cursor) == 0)
    }
}

private let sourceListIterator: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { _, _ in
    kk_list_iterator(runtimeMakeListRaw([9, 7]))
}

private let sourceListIteratorFailure: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { receiver, outThrown in
    if let ptr = UnsafeMutableRawPointer(bitPattern: receiver),
       let box = tryCast(ptr, to: RuntimeObjectBox.self) {
        runtimeSetThrown(outThrown, box.elements[0])
    }
    return 0
}

private let sourceBidirectionalIterator: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { _, _ in
    kk_list_listIterator(runtimeMakeListRaw([40]))
}

@Suite(.runtimeIsolation(.all))
struct RuntimeCheckedListIteratorTests {
    private func registerListIterator(
        _ receiver: Int,
        _ method: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int
    ) {
        let listID = Int(runtimeStableNominalTypeID(fqName: "kotlin.collections.List"))
        _ = kk_object_register_itable_iface(receiver, listID, 1)
        _ = kk_object_register_itable_method(
            receiver, 1, RuntimeCollectionInterfaceSlots.List.listIterator, unsafeBitCast(method, to: Int.self)
        )
    }

    @Test(arguments: [false, true])
    func listIteratorUsesItsOwnOverrideAndPreservesTheLegacyBackingCall(backed: Bool) {
        let custom = makeSourceIterable(iterator: sourceListIterator, withListBacking: backed)
        registerListIterator(custom, sourceBidirectionalIterator)
        var thrown = 99
        let cursor = kk_list_listIterator_checked(custom, &thrown)
        #expect(thrown == 0)
        #expect(kk_iterator_next(cursor, &thrown) == 40)
        #expect(kk_list_iterator_previous(cursor, &thrown) == 40)
        #expect(thrown == 0)
        let ordinary = kk_list_iterator_checked(custom, &thrown)
        #expect(kk_iterator_next(ordinary, &thrown) == 9)
        if backed {
            #expect(kk_iterator_next(kk_list_listIterator(custom), &thrown) == 3)
        }
    }

    @Test(arguments: [false, true])
    func listIteratorDoesNotFallBackWhenTheOverrideThrows(backed: Bool) {
        let failure = runtimeAllocateIllegalStateException(message: "list iterator")
        let custom = makeSourceIterable(iterator: sourceListIterator, withListBacking: backed, exception: failure)
        registerListIterator(custom, sourceListIteratorFailure)
        var thrown = 99
        #expect(kk_list_listIterator_checked(custom, &thrown) == 0)
        #expect(thrown == failure)
    }

    @Test
    func listIteratorFallsBackOnlyForNativeLists() throws {
        var thrown = 99
        let cursor = kk_list_listIterator_checked(runtimeMakeListRaw([17]), &thrown)
        #expect(thrown == 0)
        #expect(kk_iterator_next(cursor, &thrown) == 17)
        #expect(kk_list_iterator_previous(cursor, &thrown) == 17)
        #expect(thrown == 0)
        #expect(kk_list_listIterator_checked(kk_object_new(0, 0), &thrown) == 0)
        let exception = try #require(runtimeThrowableBox(from: thrown))
        #expect(runtimeThrowableBoxHasExactType(exception, RuntimeIllegalStateExceptionBox.self))
    }

    @Test(arguments: [false, true])
    func checkedIteratorUsesSourceOverrideEvenWithListBacking(backed: Bool) {
        let custom = makeSourceIterable(iterator: sourceListIterator, withListBacking: backed)
        var thrown = 99
        if backed {
            // Keep the public legacy ABI's historical backing-first behavior.
            let legacy = kk_list_iterator(custom)
            #expect(kk_iterator_next(legacy, &thrown) == 3)
        }
        let cursor = kk_list_iterator_checked(custom, &thrown)
        #expect(thrown == 0)
        #expect(kk_iterator_next(cursor, &thrown) == 9)
        #expect(thrown == 0)
        #expect(kk_iterator_next(cursor, &thrown) == 7)
        #expect(thrown == 0)
        #expect(kk_iterator_hasNext(cursor) == 0)
    }

    @Test(arguments: [false, true])
    func checkedIteratorForwardsOriginalThrownHandle(backed: Bool) {
        let exception = runtimeAllocateIllegalStateException(message: "custom iterator")
        let custom = makeSourceIterable(iterator: sourceListIteratorFailure, withListBacking: backed, exception: exception)
        var thrown = 99
        #expect(kk_list_iterator_checked(custom, &thrown) == 0)
        #expect(thrown == exception)
    }

    @Test
    func checkedIteratorPreservesNativeListOrderAndClearsThrowChannel() {
        let list = runtimeMakeListRaw([11, 13])
        var thrown = 99
        let iterator = kk_list_iterator_checked(list, &thrown)
        #expect(thrown == 0)
        #expect(kk_iterator_next(iterator, &thrown) == 11)
        #expect(thrown == 0)
        #expect(kk_iterator_next(iterator, &thrown) == 13)
        #expect(thrown == 0)
        #expect(kk_iterator_hasNext(iterator) == 0)
    }
}

private let checkedIterableID = runtimeStableNominalTypeID(fqName: "kotlin.collections.Iterable")
private let checkedIteratorID = runtimeStableNominalTypeID(fqName: "kotlin.collections.Iterator")

private let checkedSourceIterator: KKFunctionEntryPoint1 = { receiver, outThrown in
    let failure = kk_array_get(receiver, 1, nil)
    outThrown?.pointee = failure
    return kk_array_get(receiver, 0, nil)
}

private let checkedSourceHasNext: KKFunctionEntryPoint1 = { receiver, outThrown in
    let count = kk_array_get(receiver, 1, nil)
    let phase = kk_array_get(receiver, 3, nil)
    if phase == 2 && count == 1 {
        outThrown?.pointee = kk_array_get(receiver, 2, nil)
        return 0
    }
    outThrown?.pointee = 0
    return count < 2 ? 1 : 0
}

private let checkedSourceNext: KKFunctionEntryPoint1 = { receiver, outThrown in
    let count = kk_array_get(receiver, 1, nil)
    let phase = kk_array_get(receiver, 3, nil)
    if phase == 1 && count == 1 {
        outThrown?.pointee = kk_array_get(receiver, 2, nil)
        return 0
    }
    _ = kk_array_set(receiver, 1, count + 1, nil)
    outThrown?.pointee = 0
    return kk_array_get(receiver, 0, nil)
}

private func sourceIterable(value: Int, failure: Int, phase: Int) -> (Int, Int) {
    let iterator = kk_object_new(4, 0)
    _ = kk_array_set(iterator, 0, value, nil)
    _ = kk_array_set(iterator, 1, 0, nil)
    _ = kk_array_set(iterator, 2, failure, nil)
    _ = kk_array_set(iterator, 3, phase, nil)
    runtimeRegisterObjectType(rawValue: iterator, classID: checkedIteratorID)
    _ = kk_object_register_itable_iface(iterator, Int(checkedIteratorID), 0)
    _ = kk_object_register_itable_method(iterator, 0, 0, unsafeBitCast(checkedSourceHasNext, to: Int.self))
    _ = kk_object_register_itable_method(iterator, 0, 1, unsafeBitCast(checkedSourceNext, to: Int.self))
    let iterable = kk_object_new(2, 0)
    _ = kk_array_set(iterable, 0, iterator, nil)
    _ = kk_array_set(iterable, 1, phase == 3 ? failure : 0, nil)
    runtimeRegisterObjectType(rawValue: iterable, classID: checkedIterableID)
    _ = kk_object_register_itable_iface(iterable, Int(checkedIterableID), 0)
    _ = kk_object_register_itable_method(iterable, 0, 0, unsafeBitCast(checkedSourceIterator, to: Int.self))
    return (iterable, iterator)
}

@Suite(.runtimeIsolation(.all))
struct RuntimeCheckedCollectionConversionTests {
    @Test(arguments: [1, 2, 3])
    func checkedConversionsStopAtTheFailingIterableCallback(phase: Int) {
        let failure = kk_illegal_state_exception_new()
        var thrown = 123
        for call in [kk_collection_toList, kk_collection_toTypedArray, kk_collection_toMutableList, kk_collection_toArrayList] {
            let (iterable, iterator) = sourceIterable(value: 7, failure: failure, phase: phase)
            #expect(call(iterable, &thrown) == runtimeNullSentinelInt)
            #expect(thrown == failure)
            #expect(kk_array_get(iterator, 1, nil) == (phase == 3 ? 0 : 1))
        }
    }

    @Test
    func checkedConversionsCopyAllIterableValues() {
        var thrown = 123
        let (iterable, _) = sourceIterable(value: 7, failure: 0, phase: 0)
        #expect(runtimeTestListElements(kk_collection_toList(iterable, &thrown)) == [7, 7])
        #expect(thrown == 0)
        let (second, _) = sourceIterable(value: 7, failure: 0, phase: 0)
        let array = kk_collection_toTypedArray(second, &thrown)
        #expect(thrown == 0)
        #expect(kk_array_get(array, 0, nil) == 7)
        #expect(kk_array_get(array, 1, nil) == 7)
        for call in [kk_collection_toMutableList, kk_collection_toArrayList] {
            let (copySource, _) = sourceIterable(value: 7, failure: 0, phase: 0)
            let copy = call(copySource, &thrown)
            #expect(thrown == 0)
            #expect(runtimeTestListElements(copy) == [7, 7])
        }
        let (arrayListSource, _) = sourceIterable(value: 7, failure: 0, phase: 0)
        #expect(runtimeObjectTypeID(rawValue: kk_collection_toArrayList(arrayListSource, &thrown)) == arrayListRuntimeTypeID)
    }
}

private func sourceObject(_ fields: [Int]) -> Int {
    let raw = kk_object_new(fields.count, 0)
    let pointer = UnsafeMutableRawPointer(bitPattern: raw)!
    let box = tryCast(pointer, to: RuntimeObjectBox.self)!
    for (index, value) in fields.enumerated() { box.elements[index] = value }
    return raw
}

private func sourceObjectField(_ raw: Int, _ index: Int) -> Int {
    let pointer = UnsafeMutableRawPointer(bitPattern: raw)!
    return tryCast(pointer, to: RuntimeObjectBox.self)!.elements[index]
}

private let sourceMapPropertyValue: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { raw, thrown in
    thrown?.pointee = 0
    return sourceObjectField(raw, 0)
}

private let sourceEntryKey: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { raw, thrown in
    thrown?.pointee = 0
    return sourceObjectField(raw, 0)
}

private let sourceEntryValue: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { raw, thrown in
    thrown?.pointee = 0
    return sourceObjectField(raw, 1)
}

private let throwingMapPropertyValue: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { raw, thrown in
    thrown?.pointee = sourceObjectField(raw, 0)
    return 0
}

private let throwingEntryValue: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { raw, thrown in
    thrown?.pointee = sourceObjectField(raw, 1)
    return 0
}

@Suite(.runtimeIsolation(.gcOnly))
struct RuntimeMutableMapSourceInputTests {
    private func sourceMap(propertyValue: Int, methodSlot: Int = RuntimeCollectionInterfaceSlots.Map.entries, throwing: Bool = false) -> Int {
        let raw = sourceObject([propertyValue])
        let type = runtimeStableNominalTypeID(fqName: "kotlin.collections.Map")
        _ = kk_object_register_itable_iface(raw, Int(type), 0)
        _ = kk_object_register_itable_method(
            raw, 0, methodSlot, unsafeBitCast(throwing ? throwingMapPropertyValue : sourceMapPropertyValue, to: Int.self)
        )
        return raw
    }

    @Test
    func checkedKeysPreserveLiveViewAndPreferCustomGetterEvenWithBacking() throws {
        let backing = registerRuntimeObject(RuntimeMapBox(keys: [7, 8], values: [19, 20]))
        var thrown = 99
        let keys = kk_map_keys_checked(backing, &thrown)
        #expect(thrown == 0)
        #expect(kk_set_size(keys) == kk_set_size(kk_map_keys(backing)))
        #expect(kk_mutable_set_remove(keys, 7, &thrown) == 1)
        #expect(thrown == 0)
        #expect(kk_map_get(backing, 7) == runtimeNullSentinelInt)
        _ = kk_mutable_map_put(backing, 9, 21, &thrown)
        #expect(thrown == 0 && kk_set_contains(keys, 9) == 1)

        let orderedMap = RuntimeMapBox(keys: [9, 7], values: [1, 2])
        orderedMap.enableSorted(comparatorRaw: 0)
        let ordered = registerRuntimeObject(orderedMap)
        let orderedKeys = kk_map_keys_checked(ordered, &thrown)
        #expect(thrown == 0)
        #expect(runtimeObjectTypeID(rawValue: orderedKeys) == navigableSetRuntimeTypeID)
        #expect(runtimeObjectTypeID(rawValue: orderedKeys) == runtimeObjectTypeID(rawValue: kk_map_keys(ordered)))
        #expect(kk_set_size(orderedKeys) == 2)

        let customKeys = registerRuntimeObject(RuntimeSetBox(elements: [42]))
        let source = sourceMap(propertyValue: customKeys, methodSlot: RuntimeCollectionInterfaceSlots.Map.keys)
        #expect(kk_map_keys(source) == customKeys)
        let box = try #require(tryCast(UnsafeMutableRawPointer(bitPattern: source)!, to: RuntimeObjectBox.self))
        box.backingMapBox = RuntimeMapBox(keys: [7], values: [19])
        thrown = 99
        #expect(kk_map_keys_checked(source, &thrown) == customKeys)
        #expect(thrown == 0)
        #expect(kk_set_contains(kk_map_keys(source), 7) == 1)
    }

    @Test
    func checkedKeysForwardOriginalSourceGetterExceptionEvenWithBacking() throws {
        let exception = runtimeAllocateException(message: "keys")
        let source = sourceMap(propertyValue: exception, methodSlot: RuntimeCollectionInterfaceSlots.Map.keys, throwing: true)
        for hasBacking in [false, true] {
            if hasBacking {
                let box = try #require(tryCast(UnsafeMutableRawPointer(bitPattern: source)!, to: RuntimeObjectBox.self))
                box.backingMapBox = RuntimeMapBox(keys: [7], values: [19])
            }
            var thrown = 99
            #expect(kk_map_keys_checked(source, &thrown) == 0)
            #expect(thrown == exception)
        }
    }

    @Test
    func checkedValuesPreserveLiveViewDuplicateRemovalAndReadOnlyRepresentations() throws {
        let backing = registerRuntimeObject(RuntimeMapBox(keys: [1, 2], values: [10, 10]))
        var thrown = 99
        let values = kk_map_values_checked(backing, &thrown)
        #expect(thrown == 0)
        let view = try #require(runtimeListBox(from: values))
        #expect(view.isMapValuesView && view.elements == [10, 10])
        #expect(runtimeObjectTypeID(rawValue: values) == runtimeObjectTypeID(rawValue: kk_map_values(backing)))
        _ = kk_mutable_map_put(backing, 3, 30, &thrown)
        #expect(thrown == 0 && view.elements == [10, 10, 30])
        #expect(kk_unbox_bool(kk_mutable_collection_remove_throwing(values, 10, &thrown)) == 1)
        #expect(thrown == 0)
        #expect(runtimeMapBox(from: backing)?.keys == [2, 3])
        #expect(view.elements == [10, 30])

        let singleton = kk_map_of(runtimeTestMakeArray([1]), runtimeTestMakeArray([10]), 1)
        let singletonValues = kk_map_values_checked(singleton, &thrown)
        #expect(thrown == 0)
        #expect(runtimeSetBox(from: singletonValues)?.elements == [10])
        #expect(runtimeSetBox(from: singletonValues)?.isEffectivelyReadOnly == true)
        #expect(runtimeObjectTypeID(rawValue: singletonValues) == runtimeObjectTypeID(rawValue: kk_map_values(singleton)))

        let empty = kk_emptyMap()
        let emptyValues = kk_map_values_checked(empty, &thrown)
        #expect(thrown == 0)
        #expect(runtimeListBox(from: emptyValues)?.elements.isEmpty == true)
        #expect(runtimeObjectTypeID(rawValue: emptyValues) == runtimeObjectTypeID(rawValue: kk_map_values(empty)))
    }

    @Test
    func checkedValuesPreferCustomGetterAndRetainThrownIdentity() throws {
        let custom = registerRuntimeObject(RuntimeListBox(elements: [42]))
        let source = sourceMap(propertyValue: custom, methodSlot: RuntimeCollectionInterfaceSlots.Map.values)
        var thrown = 99
        #expect(kk_map_values(source) == custom)
        #expect(kk_map_values_checked(source, &thrown) == custom)
        #expect(thrown == 0)
        let box = try #require(tryCast(UnsafeMutableRawPointer(bitPattern: source)!, to: RuntimeObjectBox.self))
        box.backingMapBox = RuntimeMapBox(keys: [7], values: [19])
        #expect(kk_map_values_checked(source, &thrown) == custom)
        #expect(thrown == 0)
        // The historical ABI intentionally retains its backing-first behavior.
        #expect(runtimeListBox(from: kk_map_values(source))?.elements == [19])

        let exception = runtimeAllocateException(message: "values")
        let throwing = sourceMap(
            propertyValue: exception, methodSlot: RuntimeCollectionInterfaceSlots.Map.values, throwing: true
        )
        for hasBacking in [false, true] {
            if hasBacking {
                let throwingBox = try #require(tryCast(UnsafeMutableRawPointer(bitPattern: throwing)!, to: RuntimeObjectBox.self))
                throwingBox.backingMapBox = RuntimeMapBox(keys: [7], values: [19])
                #expect(runtimeListBox(from: kk_map_values(throwing))?.elements == [19])
            }
            thrown = 99
            #expect(kk_map_values_checked(throwing, &thrown) == 0)
            #expect(thrown == exception)
        }
    }

    @Test
    func putAllCopiesCustomMapAndCustomEntryGetters() throws {
        let entry = sourceObject([7, 9])
        let type = runtimeStableNominalTypeID(fqName: "kotlin.collections.Map.Entry")
        _ = kk_object_register_itable_iface(entry, Int(type), 0)
        _ = kk_object_register_itable_method(entry, 0, 0, unsafeBitCast(sourceEntryKey, to: Int.self))
        _ = kk_object_register_itable_method(entry, 0, 1, unsafeBitCast(sourceEntryValue, to: Int.self))
        let entries = registerRuntimeObject(RuntimeSetBox(elements: [entry]))
        let source = sourceMap(propertyValue: entries)
        let target = registerRuntimeObject(RuntimeMapBox(keys: [7], values: [1]))
        var thrown = 0
        #expect(kk_mutable_map_putAll(target, source, &thrown) == 0)
        #expect(thrown == 0)
        let map = try #require(runtimeMapBox(from: target))
        #expect(map.keys == [7])
        #expect(map.values == [9])
    }

    @Test(arguments: [1, 2, 3])
    func putAllPreservesTheCompletedPrefixAndOriginalIteratorFailure(phase: Int) throws {
        let failure = runtimeAllocateIllegalStateException(message: "entries failed")
        let entry = runtimeMapEntryNew(key: 7, value: 9)
        let (entries, iterator) = sourceIterable(value: entry, failure: failure, phase: phase)
        let source = sourceMap(propertyValue: entries)
        let target = registerRuntimeObject(RuntimeMapBox(keys: [1], values: [2]))
        var thrown = 99
        #expect(kk_mutable_map_putAll(target, source, &thrown) == 0)
        #expect(thrown == failure)
        let completed = phase == 3 ? 0 : 1
        #expect(kk_array_get(iterator, 1, nil) == completed)
        let map = try #require(runtimeMapBox(from: target))
        #expect(map.keys == (completed == 0 ? [1] : [1, 7]))
        #expect(map.values == (completed == 0 ? [2] : [2, 9]))
    }

    @Test
    func putAllPropagatesCustomMapGetterException() throws {
        let exception = kk_object_new(0, 0)
        let source = sourceMap(propertyValue: exception, throwing: true)
        let target = registerRuntimeObject(RuntimeMapBox(keys: [], values: []))
        var thrown = 0
        #expect(kk_mutable_map_putAll(target, source, &thrown) == 0)
        #expect(thrown == exception)
        #expect(runtimeMapBox(from: target)?.count == 0)
    }

    @Test
    func putAllCopiesCustomMapWithRuntimeEntries() throws {
        let backing = registerRuntimeObject(RuntimeMapBox(keys: [1, 3], values: [4, runtimeNullSentinelInt]))
        let source = sourceMap(propertyValue: kk_map_entries(backing))
        let target = registerRuntimeObject(RuntimeMapBox(keys: [], values: []))
        var thrown = 0
        _ = kk_mutable_map_putAll(target, source, &thrown)
        #expect(thrown == 0)
        let map = try #require(runtimeMapBox(from: target))
        #expect(map.keys == [1, 3])
        #expect(map.values == [4, runtimeNullSentinelInt])
    }

    @Test
    func putAllPropagatesCustomEntryGetterException() throws {
        let exception = kk_object_new(0, 0)
        let entry = sourceObject([7, exception])
        let type = runtimeStableNominalTypeID(fqName: "kotlin.collections.Map.Entry")
        _ = kk_object_register_itable_iface(entry, Int(type), 0)
        _ = kk_object_register_itable_method(entry, 0, 0, unsafeBitCast(sourceEntryKey, to: Int.self))
        _ = kk_object_register_itable_method(entry, 0, 1, unsafeBitCast(throwingEntryValue, to: Int.self))
        let source = sourceMap(propertyValue: registerRuntimeObject(RuntimeSetBox(elements: [entry])))
        let target = registerRuntimeObject(RuntimeMapBox(keys: [], values: []))
        var thrown = 0
        _ = kk_mutable_map_putAll(target, source, &thrown)
        #expect(thrown == exception)
        #expect(runtimeMapBox(from: target)?.count == 0)
    }

    @Test
    func putAllCopiesRuntimeMapIncludingSelfAndNull() throws {
        let target = registerRuntimeObject(RuntimeMapBox(keys: [1], values: [2]))
        let source = registerRuntimeObject(RuntimeMapBox(keys: [1, 3], values: [4, runtimeNullSentinelInt]))
        var thrown = 0
        _ = kk_mutable_map_putAll(target, source, &thrown)
        _ = kk_mutable_map_putAll(target, target, &thrown)
        #expect(thrown == 0)
        let map = try #require(runtimeMapBox(from: target))
        #expect(map.keys == [1, 3])
        #expect(map.values == [4, runtimeNullSentinelInt])

        thrown = 99
        #expect(kk_mutable_map_put(target, 1, 8, &thrown) == 4)
        #expect(thrown == 0)
        #expect(kk_mutable_map_put(target, 1, 4, nil) == 8)
        _ = kk_mutable_map_putAll(target, source, nil)
        _ = kk_mutable_map_putAll(target, target, nil)
        #expect(map.keys == [1, 3])
        #expect(map.values == [4, runtimeNullSentinelInt])
    }
}
