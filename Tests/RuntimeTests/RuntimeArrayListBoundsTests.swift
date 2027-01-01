#if canImport(Testing)
import Testing
@testable import Runtime

@Suite
struct RuntimeArrayBoundsTests {
    private func makeMutableList(_ elements: [Int]) -> Int {
        let array = kk_array_new(elements.count)
        var thrown = 0
        for (index, element) in elements.enumerated() {
            let setResult = kk_array_set(array, index, element, &thrown)
            #expect(setResult == element)
            #expect(thrown == 0)
        }
        return kk_collection_toMutableList(kk_list_of(array, elements.count))
    }

    @Test
    func testArrayGetAndSetInBounds() {
        let array = kk_array_new(2)
        #expect(array != 0)

        var outThrown = -1
        #expect(kk_array_set(array, 1, 42, &outThrown) == 42)
        #expect(outThrown == 0)

        outThrown = -1
        #expect(kk_array_get(array, 1, &outThrown) == 42)
        #expect(outThrown == 0)
    }

    /// kk_array_get_inbounds must read a single element, not materialise the
    /// whole backing store per access: it is the hot path for object field
    /// reads, and copying made every read O(size). A quadratic implementation
    /// turns this scan into ~10^10 element copies and never finishes.
    @Test
    func testArrayGetInboundsIsConstantTimePerElement() {
        let count = 100_000
        let array = kk_array_new(count)
        var outThrown = 0
        for index in 0..<count {
            #expect(kk_array_set(array, index, index * 2, &outThrown) == index * 2)
        }

        var sum = 0
        for index in 0..<count {
            sum += kk_array_get_inbounds(array, index)
        }
        #expect(sum == count * (count - 1))
    }

    @Test
    func testArrayOutOfBoundsSetsThrownChannel() {
        let array = kk_array_new(1)
        #expect(array != 0)

        var outThrown = 0
        #expect(kk_array_get(array, 5, &outThrown) == 0)
        #expect(outThrown != 0)
    }

    @Test
    func testMutableListAddAtUsesThrownChannelForBoundsErrors() throws {
        let list = makeMutableList([10, 20])
        var outThrown = -1

        #expect(kk_mutable_list_add_at(list, 1, 15, &outThrown) == 0)
        #expect(outThrown == 0)
        #expect(runtimeListBox(from: list)?.elements == [10, 15, 20])

        outThrown = -1
        #expect(kk_mutable_list_add_at(list, 99, 30, &outThrown) == 0)
        #expect(outThrown != 0)
        #expect(runtimeListBox(from: list)?.elements == [10, 15, 20])
        let box = try #require(runtimeThrowableBox(from: outThrown))
        #expect(runtimeThrowableBoxHasExactType(box, RuntimeIndexOutOfBoundsExceptionBox.self))
    }

    @Test
    func testMutableListAddAllAtUsesThrownChannelForBoundsErrors() throws {
        let list = makeMutableList([10, 20])
        let source = makeMutableList([30])
        var outThrown = -1

        #expect(kk_mutable_list_addAll_at(list, 99, source, &outThrown) == 0)
        #expect(outThrown != 0)
        #expect(runtimeListBox(from: list)?.elements == [10, 20])
        let box = try #require(runtimeThrowableBox(from: outThrown))
        #expect(runtimeThrowableBoxHasExactType(box, RuntimeIndexOutOfBoundsExceptionBox.self))
    }

    @Test
    func testMutableListSetUsesThrownChannelForBoundsErrors() throws {
        let list = makeMutableList([10, runtimeNullSentinelInt, 30])
        var outThrown = -1

        #expect(kk_mutable_list_set(list, 1, 25, &outThrown) == runtimeNullSentinelInt)
        #expect(outThrown == 0)
        #expect(runtimeListBox(from: list)?.elements == [10, 25, 30])

        outThrown = -1
        #expect(kk_mutable_list_set(list, 99, 40, &outThrown) == 0)
        #expect(outThrown != 0)
        #expect(runtimeListBox(from: list)?.elements == [10, 25, 30])
        let box = try #require(runtimeThrowableBox(from: outThrown))
        #expect(runtimeThrowableBoxHasExactType(box, RuntimeIndexOutOfBoundsExceptionBox.self))
    }

    @Test
    func testMutableListRemoveFirstOrNullRemovesHeadOrReturnsNull() {
        let list = makeMutableList([10, 20])

        #expect(kk_mutable_list_removeFirstOrNull(list) == 10)
        #expect(runtimeListBox(from: list)?.elements == [20])
        #expect(kk_mutable_list_removeFirstOrNull(list) == 20)
        #expect(runtimeListBox(from: list)?.elements == [])
        #expect(kk_mutable_list_removeFirstOrNull(list) == runtimeNullSentinelInt)
        #expect(runtimeListBox(from: list)?.elements == [])
    }

    @Test
    func testMutableListRemoveLastOrNullRemovesTailOrReturnsNull() {
        let list = makeMutableList([10, 20])

        #expect(kk_mutable_list_removeLastOrNull(list) == 20)
        #expect(runtimeListBox(from: list)?.elements == [10])
        #expect(kk_mutable_list_removeLastOrNull(list) == 10)
        #expect(runtimeListBox(from: list)?.elements == [])
        #expect(kk_mutable_list_removeLastOrNull(list) == runtimeNullSentinelInt)
        #expect(runtimeListBox(from: list)?.elements == [])
    }

    @Test
    func testSharedArrayRuntimePreservesUShortPayloads() {
        let array = kk_array_new(3)
        #expect(array != 0)

        var outThrown = -1
        #expect(kk_array_set(array, 0, 0, &outThrown) == 0)
        #expect(outThrown == 0)

        outThrown = -1
        #expect(kk_array_set(array, 1, 1, &outThrown) == 1)
        #expect(outThrown == 0)

        outThrown = -1
        #expect(kk_array_set(array, 2, 65535, &outThrown) == 65535)
        #expect(outThrown == 0)

        outThrown = -1
        #expect(kk_array_get(array, 0, &outThrown) == 0)
        #expect(outThrown == 0)

        outThrown = -1
        #expect(kk_array_get(array, 1, &outThrown) == 1)
        #expect(outThrown == 0)

        outThrown = -1
        #expect(kk_array_get(array, 2, &outThrown) == 65535)
        #expect(outThrown == 0)
    }
}
#endif

#if canImport(Testing)
import Testing
@testable import Runtime

@Suite(.serialized)
struct RuntimeListBoundsTests {
    @Test
    func listGetOutOfBoundsSetsIndexException() throws {
        let list = runtimeTestMakeList([1])
        var thrown = 0

        #expect(kk_list_get(list, 5, &thrown) == 0)
        let box = try requireThrownBox(thrown)
        #expect(box.exceptionFQName == "kotlin.IndexOutOfBoundsException")
    }

    @Test
    func mutableListRemoveAtOutOfBoundsSetsIndexException() throws {
        let list = runtimeTestMakeList([1, 2])
        var thrown = 0

        #expect(kk_mutable_list_removeAt(list, 9, &thrown) == 0)
        let box = try requireThrownBox(thrown)
        #expect(box.exceptionFQName == "kotlin.IndexOutOfBoundsException")
    }

    @Test
    func listIteratorNextPastEndSetsNoSuchElementException() throws {
        let iterator = kk_list_iterator(runtimeTestMakeList([1]))
        #expect(kk_list_iterator_next(iterator) == 1)

        var thrown = 0
        #expect(kk_list_iterator_next(iterator, &thrown) == 0)
        let box = try requireThrownBox(thrown)
        #expect(box.exceptionFQName == "kotlin.NoSuchElementException")
    }

    @Test
    func genericIteratorNextPastEndSetsNoSuchElementException() throws {
        let iterator = kk_list_iterator(runtimeTestMakeList([1]))
        var thrown = 0
        #expect(kk_iterator_next(iterator, &thrown) == 1)
        #expect(thrown == 0)

        #expect(kk_iterator_next(iterator, &thrown) == 0)
        let box = try requireThrownBox(thrown)
        #expect(box.exceptionFQName == "kotlin.NoSuchElementException")
    }

    @Test
    func rangeIteratorNextPastEndSetsNoSuchElementException() throws {
        let iterator = kk_range_iterator(kk_op_rangeTo(7, 7), nil)
        var thrown = 0
        #expect(kk_unbox_int(kk_iterator_next(iterator, &thrown)) == 7)
        #expect(thrown == 0)

        #expect(kk_iterator_next(iterator, &thrown) == 0)
        let box = try requireThrownBox(thrown)
        #expect(box.exceptionFQName == "kotlin.NoSuchElementException")
    }

    @Test
    func rangeIteratorNextZeroElementThenPastEndThrows() throws {
        let iterator = kk_range_iterator(kk_op_rangeTo(0, 0), nil)
        var thrown = 0
        #expect(kk_unbox_int(kk_iterator_next(iterator, &thrown)) == 0)
        #expect(thrown == 0)

        #expect(kk_iterator_next(iterator, &thrown) == 0)
        let box = try requireThrownBox(thrown)
        #expect(box.exceptionFQName == "kotlin.NoSuchElementException")
    }

    @Test
    func mapIteratorNextPastEndSetsNoSuchElementException() throws {
        let keys = kk_array_new(1)
        let values = kk_array_new(1)
        var thrown = 0
        _ = kk_array_set(keys, 0, 11, &thrown)
        #expect(thrown == 0)
        _ = kk_array_set(values, 0, 22, &thrown)
        #expect(thrown == 0)
        let iterator = kk_map_iterator(kk_map_of(keys, values, 1))
        #expect(kk_map_iterator_next(iterator, &thrown) == 11)
        #expect(thrown == 0)

        #expect(kk_map_iterator_next(iterator, &thrown) == 0)
        let box = try requireThrownBox(thrown)
        #expect(box.exceptionFQName == "kotlin.NoSuchElementException")
    }
}
#endif

#if canImport(Testing)
import Foundation

private func makeFrozenListForBoundsTests(_ elements: [Int]) -> Int {
    let arrayRaw = kk_array_new(elements.count)
    for (index, value) in elements.enumerated() {
        var thrown = 0
        _ = kk_array_set(arrayRaw, index, value, &thrown)
        #expect(thrown == 0)
    }
    return kk_list_of(arrayRaw, elements.count)
}

@Suite(.serialized)
struct RuntimeCollectionChunkedTests {
    @Test
    func testChunkedRejectsNonPositiveSizes() {
        let source = makeFrozenListForBoundsTests([1, 2, 3])

        for size in [0, -2] {
            var thrown = 0
            let result = kk_list_bridge_chunked(source, size, &thrown)

            #expect(result == runtimeExceptionCaughtSentinel)
            let throwable = throwableBox(from: thrown)
            #expect(throwable?.exceptionFQName == "kotlin.IllegalArgumentException")
            #expect(throwable?.message == "size \(size) must be greater than zero.")
        }
    }

    @Test
    func testChunkedTransformRejectsNonPositiveSizesBeforeInvokingTransform() {
        let source = makeFrozenListForBoundsTests([1, 2, 3])

        for size in [0, -2] {
            var thrown = 0
            let result = kk_list_bridge_chunked_transform(source, size, 0, 0, &thrown)

            #expect(result == runtimeExceptionCaughtSentinel)
            let throwable = throwableBox(from: thrown)
            #expect(throwable?.exceptionFQName == "kotlin.IllegalArgumentException")
            #expect(throwable?.message == "size \(size) must be greater than zero.")
        }
    }

}

private let exceptionID = 12345

private let lambdaThatThrows: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, _, outThrown in
    outThrown?.pointee = exceptionID
    return 0
}

@Suite(.serialized)
struct RuntimeCollectionHOFThrowTests {
    @Test
    func testListForEachThrows() {
        let array = kk_array_new(1)
        var thrown = 0
        _ = kk_array_set(array, 0, 1, &thrown)
        let list = kk_list_of(array, 1)

        var outThrown = 0
        let result = kk_list_forEach(list, unsafeBitCast(lambdaThatThrows, to: Int.self), 0, &outThrown)

        #expect(outThrown == exceptionID)
        #expect(result == runtimeExceptionCaughtSentinel)
    }
}
#endif

#if canImport(Testing)

@Suite
struct RuntimeCollectionRequireNoNullsTests {
    @Test
    func testIterableRequireNoNullsReturnsOriginalCollectionWhenAllElementsArePresent() {
        let source = makeFrozenListForBoundsTests([1, 2, 3])
        var thrown = 0

        let result = kk_iterable_requireNoNulls(source, &thrown)

        #expect(result == source)
        #expect(thrown == 0)
    }

    @Test
    func testIterableRequireNoNullsThrowsForNullElement() {
        let source = makeFrozenListForBoundsTests([runtimeStringRaw("a"), runtimeNullSentinelInt])
        var thrown = 0

        let result = kk_iterable_requireNoNulls(source, &thrown)

        #expect(result == runtimeExceptionCaughtSentinel)
        #expect(thrown != 0)
        let throwable = throwableBox(from: thrown)
        #expect(throwable?.message == "null element found in collection.")
    }

    private func runtimeStringRaw(_ value: String) -> Int {
        value.withCString { cstr in
            cstr.withMemoryRebound(to: UInt8.self, capacity: max(1, value.utf8.count)) { ptr in
                Int(bitPattern: kk_string_from_utf8(ptr, Int32(value.utf8.count)))
            }
        }
    }
}

extension RuntimeCollectionHOFTests {
    @Test
    func zipPairBridgesPreserveOrderAndIdentity() throws {
        let text = registerRuntimeObject(RuntimeStringBox("zip value"))
        let longMin = kk_box_long_nonnull(Int.min)
        let null = runtimeNullSentinelInt
        let lhs = registerRuntimeObject(RuntimeListBox(elements: [text, null, longMin]))
        let rhs = runtimeTestMakeArray([longMin, text])
        let empty = registerRuntimeObject(RuntimeListBox(elements: []))
        let single = registerRuntimeObject(RuntimeListBox(elements: [text]))

        func expectPairs(_ result: Int, _ expected: [[Int]]) throws {
            let list = try #require(runtimeListBox(from: result))
            #expect(list.elements.count == expected.count)
            for (pairRaw, values) in zip(list.elements, expected) {
                _ = try #require(resolveRuntimeHandle(pairRaw, as: RuntimePairBox.self))
                #expect(runtimeObjectTypeID(rawValue: pairRaw) == runtimePairNominalTypeID)
                #expect([kk_pair_first(pairRaw), kk_pair_second(pairRaw)] == values)
            }
        }

        try expectPairs(kk_list_bridge_zip(lhs, rhs), [[text, longMin], [null, text]])
        try expectPairs(kk_list_bridge_zip(rhs, lhs), [[longMin, text], [text, null]])
        try expectPairs(kk_list_bridge_zip(lhs, lhs), [[text, text], [null, null], [longMin, longMin]])
        try expectPairs(kk_list_bridge_zip(empty, lhs), [])
        try expectPairs(kk_list_bridge_zip(lhs, empty), [])
        try expectPairs(kk_list_bridge_zipWithNext(lhs), [[text, null], [null, longMin]])
        try expectPairs(kk_list_bridge_zipWithNext(rhs), [[longMin, text]])
        try expectPairs(kk_list_bridge_zipWithNext(empty), [])
        try expectPairs(kk_list_bridge_zipWithNext(single), [])
    }
}
#endif
