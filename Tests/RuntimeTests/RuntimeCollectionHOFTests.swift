#if canImport(Testing)
import Foundation
import Testing
@testable import Runtime

private final class HOFState: @unchecked Sendable {
    private let lock = NSLock()
    private var calls = 0
    private var sum = 0

    func reset() {
        lock.lock()
        calls = 0
        sum = 0
        lock.unlock()
    }

    func addCall() {
        lock.lock()
        calls += 1
        lock.unlock()
    }

    func addSum(_ value: Int) {
        lock.lock()
        sum += value
        lock.unlock()
    }

    func callsSnapshot() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return calls
    }

    func sumSnapshot() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return sum
    }
}

private let gHOFState = HOFState()


private let firstNonNullEvenTimesTen: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, value, _ in
    value % 2 == 0 ? value * 10 : runtimeNullSentinelInt
}

private let alwaysNullTransform: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, _, _ in
    runtimeNullSentinelInt
}


private let forEachCapture: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { closureRaw, value, outThrown in
    var thrown = 0
    let capture = kk_array_get(closureRaw, 0, &thrown)
    if thrown != 0 {
        outThrown?.pointee = thrown
        return 0
    }
    gHOFState.addSum(value + capture)
    return 0
}

private let anyGtTwoCounting: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, value, _ in
    gHOFState.addCall()
    return value > 2 ? 1 : 0
}

private let allLtThreeCounting: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, value, _ in
    gHOFState.addCall()
    return value < 3 ? 1 : 0
}


private let sortedByTens: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, value, _ in
    value / 10
}

private let sortBySelfStringValue: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, value, _ in
    // Return the string value itself for comparison
    // The sort function will use runtimeCompareValues to compare these values
    value
}


private let throwForMapDefault: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, _, outThrown in
    gHOFState.addCall()
    outThrown?.pointee = runtimeAllocateThrowable(message: "test map default throw")
    return 123
}

// Lambda that throws for collection HOF1 signature (closureRaw, value, outThrown) -> Int
private let throwingHOFLambda: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, _, outThrown in
    outThrown?.pointee = runtimeAllocateThrowable(message: "test HOF throw")
    return 0
}


private let identityMapValue: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, value, _ in
    value
}

private let firstNullableEvenTimesTen: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, value, _ in
    value.isMultiple(of: 2) ? value * 10 : runtimeNullSentinelInt
}

@Suite(.runtimeIsolation(.gcOnly, resetAdditionalState: { gHOFState.reset() }))
struct RuntimeCollectionHOFTests {
    @Test
    func testChunkedAndWindowedPreserveWindowOrderAndPartialBounds() {
        let source = runtimeTestMakeList([1, 2, 3, 4, 5])
        let identity = unsafeBitCast(identityMapValue, to: Int.self)
        let cases: [(Int, Int, Int, [[Int]])] = [
            (2, 2, 1, [[1, 2], [3, 4], [5]]),
            (3, 1, 0, [[1, 2, 3], [2, 3, 4], [3, 4, 5]]),
            (3, 2, 1, [[1, 2, 3], [3, 4, 5], [5]]),
            (2, 3, 1, [[1, 2], [4, 5]]),
            (Int.max, Int.max, 1, [[1, 2, 3, 4, 5]]),
            (2, Int.max, 0, [[1, 2]]),
        ]
        for (size, step, partial, expected) in cases {
            var thrown = 123
            let plain = kk_list_bridge_windowed(source, size, step, partial, &thrown)
            #expect(thrown == 0)
            #expect(runtimeTestListElements(plain).map(runtimeTestListElements) == expected)
            thrown = 123
            let transformed = kk_list_bridge_windowed_transform(source, size, step, partial, identity, 0, &thrown)
            #expect(thrown == 0)
            #expect(runtimeTestListElements(transformed).map(runtimeTestListElements) == expected)
        }
        for size in [1, 2, 5, Int.max] {
            var thrown = 123
            let expected = kk_list_bridge_windowed(source, size, size, 1, &thrown)
            #expect(thrown == 0)
            thrown = 123
            let chunks = kk_list_bridge_chunked(source, size, &thrown)
            #expect(thrown == 0)
            #expect(runtimeTestListElements(chunks).map(runtimeTestListElements)
                == runtimeTestListElements(expected).map(runtimeTestListElements))
            thrown = 123
            let transformed = kk_list_bridge_chunked_transform(source, size, identity, 0, &thrown)
            #expect(thrown == 0)
            #expect(runtimeTestListElements(transformed).map(runtimeTestListElements)
                == runtimeTestListElements(expected).map(runtimeTestListElements))
        }
        let empty = runtimeTestMakeList([])
        var thrown = 123
        #expect(runtimeTestListElements(kk_list_bridge_chunked(empty, 2, &thrown)).isEmpty)
        #expect(thrown == 0)
        #expect(runtimeTestListElements(kk_list_bridge_windowed_transform(empty, 2, 1, 1, identity, 0, &thrown)).isEmpty)
        #expect(thrown == 0)
    }

    @Test
    func testChunkedAndWindowedPreserveCallbackThrowAndShortCircuit() {
        let source = runtimeTestMakeList([1, 2, 3, 4, 5])
        let callback: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, value, outThrown in
            gHOFState.addCall()
            if gHOFState.callsSnapshot() == 2 {
                outThrown?.pointee = runtimeAllocateThrowable(message: "second window")
            }
            return value
        }
        let fn = unsafeBitCast(callback, to: Int.self)
        var thrown = 123
        let chunked = kk_list_bridge_chunked_transform(source, 2, fn, 0, &thrown)
        #expect(chunked == runtimeExceptionCaughtSentinel)
        #expect(throwableBox(from: thrown)?.message == "second window")
        #expect(gHOFState.callsSnapshot() == 2)
        gHOFState.reset()
        thrown = 123
        let windowed = kk_list_bridge_windowed_transform(source, 2, 2, 1, fn, 0, &thrown)
        #expect(windowed == runtimeExceptionCaughtSentinel)
        #expect(throwableBox(from: thrown)?.message == "second window")
        #expect(gHOFState.callsSnapshot() == 2)
    }

    @Test
    func testListWindowedRejectsNonPositiveSizeAndStep() {
        let source = runtimeTestMakeList([1, 2, 3])

        var thrown = 0
        _ = kk_list_bridge_windowed(source, 0, 1, 0, &thrown)
        #expect(thrown != 0)
        thrown = 0
        _ = kk_list_bridge_windowed(source, -1, 1, 0, &thrown)
        #expect(thrown != 0)
        thrown = 0
        _ = kk_list_bridge_windowed(source, 2, 0, 0, &thrown)
        #expect(thrown != 0)

        thrown = 0
        _ = kk_list_bridge_windowed_transform(
            source,
            0,
            1,
            0,
            unsafeBitCast(identityMapValue, to: Int.self),
            0,
            &thrown
        )
        #expect(thrown != 0)
    }


    @Test
    func testCaptureLambdaForForEach() {
        let source = runtimeTestMakeList([1, 2, 3])
        let closure = runtimeTestMakeArray([5])

        _ = kk_list_forEach(source, unsafeBitCast(forEachCapture, to: Int.self), closure, nil as UnsafeMutablePointer<Int>?)
        #expect(gHOFState.sumSnapshot() == 21)
    }

    @Test
    func sortedByEvaluatesKeysOnceInInputOrderAndPreservesStableTies() {
        let source = runtimeTestMakeList([22, 12, 21, 11, 23, 13])
        let trace = runtimeTestMakeArray([0, 0, 0, 0, 0, 0])
        let callback: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { closureRaw, value, outThrown in
            let index = gHOFState.callsSnapshot()
            gHOFState.addCall()
            _ = kk_array_set(closureRaw, index, value, outThrown)
            return kk_box_int(value / 10)
        }
        let fn = unsafeBitCast(callback, to: Int.self)
        var thrown = 123
        let sorted = kk_list_sortedBy(source, fn, trace, &thrown)
        #expect(thrown == 123)
        #expect(runtimeTestListElements(sorted) == [12, 11, 13, 22, 21, 23])
        #expect(runtimeTestListElements(source) == [22, 12, 21, 11, 23, 13])
        #expect(runtimeArrayBox(from: trace)?.elements == [22, 12, 21, 11, 23, 13])
        #expect(gHOFState.callsSnapshot() == 6)

        let empty = kk_list_sortedBy(runtimeTestMakeList([]), fn, trace, &thrown)
        #expect(runtimeTestListElements(empty).isEmpty)
        #expect(gHOFState.callsSnapshot() == 6)
        #expect(thrown == 123)
    }

    @Test
    func sortedByStopsOnThrowingKeyAndPreservesThrownHandle() {
        let source = runtimeTestMakeList([22, 12, 21, 11])
        let callback: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, value, outThrown in
            gHOFState.addCall()
            if gHOFState.callsSnapshot() == 2 {
                outThrown?.pointee = runtimeAllocateThrowable(message: "second sortedBy key")
            }
            return kk_box_int(value / 10)
        }
        var thrown = 123
        let sorted = kk_list_sortedBy(source, unsafeBitCast(callback, to: Int.self), 0, &thrown)
        #expect(sorted == runtimeExceptionCaughtSentinel)
        #expect(throwableBox(from: thrown)?.message == "second sortedBy key")
        #expect(gHOFState.callsSnapshot() == 2)
        #expect(runtimeTestListElements(source) == [22, 12, 21, 11])
    }

    @Test
    func testSortedByGroupsByTens() {
        let sorted = kk_list_sortedBy(runtimeTestMakeList([22, 12, 21, 11]), unsafeBitCast(sortedByTens, to: Int.self), 0, nil as UnsafeMutablePointer<Int>?)
        #expect(runtimeTestListElements(sorted) == [12, 11, 22, 21])
    }


    @Test
    func testIterableFirstNotNullOfReturnsFirstNonNullTransformResult() {
        var thrown = 0
        let listSource = runtimeTestMakeList([1, 2, 4])
        let listResult = kk_iterable_firstNotNullOf(
            listSource,
            unsafeBitCast(firstNonNullEvenTimesTen, to: Int.self),
            0,
            &thrown
        )

        #expect(listResult == 20)
        #expect(thrown == 0)

        let setSource = kk_set_of(runtimeTestMakeArray([1, 3, 4]), 3)
        let setResult = kk_iterable_firstNotNullOf(
            setSource,
            unsafeBitCast(firstNonNullEvenTimesTen, to: Int.self),
            0,
            &thrown
        )

        #expect(setResult == 40)
        #expect(thrown == 0)
    }

    @Test
    func testIterableFirstNotNullOfThrowsWhenEveryTransformResultIsNull() {
        var thrown = 0
        let source = runtimeTestMakeList([1, 3, 5])

        let result = kk_iterable_firstNotNullOf(
            source,
            unsafeBitCast(alwaysNullTransform, to: Int.self),
            0,
            &thrown
        )

        #expect(result == runtimeExceptionCaughtSentinel)
        #expect(thrown != 0)
    }


    @Test
    func testIterableFirstNotNullOfOrNullReturnsFirstNonNullTransformResult() {
        let source = runtimeTestMakeList([1, 2, 4])
        let result = kk_iterable_firstNotNullOfOrNull(
            source,
            unsafeBitCast(firstNullableEvenTimesTen, to: Int.self),
            0,
            nil
        )
        #expect(result == 20)

        let setSource = kk_set_of(runtimeTestMakeArray([4]), 1)
        let setResult = kk_iterable_firstNotNullOfOrNull(
            setSource,
            unsafeBitCast(firstNullableEvenTimesTen, to: Int.self),
            0,
            nil
        )
        #expect(setResult == 40)
    }

    @Test
    func testIterableFirstNotNullOfOrNullReturnsNullWhenEveryTransformResultIsNull() {
        let source = runtimeTestMakeList([1, 3, 5])
        let result = kk_iterable_firstNotNullOfOrNull(
            source,
            unsafeBitCast(alwaysNullTransform, to: Int.self),
            0,
            nil
        )
        #expect(result == runtimeNullSentinelInt)
    }

    @Test
    func testIterableFirstNotNullOfOrNullPropagatesThrowingLambda() {
        let source = runtimeTestMakeList([1, 2, 3])
        var thrown = 0

        let result = kk_iterable_firstNotNullOfOrNull(
            source,
            unsafeBitCast(throwingHOFLambda, to: Int.self),
            0,
            &thrown
        )

        #expect(result == runtimeExceptionCaughtSentinel)
        #expect(thrown != 0)
    }

    @Test
    func testIterableFirstNotNullOfOrNullAcceptsArrayReceiver() {
        let arraySource = runtimeTestMakeArray([1, 2, 4])
        let result = kk_iterable_firstNotNullOfOrNull(
            arraySource,
            unsafeBitCast(firstNullableEvenTimesTen, to: Int.self),
            0,
            nil
        )
        #expect(result == 20)

        let emptyArray = runtimeTestMakeArray([1, 3, 5])
        let nullResult = kk_iterable_firstNotNullOfOrNull(
            emptyArray,
            unsafeBitCast(alwaysNullTransform, to: Int.self),
            0,
            nil
        )
        #expect(nullResult == runtimeNullSentinelInt)
    }

    @Test
    func testSortedByWithStringKeyHandlesNonIntegerComparison() {
        let source = runtimeTestMakeList([makeRuntimeStringRaw("b"), makeRuntimeStringRaw("a"), makeRuntimeStringRaw("c")])

        let sorted = kk_list_sortedBy(
            source,
            unsafeBitCast(sortBySelfStringValue, to: Int.self),
            0,
            nil as UnsafeMutablePointer<Int>?
        )
        #expect(runtimeTestListElements(sorted).map(runtimeTestStringValue) == ["a", "b", "c"])
    }


    @Test
    func testIterableAnyShortCircuitsAcrossCollectionKindsAndNoArgOverload() {
        let listSource = runtimeTestMakeList([1, 2, 3, 4])

        gHOFState.reset()
        #expect(kk_iterable_any(listSource, unsafeBitCast(anyGtTwoCounting, to: Int.self), 0, nil) == 1)
        #expect(gHOFState.callsSnapshot() == 3)

        let setSource = kk_set_of(runtimeTestMakeArray([1, 2]), 2)
        gHOFState.reset()
        #expect(kk_iterable_any(setSource, unsafeBitCast(anyGtTwoCounting, to: Int.self), 0, nil) == 0)
        #expect(gHOFState.callsSnapshot() == 2)

        #expect(kk_iterable_any(listSource, 0, 0, nil) == 1)
        #expect(kk_iterable_any(runtimeTestMakeList([]), 0, 0, nil) == 0)
    }

    @Test
    func testIterableAnyPropagatesThrowingLambda() {
        let source = runtimeTestMakeList([1])
        var thrown = 0

        let result = kk_iterable_any(source, unsafeBitCast(throwingHOFLambda, to: Int.self), 0, &thrown)

        #expect(result == runtimeExceptionCaughtSentinel)
        #expect(thrown != 0)
    }

    @Test
    func testIterableAllShortCircuitsAcrossCollectionKinds() {
        let listSource = runtimeTestMakeList([1, 2, 3, 4])

        gHOFState.reset()
        #expect(kk_iterable_all(listSource, unsafeBitCast(allLtThreeCounting, to: Int.self), 0, nil) == 0)
        #expect(gHOFState.callsSnapshot() == 3)

        let setSource = kk_set_of(runtimeTestMakeArray([1, 2]), 2)
        gHOFState.reset()
        #expect(kk_iterable_all(setSource, unsafeBitCast(allLtThreeCounting, to: Int.self), 0, nil) == 1)
        #expect(gHOFState.callsSnapshot() == 2)

        gHOFState.reset()
        #expect(kk_iterable_all(runtimeTestMakeList([]), unsafeBitCast(allLtThreeCounting, to: Int.self), 0, nil) == 1)
        #expect(gHOFState.callsSnapshot() == 0)
    }

    @Test
    func testIterableAllPropagatesThrowingLambda() {
        let source = runtimeTestMakeList([1])
        var thrown = 0

        let result = kk_iterable_all(source, unsafeBitCast(throwingHOFLambda, to: Int.self), 0, &thrown)

        #expect(result == runtimeExceptionCaughtSentinel)
        #expect(thrown != 0)
    }


    @Test
    func testCollectionToListCopiesListAndSetElements() {
        let listSource = runtimeTestMakeList([1, 2, 3])
        let listCopy = kk_collection_toList(listSource)
        #expect(runtimeTestListElements(listCopy) == [1, 2, 3])
        #expect(runtimeTestListElements(listSource) == [1, 2, 3])

        let setSource = registerRuntimeObject(RuntimeSetBox(elements: [3, 1, 2]))
        #expect(runtimeTestListElements(kk_collection_toList(setSource)) == [3, 1, 2])
    }


    @Test
    func testMapViewsMaterializeDuplicateKeyUpdatesInOrder() {
        let keys = runtimeTestMakeArray([1, 2, 1])
        let values = runtimeTestMakeArray([10, 21, 32])
        let map = kk_map_of(keys, values, 3)

        let entries = setElements(kk_map_entries(map))
        #expect(entries.count == 2)
        #expect(entries.map { kk_pair_first($0) } == mapKeys(map))
        #expect(entries.map { kk_pair_second($0) } == mapValues(map))
        #expect(setElements(kk_map_keys(map)) == [1, 2])
        #expect(runtimeTestListElements(kk_map_values(map)) == [32, 21])
    }

    @Test
    func testHashMapIsEmptyReflectsMutations() {
        let map = kk_hash_map_of(0, 0, 0)
        var thrown = 0
        _ = kk_mutable_map_put(map, 1, 10, &thrown)

        #expect(thrown == 0)
        #expect(kk_unbox_bool(kk_map_is_empty(map)) == 0)
    }

    @Test
    func testMapOfPairsNormalizesLinkedFactorySpreadEntries() {
        // KSP-954 / KUU-646: linkedMapOf(*pairs) lowers to
        // __kk_linked_hash_map_of_pairs with the spread varargs packed into a
        // single Pair array.
        let pairs = runtimeTestMakeArray([
            kk_pair_new(1, 10),
            kk_pair_new(2, 20),
            kk_pair_new(1, 30),
        ])
        let map = kk_linked_hash_map_of_pairs(pairs, 3)

        #expect(mapKeys(map) == [1, 2])
        #expect(mapValues(map) == [30, 20])
    }


    @Test
    func testMapImplicitDefaultPropagatesThrowingDefaultLambda() {
        let map = registerRuntimeObject(RuntimeMapBox(keys: [], values: []))
        let defaulted = kk_map_withDefault(map, unsafeBitCast(throwForMapDefault, to: Int.self), 0)

        gHOFState.reset()
        var thrown = 0
        let result = kk_map_implicit_default(defaulted, 1, &thrown)

        #expect(gHOFState.callsSnapshot() == 1)
        #expect(result == runtimeExceptionCaughtSentinel)
        #expect(thrown != 0)
    }

    @Test
    func testMutableMapPutAllNormalizesCorruptedTargetEntryArrays() {
        let target = registerRuntimeObject(RuntimeMapBox(keys: [1, 2], values: [10]))
        let source = registerRuntimeObject(RuntimeMapBox(keys: [2, 3], values: [20, 30]))

        _ = kk_mutable_map_putAll(target, source, nil)

        #expect(mapKeys(target) == [1, 2, 3])
        #expect(mapValues(target) == [10, 20, 30])
    }

    @Test
    func testMutableSetAddAllAcceptsSetInput() {
        let target = registerRuntimeObject(RuntimeSetBox(elements: [1, 2]))
        let source = registerRuntimeObject(RuntimeSetBox(elements: [2, 3, 4]))

        let modified = kk_mutable_set_addAll(target, source)

        #expect(kk_unbox_bool(modified) == 1)
        #expect(setElements(target) == [1, 2, 3, 4])
    }

    @Test
    func testMutableCollectionAddHandlesListAndSetTargets() {
        let listTarget = runtimeTestMakeList([1, 2])

        #expect(kk_unbox_bool(kk_mutable_collection_add(listTarget, 3)) == 1)
        #expect(runtimeTestListElements(listTarget) == [1, 2, 3])

        let setTarget = registerRuntimeObject(RuntimeSetBox(elements: [1, 2]))

        #expect(kk_unbox_bool(kk_mutable_collection_add(setTarget, 2)) == 0)
        #expect(kk_unbox_bool(kk_mutable_collection_add(setTarget, 3)) == 1)
        #expect(setElements(setTarget) == [1, 2, 3])
    }

    private func exerciseThrowingMutableCollectionBridges(target: Int, readElements: (Int) -> [Int]) {
        var thrown = 99
        #expect(kk_unbox_bool(kk_mutable_collection_add_throwing(target, 3, &thrown)) == 1)
        #expect(thrown == 0)
        thrown = 99
        #expect(kk_unbox_bool(kk_mutable_collection_remove_throwing(target, 2, &thrown)) == 1)
        #expect(thrown == 0)
        #expect(kk_unbox_bool(kk_mutable_collection_remove_throwing(target, 99, &thrown)) == 0)
        thrown = 99
        #expect(kk_unbox_bool(kk_mutable_collection_addAll_throwing(target, runtimeTestMakeList([4, 5]), &thrown)) == 1)
        #expect(thrown == 0)
        #expect(kk_unbox_bool(kk_mutable_collection_addAll_throwing(target, runtimeTestMakeList([]), &thrown)) == 0)
        thrown = 99
        #expect(kk_unbox_bool(kk_mutable_collection_removeAll_throwing(target, runtimeTestMakeList([1]), &thrown)) == 1)
        #expect(thrown == 0)
        thrown = 99
        #expect(kk_unbox_bool(kk_mutable_collection_retainAll_throwing(target, runtimeTestMakeList([3, 4]), &thrown)) == 1)
        #expect(thrown == 0)
        #expect(kk_unbox_bool(kk_mutable_collection_retainAll_throwing(target, runtimeTestMakeList([3, 4]), &thrown)) == 0)
        #expect(readElements(target) == [3, 4])
        thrown = 99
        #expect(kk_mutable_collection_clear_throwing(target, &thrown) == 0)
        #expect(thrown == 0)
        #expect(readElements(target).isEmpty)
    }

    @Test
    func testThrowingMutableCollectionBridgesPreserveListBoxMutations() {
        let target = runtimeTestMakeList([1, 2])
        exerciseThrowingMutableCollectionBridges(target: target, readElements: runtimeTestListElements)
    }

    @Test
    func testThrowingMutableCollectionBridgesPreserveSetBoxMutations() {
        let target = registerRuntimeObject(RuntimeSetBox(elements: [1, 2]))
        exerciseThrowingMutableCollectionBridges(target: target, readElements: setElements)
    }

    @Test
    func testMutableCollectionRemoveAndClearHandleListAndSetTargets() {
        let listTarget = runtimeTestMakeList([1, 2, 3])

        #expect(kk_unbox_bool(kk_mutable_collection_remove(listTarget, 2)) == 1)
        #expect(kk_unbox_bool(kk_mutable_collection_remove(listTarget, 9)) == 0)
        #expect(runtimeTestListElements(listTarget) == [1, 3])
        #expect(kk_mutable_collection_clear(listTarget) == 0)
        #expect(runtimeTestListElements(listTarget) == [])

        let setTarget = registerRuntimeObject(RuntimeSetBox(elements: [1, 2]))

        #expect(kk_unbox_bool(kk_mutable_collection_remove(setTarget, 1)) == 1)
        #expect(kk_unbox_bool(kk_mutable_collection_remove(setTarget, 1)) == 0)
        #expect(setElements(setTarget) == [2])
        #expect(kk_mutable_collection_clear(setTarget) == 0)
        #expect(setElements(setTarget) == [])
    }

    @Test
    func testMutableCollectionBulkRemovalHandlesListAndSetTargets() {
        let listTarget = runtimeTestMakeList([1, 2, 3, 2])

        #expect(kk_unbox_bool(kk_mutable_collection_removeAll(listTarget, runtimeTestMakeList([2]))) == 1)
        #expect(runtimeTestListElements(listTarget) == [1, 3])
        #expect(kk_unbox_bool(kk_mutable_collection_retainAll(listTarget, runtimeTestMakeList([3, 4]))) == 1)
        #expect(runtimeTestListElements(listTarget) == [3])
        #expect(kk_unbox_bool(kk_mutable_collection_retainAll(listTarget, runtimeTestMakeList([3, 4]))) == 0)

        let setTarget = registerRuntimeObject(RuntimeSetBox(elements: [1, 2, 3]))

        #expect(kk_unbox_bool(kk_mutable_collection_removeAll(setTarget, runtimeTestMakeList([1]))) == 1)
        #expect(setElements(setTarget) == [2, 3])
        #expect(kk_unbox_bool(kk_mutable_collection_retainAll(setTarget, runtimeTestMakeList([3]))) == 1)
        #expect(setElements(setTarget) == [3])
        #expect(kk_unbox_bool(kk_mutable_collection_retainAll(setTarget, runtimeTestMakeList([3]))) == 0)
    }

    @Test
    func testCollectionAndIterableToMutableListCopyElements() {
        let listSource = runtimeTestMakeList([1, 2, 3])
        let collectionCopy = kk_collection_toMutableList(listSource)

        #expect(runtimeTestListElements(collectionCopy) == [1, 2, 3])
        #expect(kk_unbox_bool(kk_mutable_list_add(collectionCopy, 4, nil)) == 1)
        #expect(runtimeTestListElements(listSource) == [1, 2, 3])
        #expect(runtimeTestListElements(collectionCopy) == [1, 2, 3, 4])

        let setSource = registerRuntimeObject(RuntimeSetBox(elements: [3, 1, 2]))
        let iterableCopy = kk_collection_toMutableList(setSource)

        #expect(runtimeTestListElements(iterableCopy) == [3, 1, 2])
        #expect(kk_unbox_bool(kk_mutable_list_add(iterableCopy, 9, nil)) == 1)
        #expect(setElements(setSource) == [3, 1, 2])
        #expect(runtimeTestListElements(iterableCopy) == [3, 1, 2, 9])
    }

    @Test
    func testIterableToMutableSetDeduplicatesAndCopiesElements() {
        let listSource = runtimeTestMakeList([3, 1, 2, 1])
        let listCopy = kk_iterable_toMutableSet(listSource)

        #expect(setElements(listCopy) == [3, 1, 2])
        #expect(kk_unbox_bool(kk_mutable_set_add(listCopy, 9, nil)) == 1)
        #expect(runtimeTestListElements(listSource) == [3, 1, 2, 1])
        #expect(setElements(listCopy) == [3, 1, 2, 9])

        let setSource = registerRuntimeObject(RuntimeSetBox(elements: [2, 3, 2, 1]))
        let setCopy = kk_iterable_toMutableSet(setSource)

        #expect(setElements(setCopy) == [2, 3, 1])
        #expect(kk_unbox_bool(kk_mutable_set_add(setCopy, 4, nil)) == 1)
        #expect(setElements(setSource) == [2, 3, 2, 1])
        #expect(setElements(setCopy) == [2, 3, 1, 4])
    }

    @Test
    func testCollectionToTypedArrayCopiesListAndSetElements() {
        let listSource = runtimeTestMakeList([1, 2, 3])
        let listArray = kk_collection_toTypedArray(listSource)

        #expect(arrayElements(listArray) == [1, 2, 3])
        runtimeArrayBox(from: listArray)?.elements[0] = 9
        #expect(runtimeTestListElements(listSource) == [1, 2, 3])
        #expect(arrayElements(listArray) == [9, 2, 3])

        let setSource = registerRuntimeObject(RuntimeSetBox(elements: [3, 1, 2]))

        #expect(arrayElements(kk_collection_toTypedArray(setSource)) == [3, 1, 2])
    }

    @Test
    func testBoolAbiForCollectionHelpersReturnsRaw() {
        let source = runtimeTestMakeList([1, 2, 3])
        #expect(kk_unbox_bool(kk_list_is_empty(source)) == 0)
        #expect(kk_unbox_bool(kk_list_is_empty(runtimeTestMakeList([]))) == 1)

        let set = kk_set_of(runtimeTestMakeArray([1, 2, 3]), 3)
        #expect(kk_unbox_bool(kk_set_contains(set, 2)) == 1)
        #expect(kk_unbox_bool(kk_set_contains(set, 9)) == 0)

        let keys = runtimeTestMakeArray([1, 2])
        let values = runtimeTestMakeArray([10, 20])
        let map = kk_map_of(keys, values, 2)
        #expect(kk_unbox_bool(kk_map_is_empty(map)) == 0)
        #expect(kk_unbox_bool(kk_map_is_empty(kk_map_of(0, 0, 0))) == 1)
    }


    private func arrayElements(_ arrayRaw: Int) -> [Int] {
        guard let array = runtimeArrayBox(from: arrayRaw) else {
            return []
        }
        return array.elements
    }

    private func setElements(_ setRaw: Int) -> [Int] {
        guard let set = runtimeSetBox(from: setRaw) else {
            return []
        }
        return set.elements
    }

    private func mapValues(_ mapRaw: Int) -> [Int] {
        runtimeMapBox(from: mapRaw)?.values ?? []
    }

    private func mapKeys(_ mapRaw: Int) -> [Int] {
        let iterator = kk_map_iterator(mapRaw)
        var keys: [Int] = []
        while kk_map_iterator_hasNext(iterator) != 0 {
            keys.append(kk_map_iterator_next(iterator))
        }
        return keys
    }

    private func makeRuntimeStringRaw(_ value: String) -> Int {
        value.withCString { cstr in
            cstr.withMemoryRebound(to: UInt8.self, capacity: max(1, value.utf8.count)) { ptr in
                Int(bitPattern: kk_string_from_utf8(ptr, Int32(value.utf8.count)))
            }
        }
    }


}
#endif
