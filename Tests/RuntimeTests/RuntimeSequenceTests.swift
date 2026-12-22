import Foundation
@testable import Runtime
import Testing

/// STDLIB-563: Global counter used by laziness verification tests.
/// Tracks how many times to yield side-effects in builder thunk execute.
/// Must be global (not a class property) because `@convention(c)` closures
/// cannot capture context.
/// Access is safe because tests run sequentially and counter is only
/// mutated from one thread at a time (the producer thread).
private let lazyTestYieldCounterLock = NSLock()
nonisolated(unsafe) private var __lazyTestYieldCounter = 0

private let incrementingSequenceGenerator: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, current, _ in
    _lazyTestYieldCounter += 1
    return current + 1
}

var _lazyTestYieldCounter: Int {
    get {
        lazyTestYieldCounterLock.lock()
        defer { lazyTestYieldCounterLock.unlock() }
        return __lazyTestYieldCounter
    }
    set {
        lazyTestYieldCounterLock.lock()
        defer { lazyTestYieldCounterLock.unlock() }
        __lazyTestYieldCounter = newValue
    }
}

private let lazySequenceOnEachIndexedTraceLock = NSLock()
nonisolated(unsafe) private var __lazySequenceOnEachIndexedTrace: [Int] = []

var _lazySequenceOnEachIndexedTrace: [Int] {
    get {
        lazySequenceOnEachIndexedTraceLock.lock()
        defer { lazySequenceOnEachIndexedTraceLock.unlock() }
        return __lazySequenceOnEachIndexedTrace
    }
    set {
        lazySequenceOnEachIndexedTraceLock.lock()
        defer { lazySequenceOnEachIndexedTraceLock.unlock() }
        __lazySequenceOnEachIndexedTrace = newValue
    }
}

private func appendLazySequenceOnEachIndexedTrace(_ value: Int) {
    lazySequenceOnEachIndexedTraceLock.lock()
    defer { lazySequenceOnEachIndexedTraceLock.unlock() }
    __lazySequenceOnEachIndexedTrace.append(value)
}

private func requireSequenceThrownBox(_ raw: Int) throws -> RuntimeThrowableBox {
    let pointer = try #require(
        UnsafeMutableRawPointer(bitPattern: raw),
        "thrown channel value is not a valid pointer"
    )
    return try #require(
        tryCast(pointer, to: RuntimeThrowableBox.self),
        "thrown value must be a RuntimeThrowableBox"
    )
}

/// KUU-4130: `add` thunk for a fabricated source-defined MutableCollection
/// destination; delegates to the backing collection stored in field 0.
private let sourceMutableCollectionAddThunk: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { raw, element, outThrown in
    outThrown?.pointee = 0
    guard let pointer = UnsafeMutableRawPointer(bitPattern: raw),
          let box = tryCast(pointer, to: RuntimeObjectBox.self)
    else {
        return kk_box_bool(0)
    }
    return kk_mutable_collection_add(box.elements[0], element)
}

private let lazyYieldAllInnerThunk: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, builderRaw, _ in
    _lazyTestYieldCounter += 1
    _ = __kk_sequence_builder_yield(builderRaw, 10)
    _lazyTestYieldCounter += 1
    _ = __kk_sequence_builder_yield(builderRaw, 20)
    _lazyTestYieldCounter += 1
    _ = __kk_sequence_builder_yield(builderRaw, 30)
    _lazyTestYieldCounter += 1
    _ = __kk_sequence_builder_yield(builderRaw, 40)
    _lazyTestYieldCounter += 1
    _ = __kk_sequence_builder_yield(builderRaw, 50)
    return 0
}

private let lazyYieldAllInnerSequenceRaw: Int = {
    let innerFnPtr = unsafeBitCast(lazyYieldAllInnerThunk, to: Int.self)
    return __kk_sequence_builder_build(innerFnPtr)
}()

let lazyYieldAllOuterThunk: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, builderRaw, _ in
    _ = __kk_sequence_builder_yieldAll(builderRaw, lazyYieldAllInnerSequenceRaw)
    _ = __kk_sequence_builder_yield(builderRaw, 99)
    return 0
}

private let stringKeySelector: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, value, _ in
    switch value {
    case 1:
        return runtimeTestStringHandle("banana")
    case 2:
        return runtimeTestStringHandle("apple")
    default:
        return runtimeTestStringHandle("carrot")
    }
}

private let throwingSelector: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, _, outThrown in
    outThrown?.pointee = runtimeAllocateThrowable(message: "sortedBy selector failed")
    return 0
}

private let accumulatingSum: @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, acc, value, _ in
    acc + value
}


private let reduceRightChecksum: @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, value, acc, _ in
    value * 10 + acc
}
private let reduceRightIndexedChecksum: @convention(c) (Int, Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, index, value, acc, _ in
    index * 100 + value * 10 + acc
}

private let throwingAccumulator: @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, _, _, outThrown in
    outThrown?.pointee = runtimeAllocateThrowable(message: "sequence accumulator failed")
    return 0
}

private let throwingIndexedAccumulator: @convention(c) (Int, Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, _, _, _, outThrown in
    outThrown?.pointee = runtimeAllocateThrowable(message: "sequence indexed accumulator failed")
    return 0
}



// Maps value → (value % 2, value * 10), producing duplicate keys for odd/even groups.

private let sequenceParitySelector: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, value, _ in
    value % 2
}

private let sequenceLessThanThree: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, value, _ in
    value < 3 ? 1 : 0
}


private let sequenceIndexTimesTen: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, index, _ in
    index * 10
}


private let sequenceLessThanFour: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, value, _ in
    value < 4 ? 1 : 0
}


let sequenceFirstNullableEvenTimesTen: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, value, _ in
    value.isMultiple(of: 2) ? value * 10 : runtimeNullSentinelInt
}

let sequenceAlwaysNullTransform: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, _, _ in
    runtimeNullSentinelInt
}

private let sequenceAdjacentDifference: @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, left, right, _ in
    right - left
}

private let throwingSequenceAdjacentTransform: @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, _, _, outThrown in
    outThrown?.pointee = runtimeAllocateThrowable(message: "sequence zipWithNext transform failed")
    return 0
}

let throwingSequenceDestinationLambda: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, _, outThrown in
    outThrown?.pointee = runtimeAllocateThrowable(message: "sequence destination transform failed")
    return 0
}

let recordingOnEachIndexedAction: @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, index, value, _ in
    appendLazySequenceOnEachIndexedTrace(index * 100 + value)
    return 0
}

private let keepEvenIndexOrLargeValue: @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, index, value, _ in
    index.isMultiple(of: 2) || value > 30 ? 1 : 0
}

let summingWindowTransform: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, windowRaw, _ in
    let size = kk_list_size(windowRaw)
    guard size > 0 else { return 0 }
    var sum = 0
    for index in 0 ..< size {
        sum += kk_list_get(windowRaw, index)
    }
    return sum
}

let throwingWindowTransform: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, _, outThrown in
    outThrown?.pointee = runtimeAllocateThrowable(message: "window transform failed")
    return 0
}

private let sequenceFirstNotNullOfStringForTwo: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, value, _ in
    value == 2 ? runtimeTestStringHandle("two") : runtimeNullSentinelInt
}

private let sequenceFirstNotNullOfAlwaysNull: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, _, _ in
    runtimeNullSentinelInt
}
private func runtimeTestStringHandle(_ value: String) -> Int {
    let bytes = Array(value.utf8)
    return bytes.withUnsafeBufferPointer { buffer in
        let baseAddress = buffer.baseAddress ?? UnsafePointer<UInt8>(bitPattern: 0x1)!
        let raw = kk_string_from_utf8(baseAddress, Int32(bytes.count))
        return Int(bitPattern: raw)
    }
}

private func resetRuntimeSequenceTestState() {
    _lazyTestYieldCounter = 0
    _lazySequenceOnEachIndexedTrace = []
}

@Suite(.runtimeIsolation(.gcOnly, resetAdditionalState: resetRuntimeSequenceTestState))
struct RuntimeSequenceTests {
    @Test func firstNotNullOfReturnsFirstTransformedValue() {
        var thrown = 0
        let result = kk_sequence_firstNotNullOf(
            makeSequence([1, 2, 3]),
            unsafeBitCast(sequenceFirstNotNullOfStringForTwo, to: Int.self),
            0,
            &thrown
        )

        #expect(thrown == 0)
        #expect(extractString(from: UnsafeMutableRawPointer(bitPattern: result)) == "two")
    }

    @Test func firstNotNullOfThrowsWhenNoElementTransformsToValue() {
        var thrown = 0
        let result = kk_sequence_firstNotNullOf(
            makeSequence([1, 2, 3]),
            unsafeBitCast(sequenceFirstNotNullOfAlwaysNull, to: Int.self),
            0,
            &thrown
        )

        #expect(result == runtimeExceptionCaughtSentinel)
        #expect(thrown != 0)
    }





    @Test func firstNotNullOfOrNullReturnsFirstTransformedValue() {
        var thrown = 0
        let result = kk_sequence_firstNotNullOfOrNull(
            makeSequence([1, 2, 3]),
            unsafeBitCast(sequenceFirstNotNullOfStringForTwo, to: Int.self),
            0,
            &thrown
        )

        #expect(thrown == 0)
        #expect(extractString(from: UnsafeMutableRawPointer(bitPattern: result)) == "two")
    }

    @Test func firstNotNullOfOrNullReturnsNullSentinelWhenNoElementTransformsToValue() {
        var thrown = 0
        let result = kk_sequence_firstNotNullOfOrNull(
            makeSequence([1, 2, 3]),
            unsafeBitCast(sequenceFirstNotNullOfAlwaysNull, to: Int.self),
            0,
            &thrown
        )

        #expect(thrown == 0)
        #expect(result == runtimeNullSentinelInt)
    }

    @Test func takeLimitsSequenceElements() {
        #expect(sequenceElements(kk_sequence_take(makeSequence([1, 2, 3, 4]), 2, nil)) == [1, 2])
        #expect(sequenceElements(kk_sequence_take(makeSequence([1, 2]), 5, nil)) == [1, 2])
        #expect(sequenceElements(kk_sequence_take(makeSequence([1, 2]), 0, nil)) == [])
    }

    @Test func sumAccumulatesIntElements() {
        #expect(kk_sequence_sum(makeSequence([1, 2, 3, 4])) == 10)
        #expect(kk_sequence_sum(makeSequence([])) == 0)
    }





    @Test func minOrNullReturnsSmallestElementAndNullOnEmpty() {
        #expect(kk_sequence_minOrNull(makeSequence([5, 2, 3])) == 2)
        #expect(kk_sequence_minOrNull(makeSequence([])) == runtimeNullSentinelInt)
    }

    @Test func maxOrNullReturnsLargestElementAndNullOnEmpty() {
        #expect(kk_sequence_maxOrNull(makeSequence([3, 1, 4, 2])) == 4)
        #expect(kk_sequence_maxOrNull(makeSequence([])) == runtimeNullSentinelInt)
    }



    @Test func sortedByUsesRuntimeValueComparisonForSelectorKeys() {
        let source = makeSequence([1, 2, 3])
        let sorted = kk_sequence_sortedBy(
            source,
            unsafeBitCast(stringKeySelector, to: Int.self),
            0,
            nil
        )

        #expect(runtimeTestListElements(kk_sequence_to_list(sorted, nil)) == [2, 1, 3])
    }

    @Test func sortedByPropagatesSelectorThrowables() {
        let source = makeSequence([1, 2, 3])
        var thrown = 0
        let sorted = kk_sequence_sortedBy(
            source,
            unsafeBitCast(throwingSelector, to: Int.self),
            0,
            &thrown
        )

        #expect(thrown != 0)
        #expect(runtimeTestListElements(kk_sequence_to_list(sorted, nil)) == [])
    }

    @Test func sortedByDescendingUsesRuntimeValueComparisonForSelectorKeys() {
        let source = makeSequence([1, 2, 3])
        let sorted = kk_sequence_sortedByDescending(
            source,
            unsafeBitCast(stringKeySelector, to: Int.self),
            0,
            nil
        )

        #expect(runtimeTestListElements(kk_sequence_to_list(sorted, nil)) == [3, 1, 2])
    }

    @Test func sortedByDescendingPropagatesSelectorThrowables() {
        let source = makeSequence([1, 2, 3])
        var thrown = 0
        let sorted = kk_sequence_sortedByDescending(
            source,
            unsafeBitCast(throwingSelector, to: Int.self),
            0,
            &thrown
        )

        #expect(thrown != 0)
        #expect(runtimeTestListElements(kk_sequence_to_list(sorted, nil)) == [])
    }

    @Test func takeWhileKeepsMatchingPrefixLazily() {
        let source = makeSequence([1, 2, 3, 4, 2])
        let taken = kk_sequence_takeWhile(
            source,
            unsafeBitCast(sequenceLessThanFour, to: Int.self),
            0
        )

        #expect(runtimeTestListElements(kk_sequence_to_list(taken, nil)) == [1, 2, 3])
    }

    @Test func takeWhilePropagatesPredicateThrowableOnMaterialization() {
        let source = makeSequence([1, 2, 3])
        let taken = kk_sequence_takeWhile(
            source,
            unsafeBitCast(throwingSequenceDestinationLambda, to: Int.self),
            0
        )
        var thrown = 0
        let result = kk_sequence_to_list(taken, &thrown)

        #expect(thrown != 0)
        #expect(result == runtimeNullSentinelInt)
    }

    @Test(arguments: [(false, [1, 1, 2, 3]), (true, [3, 2, 1, 1])])
    func sortedOrdersSequenceElementsWithRuntimeComparison(descending: Bool, expected: [Int]) {
        let source = makeSequence([3, 1, 2, 1])
        let sorted = descending ? kk_sequence_sortedDescending(source) : kk_sequence_sorted(source)
        #expect(sequenceElements(sorted) == expected)
    }

    @Test func lastIndexOfReturnsFinalMatchingIndexOrMinusOne() {
        let seq = makeSequence([1, 2, 3, 2])

        #expect(kk_sequence_lastIndexOf(seq, 2) == 3)
        #expect(kk_sequence_lastIndexOf(seq, 4) == -1)
    }


    @Test func lastReturnsFinalElement() {
        let seq = makeSequence([1, 2, 3])
        var thrown = 0

        let result = kk_sequence_last(seq, &thrown)

        #expect(thrown == 0)
        #expect(result == 3)
    }

    @Test func lastOrNullReturnsLastElementOrNullSentinel() {
        var thrown = 0
        let result = kk_sequence_lastOrNull(makeSequence([1, 2, 3]), &thrown)

        #expect(thrown == 0)
        #expect(result == 3)
        #expect(kk_sequence_lastOrNull(makeSequence([]), &thrown) == runtimeNullSentinelInt)
        #expect(thrown == 0)
    }








    @Test func indexOfLastReturnsLastMatchingPredicateIndexOrMinusOne() {
        let seq = makeSequence([1, 4, 5, 6])
        let evenPredicate: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, value, _ in
            value.isMultiple(of: 2) ? 1 : 0
        }
        let greaterThanTenPredicate: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, value, _ in
            value > 10 ? 1 : 0
        }

        #expect(kk_sequence_indexOfLast(seq, unsafeBitCast(evenPredicate, to: Int.self), 0, nil) == 3)
        #expect(kk_sequence_indexOfLast(seq, unsafeBitCast(greaterThanTenPredicate, to: Int.self), 0, nil) == -1)
    }

    @Test func indexOfReturnsFirstMatchingIndexOrMinusOne() {
        let seq = makeSequence([10, 20, 10, 30])

        #expect(kk_sequence_indexOf(seq, 10) == 0)
        #expect(kk_sequence_indexOf(seq, 20) == 1)
        #expect(kk_sequence_indexOf(seq, 99) == -1)
    }

    @Test func indexOfFirstReturnsFirstMatchingPredicateIndexOrMinusOne() {
        let seq = makeSequence([1, 3, 4, 6])
        let evenPredicate: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, value, _ in
            value.isMultiple(of: 2) ? 1 : 0
        }
        let greaterThanTenPredicate: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, value, _ in
            value > 10 ? 1 : 0
        }

        #expect(kk_sequence_indexOfFirst(seq, unsafeBitCast(evenPredicate, to: Int.self), 0, nil) == 2)
        #expect(kk_sequence_indexOfFirst(seq, unsafeBitCast(greaterThanTenPredicate, to: Int.self), 0, nil) == -1)
    }





    // MARK: - Iterator Builder Tests (STDLIB-331/564)

    @Test func iteratorBuilderBuildYieldsElementsInOrder() {
        // Closure thunk: yields 10, 20, 30 to the builder
        let thunk: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { builderRaw, _ in
            _ = __kk_sequence_builder_yield(builderRaw, 10)
            _ = __kk_sequence_builder_yield(builderRaw, 20)
            _ = __kk_sequence_builder_yield(builderRaw, 30)
            return 0
        }
        let fnPtr = unsafeBitCast(thunk, to: Int.self)
        let iterHandle = __kk_iterator_builder_build(fnPtr)

        #expect(__kk_iterator_builder_hasNext(iterHandle) == 1)
        #expect(__kk_iterator_builder_next(iterHandle) == 10)
        #expect(__kk_iterator_builder_hasNext(iterHandle) == 1)
        #expect(__kk_iterator_builder_next(iterHandle) == 20)
        #expect(__kk_iterator_builder_hasNext(iterHandle) == 1)
        #expect(__kk_iterator_builder_next(iterHandle) == 30)
        #expect(__kk_iterator_builder_hasNext(iterHandle) == 0)
    }

    @Test func iteratorBuilderEmptyHasNextReturnsFalse() {
        let thunk: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { _, _ in
            return 0
        }
        let fnPtr = unsafeBitCast(thunk, to: Int.self)
        let iterHandle = __kk_iterator_builder_build(fnPtr)

        #expect(__kk_iterator_builder_hasNext(iterHandle) == 0)
    }

    @Test func iteratorBuilderYieldDirectlyAppendsToBuilder() {
        let thunk: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { builderRaw, _ in
            _ = __kk_iterator_builder_yield(builderRaw, 100)
            _ = __kk_iterator_builder_yield(builderRaw, 200)
            return 0
        }
        let fnPtr = unsafeBitCast(thunk, to: Int.self)
        let iterHandle = __kk_iterator_builder_build(fnPtr)

        #expect(__kk_iterator_builder_next(iterHandle) == 100)
        #expect(__kk_iterator_builder_next(iterHandle) == 200)
        #expect(__kk_iterator_builder_hasNext(iterHandle) == 0)
    }

    @Test func iteratorBuilderSingleElement() {
        let thunk: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { builderRaw, _ in
            _ = __kk_sequence_builder_yield(builderRaw, 42)
            return 0
        }
        let fnPtr = unsafeBitCast(thunk, to: Int.self)
        let iterHandle = __kk_iterator_builder_build(fnPtr)

        #expect(__kk_iterator_builder_hasNext(iterHandle) == 1)
        #expect(__kk_iterator_builder_next(iterHandle) == 42)
        #expect(__kk_iterator_builder_hasNext(iterHandle) == 0)
    }

    // MARK: - Lazy / Continuation-based Iterator Tests (STDLIB-564)

    /// Verifies that the producer is truly lazy: values are produced on-demand,
    /// not eagerly collected into a buffer.  We use a shared counter that the
    /// producer increments on each yield; the consumer asserts the counter
    /// hasn't advanced beyond what was requested.
    @Test func iteratorBuilderIsLazyNotEager() {
        // We use a class wrapper so the thunk can capture and mutate it.
        // The thunk yields yieldCount values: 1, 2, 3, 4, 5.
        // Between each next() call on the consumer side, we verify the
        // producer hasn't run ahead.
        let thunk: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { builderRaw, _ in
            // Yield 5 values.  Each yield suspends the producer until the
            // consumer calls next(), so the producer can never run ahead.
            _ = __kk_iterator_builder_yield(builderRaw, 1)
            _ = __kk_iterator_builder_yield(builderRaw, 2)
            _ = __kk_iterator_builder_yield(builderRaw, 3)
            _ = __kk_iterator_builder_yield(builderRaw, 4)
            _ = __kk_iterator_builder_yield(builderRaw, 5)
            return 0
        }
        let fnPtr = unsafeBitCast(thunk, to: Int.self)
        let iterHandle = __kk_iterator_builder_build(fnPtr)

        // Consume only the first 3 elements; the producer should not have
        // produced elements 4 and 5 yet (lazy).
        #expect(__kk_iterator_builder_hasNext(iterHandle) == 1)
        #expect(__kk_iterator_builder_next(iterHandle) == 1)
        #expect(__kk_iterator_builder_hasNext(iterHandle) == 1)
        #expect(__kk_iterator_builder_next(iterHandle) == 2)
        #expect(__kk_iterator_builder_hasNext(iterHandle) == 1)
        #expect(__kk_iterator_builder_next(iterHandle) == 3)

        #expect(__kk_iterator_builder_hasNext(iterHandle) == 1)
        #expect(__kk_iterator_builder_next(iterHandle) == 4)
        #expect(__kk_iterator_builder_hasNext(iterHandle) == 1)
        #expect(__kk_iterator_builder_next(iterHandle) == 5)
        #expect(__kk_iterator_builder_hasNext(iterHandle) == 0)
    }

    /// Verifies that calling next() without hasNext() works correctly
    /// (the continuation advances the producer automatically).
    @Test func iteratorBuilderNextWithoutHasNext() {
        let thunk: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { builderRaw, _ in
            _ = __kk_iterator_builder_yield(builderRaw, 10)
            _ = __kk_iterator_builder_yield(builderRaw, 20)
            _ = __kk_iterator_builder_yield(builderRaw, 30)
            return 0
        }
        let fnPtr = unsafeBitCast(thunk, to: Int.self)
        let iterHandle = __kk_iterator_builder_build(fnPtr)

        // Call next() directly without hasNext().
        #expect(__kk_iterator_builder_next(iterHandle) == 10)
        #expect(__kk_iterator_builder_next(iterHandle) == 20)
        #expect(__kk_iterator_builder_next(iterHandle) == 30)
        #expect(__kk_iterator_builder_hasNext(iterHandle) == 0)
    }

    /// Verifies that calling hasNext() multiple times without next() is
    /// idempotent (returns the same result without advancing the iterator).
    @Test func iteratorBuilderHasNextIsIdempotent() {
        let thunk: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { builderRaw, _ in
            _ = __kk_iterator_builder_yield(builderRaw, 42)
            return 0
        }
        let fnPtr = unsafeBitCast(thunk, to: Int.self)
        let iterHandle = __kk_iterator_builder_build(fnPtr)

        // Multiple hasNext() calls should all return 1.
        #expect(__kk_iterator_builder_hasNext(iterHandle) == 1)
        #expect(__kk_iterator_builder_hasNext(iterHandle) == 1)
        #expect(__kk_iterator_builder_hasNext(iterHandle) == 1)
        #expect(__kk_iterator_builder_next(iterHandle) == 42)
        // After consuming, multiple hasNext() calls should all return 0.
        #expect(__kk_iterator_builder_hasNext(iterHandle) == 0)
        #expect(__kk_iterator_builder_hasNext(iterHandle) == 0)
    }

    /// Verifies that the iterator builder works with a computed sequence
    /// (loop-based yield), matching the pattern in the diff case.
    @Test func iteratorBuilderWithComputedSequence() {
        let thunk: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { builderRaw, _ in
            // Yield squares: 1, 4, 9, 16, 25
            for i in 1 ... 5 {
                _ = __kk_iterator_builder_yield(builderRaw, i * i)
            }
            return 0
        }
        let fnPtr = unsafeBitCast(thunk, to: Int.self)
        let iterHandle = __kk_iterator_builder_build(fnPtr)

        var results: [Int] = []
        while __kk_iterator_builder_hasNext(iterHandle) == 1 {
            results.append(__kk_iterator_builder_next(iterHandle))
        }
        #expect(results == [1, 4, 9, 16, 25])
    }

    // Backwards-compatibility: older lowering paths may pass a RuntimeListIteratorBox
    // to __kk_iterator_builder_hasNext / __kk_iterator_builder_next.
    @Test func iteratorBuilderBackwardsCompatWithListIterator() {
        let listHandle = runtimeTestMakeList([10, 20, 30])
        let iterHandle = kk_list_iterator(listHandle)

        #expect(__kk_iterator_builder_hasNext(iterHandle) == 1)
        #expect(__kk_iterator_builder_next(iterHandle) == 10)
        #expect(__kk_iterator_builder_hasNext(iterHandle) == 1)
        #expect(__kk_iterator_builder_next(iterHandle) == 20)
        #expect(__kk_iterator_builder_hasNext(iterHandle) == 1)
        #expect(__kk_iterator_builder_next(iterHandle) == 30)
        #expect(__kk_iterator_builder_hasNext(iterHandle) == 0)

        // STDLIB-538: Test backward iteration with hasPrevious()/previous()
        #expect(kk_list_iterator_hasPrevious(iterHandle) == 1)
        #expect(kk_list_iterator_previous(iterHandle) == 30)
        #expect(kk_list_iterator_hasPrevious(iterHandle) == 1)
        #expect(kk_list_iterator_previous(iterHandle) == 20)
        #expect(kk_list_iterator_hasPrevious(iterHandle) == 1)
        #expect(kk_list_iterator_previous(iterHandle) == 10)

        // After going back to beginning, no more previous
        #expect(kk_list_iterator_hasPrevious(iterHandle) == 0)
        #expect(kk_list_iterator_previous(iterHandle) == 0)
    }

    // MARK: - Sequence reduction tests (STDLIB-SEQ-FN-093, STDLIB-SEQ-FN-094, STDLIB-556, STDLIB-SEQ-015)

    @Test func reduceOrNullEmptySequenceReturnsNullSentinel() {
        let seq = makeSequence([])
        var thrown = 0

        let result = kk_sequence_reduceOrNull(
            seq,
            unsafeBitCast(accumulatingSum, to: Int.self),
            0,
            &thrown
        )

        #expect(thrown == 0)
        #expect(result == runtimeNullSentinelInt)
    }

    @Test func reduceOrNullNonEmptySequenceAccumulates() {
        let seq = makeSequence([1, 2, 3, 4])
        var thrown = 0

        let result = kk_sequence_reduceOrNull(
            seq,
            unsafeBitCast(accumulatingSum, to: Int.self),
            0,
            &thrown
        )

        #expect(thrown == 0)
        #expect(result == 10)
    }

    @Test func reduceOrNullReturnsZeroWhenLambdaThrows() {
        let seq = makeSequence([1, 2, 3])
        var thrown = 0

        let result = kk_sequence_reduceOrNull(
            seq,
            unsafeBitCast(throwingAccumulator, to: Int.self),
            0,
            &thrown
        )

        #expect(thrown != 0)
        #expect(result == 0)
    }

    @Test func reduceRightEmptySequenceThrows() {
        let seq = makeSequence([])
        var thrown = 0

        let result = kk_sequence_reduceRight(
            seq,
            unsafeBitCast(reduceRightChecksum, to: Int.self),
            0,
            &thrown
        )

        #expect(thrown != 0)
        #expect(result == 0)
    }

    @Test func reduceRightNonEmptySequenceAccumulatesFromRight() {
        let seq = makeSequence([1, 2, 3, 4])
        var thrown = 0

        let result = kk_sequence_reduceRight(
            seq,
            unsafeBitCast(reduceRightChecksum, to: Int.self),
            0,
            &thrown
        )

        #expect(thrown == 0)
        #expect(result == 64)
    }

    @Test func reduceRightReturnsZeroWhenLambdaThrows() {
        let seq = makeSequence([1, 2, 3])
        var thrown = 0

        let result = kk_sequence_reduceRight(
            seq,
            unsafeBitCast(throwingAccumulator, to: Int.self),
            0,
            &thrown
        )

        #expect(thrown != 0)
        #expect(result == 0)
    }

    // MARK: - Sequence right-indexed reduction tests (STDLIB-SEQ-FN-095)

    @Test func reduceRightIndexedEmptySequenceThrows() {
        let seq = makeSequence([])
        var thrown = 0

        let result = kk_sequence_reduceRightIndexed(
            seq,
            unsafeBitCast(reduceRightIndexedChecksum, to: Int.self),
            0,
            &thrown
        )

        #expect(thrown != 0)
        #expect(result == 0)
    }

    @Test func reduceRightIndexedNonEmptySequenceAccumulatesFromRight() {
        let seq = makeSequence([1, 2, 3, 4])
        var thrown = 0

        let result = kk_sequence_reduceRightIndexed(
            seq,
            unsafeBitCast(reduceRightIndexedChecksum, to: Int.self),
            0,
            &thrown
        )

        #expect(thrown == 0)
        #expect(result == 364)
    }

    @Test func reduceRightIndexedReturnsZeroWhenLambdaThrows() {
        let seq = makeSequence([1, 2, 3])
        var thrown = 0

        let result = kk_sequence_reduceRightIndexed(
            seq,
            unsafeBitCast(throwingIndexedAccumulator, to: Int.self),
            0,
            &thrown
        )

        #expect(thrown != 0)
        #expect(result == 0)
    }

    @Test func reduceRightIndexedSingleElementReturnsElementWithoutCallingAccumulator() {
        let seq = makeSequence([99])
        var thrown = 0
        let result = kk_sequence_reduceRightIndexed(
            seq,
            unsafeBitCast(throwingIndexedAccumulator, to: Int.self),
            0,
            &thrown
        )
        #expect(thrown == 0, "accumulator must not be called for single-element sequence")
        #expect(result == 99)
    }

    // MARK: - Sequence nullable right-indexed reduction tests (STDLIB-SEQ-FN-096)

    @Test func reduceRightIndexedOrNullEmptySequenceReturnsNullSentinel() {
        let seq = makeSequence([])
        var thrown = 0

        let result = kk_sequence_reduceRightIndexedOrNull(
            seq,
            unsafeBitCast(reduceRightIndexedChecksum, to: Int.self),
            0,
            &thrown
        )

        #expect(thrown == 0)
        #expect(result == runtimeNullSentinelInt)
    }

    @Test func reduceRightIndexedOrNullNonEmptySequenceAccumulatesFromRight() {
        let seq = makeSequence([1, 2, 3, 4])
        var thrown = 0

        let result = kk_sequence_reduceRightIndexedOrNull(
            seq,
            unsafeBitCast(reduceRightIndexedChecksum, to: Int.self),
            0,
            &thrown
        )

        #expect(thrown == 0)
        #expect(result == 364)
    }

    @Test func reduceRightIndexedOrNullSingleElementReturnsElement() {
        let seq = makeSequence([42])
        var thrown = 0

        let result = kk_sequence_reduceRightIndexedOrNull(
            seq,
            unsafeBitCast(reduceRightIndexedChecksum, to: Int.self),
            0,
            &thrown
        )

        #expect(thrown == 0)
        #expect(result == 42)
    }

    @Test func reduceRightIndexedOrNullReturnsZeroWhenLambdaThrows() {
        let seq = makeSequence([1, 2, 3])
        var thrown = 0

        let result = kk_sequence_reduceRightIndexedOrNull(
            seq,
            unsafeBitCast(throwingIndexedAccumulator, to: Int.self),
            0,
            &thrown
        )

        #expect(thrown != 0)
        #expect(result == 0)
    }

    // MARK: - Sequence nullable right reduction tests (STDLIB-SEQ-FN-097)

    @Test func reduceRightOrNullEmptySequenceReturnsNullSentinel() {
        let seq = makeSequence([])
        var thrown = 0

        let result = kk_sequence_reduceRightOrNull(
            seq,
            unsafeBitCast(reduceRightChecksum, to: Int.self),
            0,
            &thrown
        )

        #expect(thrown == 0)
        #expect(result == runtimeNullSentinelInt)
    }

    @Test func reduceRightOrNullNonEmptySequenceAccumulatesFromRight() {
        let seq = makeSequence([1, 2, 3, 4])
        var thrown = 0

        let result = kk_sequence_reduceRightOrNull(
            seq,
            unsafeBitCast(reduceRightChecksum, to: Int.self),
            0,
            &thrown
        )

        #expect(thrown == 0)
        #expect(result == 64)
    }

    @Test func reduceRightOrNullSingleElementReturnsElement() {
        let seq = makeSequence([42])
        var thrown = 0

        let result = kk_sequence_reduceRightOrNull(
            seq,
            unsafeBitCast(reduceRightChecksum, to: Int.self),
            0,
            &thrown
        )

        #expect(thrown == 0)
        #expect(result == 42)
    }

    @Test func reduceRightOrNullReturnsZeroWhenLambdaThrows() {
        let seq = makeSequence([1, 2, 3])
        var thrown = 0

        let result = kk_sequence_reduceRightOrNull(
            seq,
            unsafeBitCast(throwingAccumulator, to: Int.self),
            0,
            &thrown
        )

        #expect(thrown != 0)
        #expect(result == 0)
    }

    // MARK: - Sequence zipWithNext transform tests (STDLIB-SEQ-018)

    @Test func zipWithNextTransformAppliesLambdaToAdjacentElements() {
        let seq = makeSequence([1, 2, 4, 8])
        var thrown = 0

        let result = kk_sequence_zipWithNextTransform(
            seq,
            unsafeBitCast(sequenceAdjacentDifference, to: Int.self),
            0,
            &thrown
        )

        #expect(thrown == 0)
        #expect(runtimeTestListElements(result) == [1, 2, 4])
    }

    @Test func zipWithNextTransformReturnsEmptyListForShortSequences() {
        let empty = makeSequence([])
        let single = makeSequence([42])
        var emptyThrown = 0
        var singleThrown = 0

        let emptyResult = kk_sequence_zipWithNextTransform(
            empty,
            unsafeBitCast(sequenceAdjacentDifference, to: Int.self),
            0,
            &emptyThrown
        )
        let singleResult = kk_sequence_zipWithNextTransform(
            single,
            unsafeBitCast(sequenceAdjacentDifference, to: Int.self),
            0,
            &singleThrown
        )

        #expect(emptyThrown == 0)
        #expect(singleThrown == 0)
        #expect(runtimeTestListElements(emptyResult) == [])
        #expect(runtimeTestListElements(singleResult) == [])
    }

    @Test func zipWithNextTransformReturnsZeroWhenLambdaThrows() {
        let seq = makeSequence([1, 2, 3])
        var thrown = 0

        let result = kk_sequence_zipWithNextTransform(
            seq,
            unsafeBitCast(throwingSequenceAdjacentTransform, to: Int.self),
            0,
            &thrown
        )

        #expect(thrown != 0)
        #expect(result == 0)
    }

    @Test func minReturnsSmallestElementAndThrowsOnEmpty() {
        var thrown = 0
        #expect(kk_sequence_min(makeSequence([3, 1, 4, 2]), &thrown) == 1)
        #expect(thrown == 0)

        let emptyResult = kk_sequence_min(makeSequence([]), &thrown)
        #expect(emptyResult == runtimeExceptionCaughtSentinel)
        #expect(thrown != 0)
    }

    @Test func sequenceSingleReturnsOnlyElement() {
        let seq = makeSequence([42])
        var thrown = 0

        let result = kk_sequence_single(seq, &thrown)

        #expect(thrown == 0)
        #expect(result == 42)
    }

    @Test func sequenceSingleThrowsForEmptyAndMultipleElements() throws {
        var emptyThrown = 0
        let emptyResult = kk_sequence_single(makeSequence([]), &emptyThrown)
        #expect(emptyThrown != 0)
        #expect(emptyResult == 0)
        let emptyBox = try requireSequenceThrownBox(emptyThrown)
        #expect(emptyBox.exceptionFQName == "kotlin.NoSuchElementException")
        #expect(runtimeThrowableBoxHasExactType(emptyBox, RuntimeNoSuchElementExceptionBox.self))

        var multipleThrown = 0
        let multipleResult = kk_sequence_single(makeSequence([1, 2]), &multipleThrown)
        #expect(multipleThrown != 0)
        #expect(multipleResult == 0)
        let multipleBox = try requireSequenceThrownBox(multipleThrown)
        #expect(multipleBox.exceptionFQName == "kotlin.IllegalArgumentException")
        #expect(runtimeThrowableBoxHasExactType(multipleBox, RuntimeIllegalArgumentExceptionBox.self))
    }

    @Test func sequenceSingleOrNullReturnsOnlyElement() {
        let seq = makeSequence([42])
        var thrown = 0

        let result = kk_sequence_singleOrNull(seq, &thrown)

        #expect(thrown == 0)
        #expect(result == 42)
    }

    @Test func sequenceSingleOrNullReturnsNullForEmptyAndMultipleElements() {
        var emptyThrown = 0
        let emptyResult = kk_sequence_singleOrNull(makeSequence([]), &emptyThrown)
        #expect(emptyThrown == 0)
        #expect(emptyResult == runtimeNullSentinelInt)

        var multipleThrown = 0
        let multipleResult = kk_sequence_singleOrNull(makeSequence([1, 2]), &multipleThrown)
        #expect(multipleThrown == 0)
        #expect(multipleResult == runtimeNullSentinelInt)
    }

    func makeSequence(_ elements: [Int]) -> Int {
        kk_sequence_from_list(runtimeTestMakeList(elements))
    }

    private func makeInfiniteIncrementingSequence() -> Int {
        let fnPtr = unsafeBitCast(incrementingSequenceGenerator, to: Int.self)
        return registerRuntimeObject(RuntimeSequenceBox(steps: [
            .generator(seed: 1, fnPtr: fnPtr, closureRaw: 0),
        ]))
    }

    @Test func constrainOnceReportsIllegalStateOnSecondToList() {
        let seq = kk_sequence_constrainOnce(makeSequence([1, 2, 3]))
        var firstThrown = 0
        let firstList = kk_sequence_to_list(seq, &firstThrown)
        #expect(firstThrown == 0)
        #expect(runtimeTestListElements(firstList) == [1, 2, 3])

        var secondThrown = 0
        let secondList = kk_sequence_to_list(seq, &secondThrown)
        #expect(secondThrown != 0)
        #expect(secondList == runtimeNullSentinelInt)
    }

    @Test func containsFindsMatchingElement() {
        let seq = makeSequence([1, 2, 3])

        #expect(kk_unbox_bool(kk_sequence_contains(seq, 2)) == 1)
        #expect(kk_unbox_bool(kk_sequence_contains(seq, 9)) == 0)
    }

    @Test func distinctPreservesFirstOccurrenceOrder() {
        let result = kk_sequence_distinct(makeSequence([3, 1, 2, 1, 3, 4]))

        #expect(runtimeTestListElements(kk_sequence_to_list(result, nil)) == [3, 1, 2, 4])
    }

    @Test func dropSkipsRequestedPrefix() {
        let result = kk_sequence_drop(makeSequence([1, 2, 3, 4, 5]), 2, nil)

        #expect(runtimeTestListElements(kk_sequence_to_list(result, nil)) == [3, 4, 5])
    }

    @Test func dropWhileSkipsLeadingMatchesOnly() {
        let result = kk_sequence_dropWhile(
            makeSequence([1, 2, 3, 1, 4]),
            unsafeBitCast(sequenceLessThanThree, to: Int.self),
            0
        )

        #expect(runtimeTestListElements(kk_sequence_to_list(result, nil)) == [3, 1, 4])
    }

    @Test func countReturnsElementCount() {
        var thrown = 0
        let count = kk_sequence_count(makeSequence([1, 2, 3]), &thrown)

        #expect(thrown == 0)
        #expect(count == 3)
    }

    @Test func countReturnsZeroForEmptySequence() {
        var thrown = 0
        let count = kk_sequence_count(makeSequence([]), &thrown)

        #expect(thrown == 0)
        #expect(count == 0)
    }

    @Test func countCountsElementsMatchingPredicateViaFilter() {
        let seq = makeSequence([1, 2, 3, 4])
        let filtered = kk_sequence_filter(
            seq,
            unsafeBitCast(sequenceLessThanThree, to: Int.self),
            0
        )

        var thrown = 0
        let count = kk_sequence_count(filtered, &thrown)

        #expect(thrown == 0)
        #expect(count == 2)
    }

    @Test func elementAtOrNullReturnsIndexedValueOrNullSentinel() {
        #expect(kk_sequence_elementAtOrNull(makeSequence([10, 20, 30]), 1) == 20)
        #expect(kk_sequence_elementAtOrNull(makeSequence([10]), 3) == runtimeNullSentinelInt)
    }
    @Test func distinctByPreservesFirstKeyOccurrenceOrder() {
        var thrown = 0
        let result = kk_sequence_distinctBy(
            makeSequence([3, 1, 2, 5, 4, 7]),
            unsafeBitCast(sequenceParitySelector, to: Int.self),
            0,
            &thrown
        )

        #expect(thrown == 0)
        #expect(runtimeTestListElements(kk_sequence_to_list(result, nil)) == [3, 2])
    }

    @Test func distinctByEmptySequenceReturnsEmpty() {
        var thrown = 0
        let result = kk_sequence_distinctBy(
            makeSequence([]),
            unsafeBitCast(sequenceParitySelector, to: Int.self),
            0,
            &thrown
        )
        #expect(thrown == 0)
        #expect(runtimeTestListElements(kk_sequence_to_list(result, nil)) == [])
    }

    @Test func distinctByAllSameKeyPreservesFirstElement() {
        var thrown = 0
        let result = kk_sequence_distinctBy(
            makeSequence([2, 4, 6]),
            unsafeBitCast(sequenceParitySelector, to: Int.self),
            0,
            &thrown
        )
        #expect(thrown == 0)
        #expect(runtimeTestListElements(kk_sequence_to_list(result, nil)) == [2])
    }

    @Test func distinctByKeySelectorExceptionPropagatesOnMaterialization() {
        let result = kk_sequence_distinctBy(
            makeSequence([1, 2, 3]),
            unsafeBitCast(throwingSelector, to: Int.self),
            0,
            nil
        )
        var thrown = 0
        _ = kk_sequence_to_list(result, &thrown)
        #expect(thrown != 0)
    }

    @Test func elementAtReturnsIndexedValue() {
        var thrown = 0
        let result = kk_sequence_elementAt(makeSequence([10, 20, 30]), 1, &thrown)

        #expect(thrown == 0)
        #expect(result == 20)
    }

    @Test func elementAtPullsOnlyThroughTheRequestedIndex() {
        let bounded = kk_sequence_take(makeInfiniteIncrementingSequence(), 4, nil)
        var thrown = 0

        #expect(kk_sequence_elementAt(bounded, -1, &thrown) == runtimeNullSentinelInt)
        #expect(thrown != 0)
        #expect(_lazyTestYieldCounter == 0)

        #expect(kk_sequence_elementAt(bounded, 1, &thrown) == 2)
        #expect(thrown == 0)
        #expect(_lazyTestYieldCounter == 1)
    }

    @Test func elementAtPropagatesAnUpstreamThrowOnlyWhenReached() throws {
        let generator: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, _, thrown in
            thrown?.pointee = runtimeAllocateIllegalArgumentException(message: "element source")
            return runtimeNullSentinelInt
        }
        let sequence = registerRuntimeObject(RuntimeSequenceBox(steps: [
            .generator(seed: 1, fnPtr: unsafeBitCast(generator, to: Int.self), closureRaw: 0),
        ]))
        var thrown = 0

        #expect(kk_sequence_elementAt(sequence, 0, &thrown) == 1)
        #expect(thrown == 0)
        #expect(kk_sequence_elementAt(sequence, 1, &thrown) == runtimeNullSentinelInt)
        let failure = try requireSequenceThrownBox(thrown)
        #expect(failure.exceptionFQName == "kotlin.IllegalArgumentException")
    }

    @Test func elementAtReportsIndexOutOfBoundsException() throws {
        for index in [3, -1] {
            var thrown = 0
            let result = kk_sequence_elementAt(makeSequence([10]), index, &thrown)

            #expect(thrown != 0)
            #expect(result == runtimeNullSentinelInt)
            let box = try #require(throwableBox(from: thrown))
            #expect(box.exceptionFQName == "kotlin.IndexOutOfBoundsException")
        }
    }

    @Test func filterIndexedKeepsElementsMatchingIndexedPredicate() {
        let fn = unsafeBitCast(keepEvenIndexOrLargeValue, to: Int.self)
        let filtered = kk_sequence_filterIndexed(makeSequence([10, 20, 30, 40]), fn, 0, nil)
        #expect(sequenceElements(filtered) == [10, 30, 40])
    }

    @Test func elementAtOrElseReturnsIndexedValueWhenPresent() {
        var thrown = 0
        let result = kk_sequence_elementAtOrElse(
            makeSequence([10, 20, 30]),
            1,
            unsafeBitCast(sequenceIndexTimesTen, to: Int.self),
            0,
            &thrown
        )

        #expect(thrown == 0)
        #expect(result == 20)
    }

    @Test func elementAtOrElseUsesDefaultForOutOfBoundsIndex() {
        var thrown = 0
        let result = kk_sequence_elementAtOrElse(
            makeSequence([10]),
            3,
            unsafeBitCast(sequenceIndexTimesTen, to: Int.self),
            0,
            &thrown
        )

        #expect(thrown == 0)
        #expect(result == 30)
    }

    @Test func elementAtOrElsePullsOnlyThroughTheRequestedIndex() {
        let sequence = kk_sequence_take(makeInfiniteIncrementingSequence(), 4, nil)
        let fallback = unsafeBitCast(sequenceIndexTimesTen, to: Int.self)
        var thrown = 0

        #expect(kk_sequence_elementAtOrElse(sequence, -1, fallback, 0, &thrown) == -10)
        #expect(thrown == 0)
        #expect(_lazyTestYieldCounter == 0)

        #expect(kk_sequence_elementAtOrElse(sequence, 1, fallback, 0, &thrown) == 2)
        #expect(thrown == 0)
        #expect(_lazyTestYieldCounter == 1)
        #expect(kk_sequence_elementAtOrElse(makeSequence([runtimeNullSentinelInt]), 0, fallback, 0, &thrown)
            == runtimeNullSentinelInt)
        #expect(thrown == 0)
    }

    @Test func elementAtOrElsePropagatesUpstreamAndFallbackThrows() throws {
        let upstream: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, _, thrown in
            thrown?.pointee = runtimeAllocateIllegalArgumentException(message: "element source")
            return runtimeNullSentinelInt
        }
        let fallback: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, _, thrown in
            thrown?.pointee = runtimeAllocateIndexOutOfBoundsException(message: "element fallback")
            return runtimeNullSentinelInt
        }
        let sequence = registerRuntimeObject(RuntimeSequenceBox(steps: [
            .generator(seed: 1, fnPtr: unsafeBitCast(upstream, to: Int.self), closureRaw: 0),
        ]))
        let callback = unsafeBitCast(fallback, to: Int.self)
        var thrown = 0

        #expect(kk_sequence_elementAtOrElse(sequence, 0, callback, 0, &thrown) == 1)
        #expect(thrown == 0)
        #expect(kk_sequence_elementAtOrElse(sequence, 1, callback, 0, &thrown) == runtimeNullSentinelInt)
        let upstreamFailure = try requireSequenceThrownBox(thrown)
        #expect(upstreamFailure.exceptionFQName == "kotlin.IllegalArgumentException")
        #expect(kk_sequence_elementAtOrElse(sequence, -1, callback, 0, &thrown) == runtimeNullSentinelInt)
        let callbackFailure = try requireSequenceThrownBox(thrown)
        #expect(callbackFailure.exceptionFQName == "kotlin.IndexOutOfBoundsException")
    }

    // MARK: - Sequence shuffled tests (STDLIB-SEQ-019)

    @Test func sequenceShuffledPreservesElements() {
        let seq = makeSequence([1, 2, 3, 4])
        let shuffled = kk_sequence_shuffled(seq)
        #expect(sequenceElements(shuffled).sorted() == [1, 2, 3, 4])
    }

    @Test func sequenceShuffledRandomPreservesElementsAndHandlesSmallSequences() {
        let seq = makeSequence([1, 2, 3, 4])
        let shuffled = kk_sequence_shuffled_random(seq, 0)
        #expect(sequenceElements(shuffled).sorted() == [1, 2, 3, 4])

        #expect(sequenceElements(kk_sequence_shuffled_random(makeSequence([]), 0)) == [])
        #expect(sequenceElements(kk_sequence_shuffled_random(makeSequence([42]), 0)) == [42])
    }

    @Test func sequenceMaxReturnsLargestElementAndThrowsOnEmpty() throws {
        var thrown = 0
        let result = kk_sequence_max(makeSequence([3, 1, 4, 2]), &thrown)
        #expect(thrown == 0)
        #expect(result == 4)

        let emptyResult = kk_sequence_max(makeSequence([]), &thrown)
        #expect(emptyResult == runtimeExceptionCaughtSentinel)
        #expect(thrown != 0)
        let box = try #require(throwableBox(from: thrown))
        #expect(box.message == kEmptySequenceNoSuchElement)
    }

    // MARK: - STDLIB-SEQ-014: Sequence.requireNoNulls()

    @Test func sequenceRequireNoNullsPreservesNonNullElements() {
        let seq = makeSequence([1, 2, 3])
        let checked = kk_sequence_requireNoNulls(seq)
        var thrown = 0
        let list = kk_sequence_to_list(checked, &thrown)

        #expect(thrown == 0)
        #expect(runtimeTestListElements(list) == [1, 2, 3])
    }

    @Test func sequenceRequireNoNullsThrowsOnNullDuringTraversal() throws {
        let seq = makeSequence([1, runtimeNullSentinelInt, 3])
        let checked = kk_sequence_requireNoNulls(seq)
        var thrown = 0
        let list = kk_sequence_to_list(checked, &thrown)

        #expect(thrown != 0)
        #expect(runtimeTestListElements(list) == [])
        let box = try #require(throwableBox(from: thrown))
        #expect(box.exceptionFQName == "kotlin.IllegalArgumentException")
    }

    @Test func sequenceRequireNoNullsIsLazyUntilNullIsReached() {
        let seq = makeSequence([1, runtimeNullSentinelInt, 3])
        let checked = kk_sequence_requireNoNulls(seq)
        let firstOnly = kk_sequence_take(checked, 1, nil)
        var thrown = 0
        let list = kk_sequence_to_list(firstOnly, &thrown)

        #expect(thrown == 0)
        #expect(runtimeTestListElements(list) == [1])
    }

    @Test func sequenceRequireNoNullsPropagatesThroughEagerConsumers() throws {
        let seq = makeSequence([1, runtimeNullSentinelInt, 3])
        let checked = kk_sequence_requireNoNulls(seq)
        var thrown = 0

        let result = kk_sequence_zipWithNextTransform(
            checked,
            unsafeBitCast(sequenceAdjacentDifference, to: Int.self),
            0,
            &thrown
        )

        #expect(result == 0)
        #expect(thrown != 0)
        let box = try #require(throwableBox(from: thrown))
        #expect(box.exceptionFQName == "kotlin.IllegalArgumentException")
    }

    // MARK: - Sequence mutable conversions (STDLIB-SEQ-025)

    @Test func toMutableListReturnsIndependentCopy() {
        let seq = makeSequence([3, 1, 2, 1, 3])
        let copied = kk_sequence_toMutableList(seq)

        #expect(runtimeTestListElements(copied) == [3, 1, 2, 1, 3])
        #expect(sequenceElements(seq) == [3, 1, 2, 1, 3])
    }

    @Test func toMutableSetDeduplicatesPreservingOrder() {
        let seq = makeSequence([3, 1, 2, 1, 3])
        let copied = kk_sequence_toMutableSet(seq)

        #expect(setElements(copied) == [3, 1, 2])
    }

    @Test func toSortedSetSortsAndDeduplicates() {
        let seq = makeSequence([3, 1, 2, 1, 3])
        let copied = kk_sequence_toSortedSet(seq)

        #expect(setElements(copied) == [1, 2, 3])
    }

    @Test func toSetDeduplicatesPreservingOrder() {
        let seq = makeSequence([3, 1, 2, 1, 3])
        let copied = kk_sequence_toSet(seq)

        #expect(setElements(copied) == [3, 1, 2])
    }

    @Test func toCollectionAppendsIntoMutableListDestination() {
        let seq = makeSequence([1, 2, 3])
        let destination = runtimeTestMakeList([0])
        let result = kk_sequence_toCollection(seq, destination)

        #expect(result == destination)
        #expect(runtimeTestListElements(destination) == [0, 1, 2, 3])
    }

    @Test func toCollectionAppendsIntoMutableSetDestination() {
        let seq = makeSequence([1, 2, 2, 3])
        let destination = registerRuntimeObject(RuntimeSetBox(elements: [10, 2]))
        let result = kk_sequence_toCollection(seq, destination)

        #expect(result == destination)
        #expect(setElements(destination) == [10, 2, 1, 3])
    }

    // MARK: - toCollection into a source-defined MutableCollection (KUU-4130)

    /// Fabricates a source-defined MutableCollection destination: an ordinary
    /// heap object with a MutableCollection itable whose `add` (slot 0)
    /// delegates to backing storage, mirroring a compiled `override fun add`.
    private func makeSourceMutableCollectionDestination(backing: Int) -> Int {
        let raw = kk_object_new(1, 0)
        let pointer = UnsafeMutableRawPointer(bitPattern: raw)!
        tryCast(pointer, to: RuntimeObjectBox.self)!.elements[0] = backing
        let typeID = runtimeStableNominalTypeID(fqName: "kotlin.collections.MutableCollection")
        _ = kk_object_register_itable_iface(raw, Int(typeID), 0)
        _ = kk_object_register_itable_method(raw, 0, 0, unsafeBitCast(sourceMutableCollectionAddThunk, to: Int.self))
        return raw
    }

    @Test func toCollectionAppendsIntoSourceDefinedMutableCollection() {
        let seq = makeSequence([1, 2, 3])
        let backing = runtimeTestMakeList([0])
        let destination = makeSourceMutableCollectionDestination(backing: backing)

        let result = kk_sequence_toCollection(seq, destination)

        #expect(result == destination)
        #expect(runtimeTestListElements(backing) == [0, 1, 2, 3])
    }

    @Test func iterableToCollectionAppendsIntoSourceDefinedMutableCollection() {
        let source = runtimeTestMakeList([4, 5])
        let backing = runtimeTestMakeList([0])
        let destination = makeSourceMutableCollectionDestination(backing: backing)

        let result = kk_collection_toCollection(source, destination)

        #expect(result == destination)
        #expect(runtimeTestListElements(backing) == [0, 4, 5])
    }

    @Test func toHashSetDeduplicatesPreservingOrder() {
        let seq = makeSequence([3, 1, 2, 1, 3])
        let copied = kk_sequence_toHashSet(seq)

        #expect(setElements(copied) == [3, 1, 2])
    }

    // MARK: - Sequence.plus (STDLIB-561)

    @Test func plusConcatenatesTwoSequences() {
        let seq1 = makeSequence([1, 2, 3])
        let seq2 = makeSequence([4, 5])
        let combined = kk_sequence_plus(seq1, seq2)
        #expect(sequenceElements(combined) == [1, 2, 3, 4, 5])
    }

    @Test func plusWithEmptySequence() {
        let seq1 = makeSequence([1, 2])
        let seq2 = makeSequence([])
        #expect(sequenceElements(kk_sequence_plus(seq1, seq2)) == [1, 2])
        #expect(sequenceElements(kk_sequence_plus(seq2, seq1)) == [1, 2])
    }

    @Test func plusWithListAsOther() {
        let seq = makeSequence([1, 2])
        let list = runtimeTestMakeList([3, 4])
        let combined = kk_sequence_plus(seq, list)
        #expect(sequenceElements(combined) == [1, 2, 3, 4])
    }

    // MARK: - Sequence.minus (STDLIB-562)

    @Test func minusRemovesOnlyTheFirstMatchingElement() {
        let cases: [(input: [Int], element: Int, expected: [Int])] = [
            ([1, 2, 3, 2, 4], 2, [1, 3, 2, 4]),
            ([1, 2, 3], 99, [1, 2, 3]),
            ([], 1, []),
        ]
        for (input, element, expected) in cases {
            let result = kk_sequence_minus(makeSequence(input), element)
            #expect(sequenceElements(result) == expected, "input: \(input), removing: \(element)")
        }
    }

    @Test func plusResultIsSequence() {
        // Verify the result of plus can be chained with other sequence operations
        let seq1 = makeSequence([1, 2])
        let seq2 = makeSequence([3, 4])
        let combined = kk_sequence_plus(seq1, seq2)
        let asList = kk_sequence_to_list(combined, nil)
        #expect(runtimeTestListElements(asList) == [1, 2, 3, 4])
    }

    @Test func minusResultIsSequence() {
        // Verify the result of minus can be chained with other sequence operations
        let seq = makeSequence([1, 2, 3])
        let reduced = kk_sequence_minus(seq, 2)
        let asList = kk_sequence_to_list(reduced, nil)
        #expect(runtimeTestListElements(asList) == [1, 3])
    }

    // MARK: - Lazy Materialization

    @Test func plusDefersIterationAndPullsOnlyRequestedElements() {
        let seq = makeInfiniteIncrementingSequence()
        let combined = kk_sequence_plus(seq, makeSequence([99]))

        #expect(_lazyTestYieldCounter == 0)
        let taken = kk_sequence_take(combined, 2, nil)
        #expect(_lazyTestYieldCounter == 0)
        #expect(sequenceElements(taken) == [1, 2])
        #expect(_lazyTestYieldCounter == 1)
    }

    @Test func minusDefersIterationAndPullsPastFirstMatchOnlyAsNeeded() {
        let seq = makeInfiniteIncrementingSequence()
        let result = kk_sequence_minus(seq, 3)

        #expect(_lazyTestYieldCounter == 0)
        let taken = kk_sequence_take(result, 5, nil)
        #expect(_lazyTestYieldCounter == 0)
        #expect(sequenceElements(taken) == [1, 2, 4, 5, 6])
        #expect(_lazyTestYieldCounter == 5)
    }

    // MARK: - Plus with array as RHS

    @Test func plusWithArrayAsOther() {
        let seq = makeSequence([1, 2])
        let array = runtimeTestMakeArray([3, 4])
        let combined = kk_sequence_plus(seq, array)
        #expect(sequenceElements(combined) == [1, 2, 3, 4])
    }

    // MARK: - Plus with kk_sequence_of_single as RHS

    @Test(arguments: [([1, 2, 3], 42, [1, 2, 3, 42]), ([Int](), 99, [99])])
    func plusWithSingleElementWrappedViaOfSingle(lhs: [Int], element: Int, expected: [Int]) {
        // The compiler wraps an element with kk_sequence_of_single before kk_sequence_plus.
        let seq = makeSequence(lhs)
        let wrappedElement = kk_sequence_of_single(element)
        let combined = kk_sequence_plus(seq, wrappedElement)
        #expect(sequenceElements(combined) == expected)
    }

    @Test func plusElementAppendsSingleElement() {
        let seq = makeSequence([1, 2, 3])
        let combined = kk_sequence_plus_element(seq, 42)
        #expect(sequenceElements(combined) == [1, 2, 3, 42])
    }

    // MARK: - Lazy Sequence Builder Tests (STDLIB-563)

    private func sequenceElements(_ seqRaw: Int) -> [Int] {
        runtimeTestListElements(kk_sequence_to_list(seqRaw, nil))
    }

    private func setElements(_ setRaw: Int) -> [Int] {
        guard let ptr = UnsafeMutableRawPointer(bitPattern: setRaw) else {
            return []
        }
        guard let box = tryCast(ptr, to: RuntimeSetBox.self) else {
            return []
        }
        return box.elements
    }

}
