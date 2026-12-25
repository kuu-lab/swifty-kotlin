@testable import Runtime
import Testing

// Normal source-defined Iterable.iterator implementations, using the same
// registered interface call ABI used by generated source classes.
private let sourceSetIterator: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { _, _ in
    kk_list_iterator(registerRuntimeObject(RuntimeSetBox(elements: [9, 7])))
}
private let sourceSetIteratorFailure: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { _, outThrown in
    runtimeSetThrown(outThrown, runtimeAllocateIllegalStateException(message: "custom iterator"))
    return 0
}

private func makeSourceSet(
    iterator: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int
) -> Int {
    let receiver = kk_object_new(0, 0)
    let iterableID = Int(runtimeStableNominalTypeID(fqName: "kotlin.collections.Iterable"))
    _ = kk_object_register_itable_iface(receiver, iterableID, 0)
    _ = kk_object_register_itable_method(receiver, 0, 0, unsafeBitCast(iterator, to: Int.self))
    return receiver
}

@Suite(.runtimeIsolation(.all))
struct RuntimeCheckedSetIteratorTests {
    @Test
    func checkedIteratorUsesSourceImplementationAndPropagatesException() {
        let custom = makeSourceSet(iterator: sourceSetIterator)
        var thrown = 0
        let cursor = kk_set_iterator_checked(custom, &thrown)
        #expect(thrown == 0)
        #expect(kk_iterator_next(cursor, &thrown) == 9)
        #expect(thrown == 0)
        #expect(kk_iterator_next(cursor, &thrown) == 7)
        #expect(thrown == 0)
        #expect(kk_iterator_hasNext(cursor) == 0)

        let failing = makeSourceSet(iterator: sourceSetIteratorFailure)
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
