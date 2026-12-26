@testable import Runtime
import Testing
import RuntimeABI

extension RuntimeSequenceTests {
    @Test(arguments: [false, true])
    func factoryGeneratorRetriesProducerAfterException(seeded: Bool) throws {
        let nullable: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { context, thrown in
            let calls = UnsafeMutablePointer<Int>(bitPattern: context)!
            calls.pointee += 1
            if calls.pointee == 1 {
                thrown?.pointee = runtimeAllocateIllegalStateException(message: "retry")
                return 0
            }
            return calls.pointee == 2 ? 7 : runtimeNullSentinelInt
        }
        let next: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { context, value, thrown in
            let calls = UnsafeMutablePointer<Int>(bitPattern: context)!
            calls.pointee += 1
            if calls.pointee == 1 {
                thrown?.pointee = runtimeAllocateIllegalStateException(message: "retry")
                return 0
            }
            return calls.pointee == 2 ? value + 1 : runtimeNullSentinelInt
        }
        var calls = 0
        try withUnsafeMutablePointer(to: &calls) { pointer in
            let context = Int(bitPattern: pointer)
            let sequence = seeded
                ? __kk_sequence_generate(6, unsafeBitCast(next, to: Int.self), context)
                : __kk_sequence_generate_noarg(unsafeBitCast(nullable, to: Int.self), context)
            var thrown = 0
            let iterator = kk_sequence_box_iterator(sequence, &thrown)
            if seeded { #expect(kk_sequence_iterator_next(iterator, &thrown) == 6) }
            #expect(kk_sequence_iterator_hasNext(iterator, &thrown) == 0)
            let error = try #require(resolveRuntimeHandle(thrown, as: RuntimeThrowableBox.self))
            #expect(error.exceptionFQName == "kotlin.IllegalStateException")
            #expect(kk_sequence_iterator_hasNext(iterator, &thrown) == 1)
            #expect(thrown == 0)
            #expect(kk_sequence_iterator_hasNext(iterator, &thrown) == 1)
            #expect(pointer.pointee == 2)
            #expect(kk_sequence_iterator_next(iterator, &thrown) == 7)
            #expect(kk_sequence_iterator_hasNext(iterator, &thrown) == 0)
            #expect(thrown == 0)
            #expect(pointer.pointee == 3)
        }
    }

    @Test
    func factoryYieldAllInitialProbeFailureIsCatchable() throws {
        let inner: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { _, thrown in
            thrown?.pointee = runtimeAllocateIllegalArgumentException(message: "nested")
            return 0
        }
        let outer: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { iterator, builder, _ in
            _ = __kk_sequence_builder_yield(builder, 1)
            var nested = 0
            _ = __kk_sequence_builder_yieldAll_checked(builder, iterator, &nested)
            if nested != 0 { _ = __kk_sequence_builder_yield(builder, 2) }
            return 0
        }
        let nested = __kk_iterator_builder_build(unsafeBitCast(inner, to: Int.self))
        let sequence = __kk_sequence_builder_build(unsafeBitCast(outer, to: Int.self), nested)
        var thrown = 0
        let iterator = kk_sequence_box_iterator(sequence, &thrown)
        #expect(kk_sequence_iterator_next(iterator, &thrown) == 1)
        #expect(kk_sequence_iterator_next(iterator, &thrown) == 2)
        #expect(thrown == 0)
        #expect(kk_sequence_iterator_hasNext(iterator, &thrown) == 0)
        #expect(thrown == 0)
    }

    @Test
    func factoryYieldAllFailureAfterYieldIsNotCatchable() throws {
        let innerAfterYield: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { builder, thrown in
            _ = __kk_iterator_builder_yield(builder, 9)
            thrown?.pointee = runtimeAllocateIllegalArgumentException(message: "nested")
            return 0
        }
        let outer: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { iterator, builder, _ in
            _ = __kk_sequence_builder_yield(builder, 1)
            var nested = 0
            _ = __kk_sequence_builder_yieldAll_checked(builder, iterator, &nested)
            if nested != 0 { _ = __kk_sequence_builder_yield(builder, 2) }
            return 0
        }
        let nested = __kk_iterator_builder_build(unsafeBitCast(innerAfterYield, to: Int.self))
        let sequence = __kk_sequence_builder_build(unsafeBitCast(outer, to: Int.self), nested)
        var thrown = 0
        let iterator = kk_sequence_box_iterator(sequence, &thrown)
        #expect(kk_sequence_iterator_next(iterator, &thrown) == 1)
        #expect(kk_sequence_iterator_next(iterator, &thrown) == 9)
        #expect(thrown == 0)
        #expect(kk_sequence_iterator_hasNext(iterator, &thrown) == 0)
        let error = try #require(resolveRuntimeHandle(thrown, as: RuntimeThrowableBox.self))
        #expect(error.exceptionFQName == "kotlin.IllegalArgumentException")
        #expect(error.message == "nested")
        #expect(kk_sequence_iterator_hasNext(iterator, &thrown) == 0)
        let failed = try #require(resolveRuntimeHandle(thrown, as: RuntimeThrowableBox.self))
        #expect(failed.exceptionFQName == "kotlin.IllegalStateException")
    }

    @Test(arguments: [
        (0, [Int]()),
        (1, [1]),
        (3, [2, 1]),
        (4, [2, 2]),
    ])
    func factoryBuilderChunkedIteratorFlushesPartialChunkOnce(count: Int, expectedSizes: [Int]) {
        let producer: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { count, builder, _ in
            for value in 1..<(count + 1) { _ = __kk_sequence_builder_yield(builder, value) }
            return 0
        }
        let transform: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { context, chunk, _ in
            UnsafeMutablePointer<Int>(bitPattern: context)!.pointee += 1
            return kk_box_int(kk_list_size(chunk))
        }
        var calls = 0
        withUnsafeMutablePointer(to: &calls) { pointer in
            let sequence = __kk_sequence_builder_build(unsafeBitCast(producer, to: Int.self), count)
            var thrown = 0
            let chunks = kk_sequence_chunked_transform(sequence, 2, unsafeBitCast(transform, to: Int.self), Int(bitPattern: pointer), &thrown)
            let iterator = kk_sequence_box_iterator(chunks, &thrown)
            var sizes: [Int] = []
            while kk_sequence_iterator_hasNext(iterator, &thrown) != 0 {
                #expect(kk_sequence_iterator_hasNext(iterator, &thrown) == 1)
                sizes.append(kk_sequence_iterator_next(iterator, &thrown))
            }
            #expect(sizes == expectedSizes)
            #expect(pointer.pointee == sizes.count)
            #expect(kk_sequence_iterator_hasNext(iterator, &thrown) == 0)
            #expect(pointer.pointee == sizes.count)
            #expect(thrown == 0)
        }
    }

    @Test
    func factoryBuilderPartialChunkTransformPropagatesException() throws {
        let producer: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, builder, _ in
            _ = __kk_sequence_builder_yield(builder, 1)
            return 0
        }
        let transform: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, _, thrown in
            thrown?.pointee = runtimeAllocateIllegalArgumentException(message: "partial")
            return 0
        }
        var thrown = 0
        let sequence = __kk_sequence_builder_build(unsafeBitCast(producer, to: Int.self))
        let chunks = kk_sequence_chunked_transform(sequence, 2, unsafeBitCast(transform, to: Int.self), 0, &thrown)
        let iterator = kk_sequence_box_iterator(chunks, &thrown)
        #expect(kk_sequence_iterator_hasNext(iterator, &thrown) == 0)
        let error = try #require(resolveRuntimeHandle(thrown, as: RuntimeThrowableBox.self))
        #expect(error.message == "partial")
    }

    @Test
    func factoryBuilderChunkedTakeDoesNotFlushOrAdvanceAfterLimit() {
        let producer: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { context, builder, _ in
            let calls = UnsafeMutablePointer<Int>(bitPattern: context)!
            for value in 1...3 {
                calls.pointee += 1
                _ = __kk_sequence_builder_yield(builder, value)
            }
            return 0
        }
        let transform: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, chunk, _ in
            kk_box_int(kk_list_size(chunk))
        }
        var calls = 0
        withUnsafeMutablePointer(to: &calls) { pointer in
            let sequence = __kk_sequence_builder_build(unsafeBitCast(producer, to: Int.self), Int(bitPattern: pointer))
            var thrown = 0
            let chunks = kk_sequence_chunked_transform(sequence, 2, unsafeBitCast(transform, to: Int.self), 0, &thrown)
            let limited = kk_sequence_take(chunks, 1, nil)
            let iterator = kk_sequence_box_iterator(limited, &thrown)
            #expect(pointer.pointee == 0)
            #expect(kk_sequence_iterator_next(iterator, &thrown) == 2)
            #expect(pointer.pointee == 2)
            #expect(kk_sequence_iterator_hasNext(iterator, &thrown) == 0)
            #expect(pointer.pointee == 2)
            #expect(thrown == 0)
        }
    }
}

private let finiteSequenceNext: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { count, value, _ in
    value + 1 < count ? value + 1 : runtimeNullSentinelInt
}

private let countingSequenceNext: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { context, value, _ in
    let calls = UnsafeMutablePointer<Int>(bitPattern: context)!
    calls.pointee += 1
    return value + 1
}

private let nullableSequenceNext: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { context, _ in
    let state = UnsafeMutablePointer<Int>(bitPattern: context)!
    let value = state.pointee
    guard value < state[1] else { return runtimeNullSentinelInt }
    state.pointee += 1
    return value
}

extension RuntimeSequenceTests {
    @Test(arguments: [99_999, 100_000, 100_001, 150_000])
    func seededGeneratorTraversesAndMaterializesWithoutTruncation(count: Int) {
        let seq = __kk_sequence_generate(0, unsafeBitCast(finiteSequenceNext, to: Int.self), count)
        var thrown = 0
        #expect(kk_sequence_last(seq, &thrown) == count - 1)
        #expect(thrown == 0)
        #expect(kk_sequence_count(seq, &thrown) == count)
        #expect(thrown == 0)
        let list = kk_sequence_to_list(seq, &thrown)
        #expect(thrown == 0)
        #expect(kk_list_size(list) == count)
        #expect(kk_list_get(list, count - 1) == count - 1)
    }

    @Test(arguments: [99_999, 100_000, 100_001, 150_000])
    func nullableGeneratorTraversesAndMaterializesWithoutTruncation(count: Int) {
        var state = [0, count]
        state.withUnsafeMutableBufferPointer { buffer in
            let context = Int(bitPattern: buffer.baseAddress!)
            let fn = unsafeBitCast(nullableSequenceNext, to: Int.self)
            var thrown = 0
            #expect(kk_sequence_count(__kk_sequence_generate_noarg(fn, context), &thrown) == count)
            #expect(thrown == 0)
            buffer[0] = 0
            let list = kk_sequence_to_list(__kk_sequence_generate_noarg(fn, context), &thrown)
            #expect(thrown == 0)
            #expect(kk_list_size(list) == count)
            #expect(kk_list_get(list, count - 1) == count - 1)
        }
    }

    @Test(arguments: [false, true])
    func generatorIteratorPullsBeyondFormerLimit(nullable: Bool) {
        let count = 150_000
        var state = [0, count]
        state.withUnsafeMutableBufferPointer { buffer in
            let seq = nullable
                ? __kk_sequence_generate_noarg(unsafeBitCast(nullableSequenceNext, to: Int.self), Int(bitPattern: buffer.baseAddress!))
                : __kk_sequence_generate(0, unsafeBitCast(finiteSequenceNext, to: Int.self), count)
            var thrown = 0
            let iterator = kk_sequence_box_iterator(seq, &thrown)
            var seen = 0
            var last = -1
            while kk_sequence_iterator_hasNext(iterator, &thrown) != 0 {
                last = kk_sequence_iterator_next(iterator, &thrown)
                seen += 1
            }
            #expect(thrown == 0)
            #expect(seen == count)
            #expect(last == count - 1)
        }
    }

    @Test(arguments: [0, 1, 150_000])
    func infiniteGeneratorTakeStopsWithoutExtraCalls(count: Int) {
        var calls = 0
        withUnsafeMutablePointer(to: &calls) { pointer in
            let seq = __kk_sequence_generate(0, unsafeBitCast(countingSequenceNext, to: Int.self), Int(bitPattern: pointer))
            var thrown = 0
            let taken = kk_sequence_take(seq, count, nil)
            #expect(kk_sequence_count(taken, &thrown) == count)
            #expect(thrown == 0)
        }
        #expect(calls == max(0, count - 1))
    }

    @Test
    func builderIteratorPullsLazilyBeyondFormerLimit() {
        let builder: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { context, builderRaw, _ in
            let calls = UnsafeMutablePointer<Int>(bitPattern: context)!
            for value in 0 ..< 150_000 {
                calls.pointee += 1
                _ = __kk_sequence_builder_yield(builderRaw, value)
            }
            return 0
        }
        var calls = 0
        withUnsafeMutablePointer(to: &calls) { pointer in
            let seq = __kk_sequence_builder_build(unsafeBitCast(builder, to: Int.self), Int(bitPattern: pointer))
            var thrown = 0
            let iterator = kk_sequence_box_iterator(seq, &thrown)
            #expect(pointer.pointee == 0)
            #expect(kk_sequence_iterator_hasNext(iterator, &thrown) == 1)
            #expect(kk_sequence_iterator_hasNext(iterator, &thrown) == 1)
            #expect(pointer.pointee == 1)
            var seen = 0
            var last = -1
            while kk_sequence_iterator_hasNext(iterator, &thrown) != 0 {
                last = kk_sequence_iterator_next(iterator, &thrown)
                seen += 1
            }
            #expect(thrown == 0)
            #expect(seen == 150_000)
            #expect(last == 149_999)
        }
        #expect(calls == 150_000)
    }

    @Test(arguments: [false, true])
    func generatorMaterializationPropagatesExceptions(nullable: Bool) {
        let seededThrow: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { error, _, thrown in
            thrown?.pointee = error
            return 0
        }
        let nullableThrow: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { error, thrown in
            thrown?.pointee = error
            return 0
        }
        let error = runtimeAllocateIllegalStateException(message: "generator failed")
        let seq = nullable
            ? __kk_sequence_generate_noarg(unsafeBitCast(nullableThrow, to: Int.self), error)
            : __kk_sequence_generate(0, unsafeBitCast(seededThrow, to: Int.self), error)
        var thrown = 0
        _ = kk_sequence_to_list(seq, &thrown)
        #expect(thrown == error)
    }
}

#if canImport(Testing)
import Foundation

private let sequenceYieldAllInnerFunctionID = 734_402
private let sequenceYieldAllOuterFunctionID = 734_403
private let sequenceYieldAllTraceLock = NSLock()
nonisolated(unsafe) private var sequenceYieldAllTrace: [String] = []

private func appendSequenceYieldAllTrace(_ event: String) {
    sequenceYieldAllTraceLock.lock()
    defer { sequenceYieldAllTraceLock.unlock() }
    sequenceYieldAllTrace.append(event)
}

private func resetSequenceYieldAllTrace() {
    sequenceYieldAllTraceLock.lock()
    defer { sequenceYieldAllTraceLock.unlock() }
    sequenceYieldAllTrace = []
}

private func readSequenceYieldAllTrace() -> [String] {
    sequenceYieldAllTraceLock.lock()
    defer { sequenceYieldAllTraceLock.unlock() }
    return sequenceYieldAllTrace
}

private let sequenceYieldAllInnerLegacyEntry: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, builder, _ in
    appendSequenceYieldAllTrace("inner:1")
    _ = __kk_sequence_builder_yield(builder, 1)
    appendSequenceYieldAllTrace("inner:2")
    _ = __kk_sequence_builder_yield(builder, 2)
    appendSequenceYieldAllTrace("inner:3")
    _ = __kk_sequence_builder_yield(builder, 3)
    return 0
}

private let sequenceYieldAllInnerCpsEntry: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { continuation, _ in
    let builder = Int(kk_coroutine_launcher_arg_get(continuation, 1))
    switch kk_coroutine_state_enter(continuation, sequenceYieldAllInnerFunctionID) {
    case 0:
        appendSequenceYieldAllTrace("inner:1")
        _ = kk_coroutine_state_set_label(continuation, 1)
        return __kk_sequence_builder_yield(builder, 1)
    case 1:
        appendSequenceYieldAllTrace("inner:2")
        _ = kk_coroutine_state_set_label(continuation, 2)
        return __kk_sequence_builder_yield(builder, 2)
    case 2:
        appendSequenceYieldAllTrace("inner:3")
        _ = kk_coroutine_state_set_label(continuation, 3)
        return __kk_sequence_builder_yield(builder, 3)
    default:
        return kk_coroutine_state_exit(continuation, 0)
    }
}

private let sequenceYieldAllOuterLegacyEntry: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { source, builder, thrown in
    appendSequenceYieldAllTrace("outer:before")
    _ = __kk_sequence_builder_yieldAll_checked(builder, source, thrown)
    guard (thrown?.pointee ?? 0) == 0 else { return 0 }
    appendSequenceYieldAllTrace("outer:after")
    _ = __kk_sequence_builder_yield(builder, 99)
    return 0
}

private let sequenceYieldAllOuterCpsEntry: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { continuation, thrown in
    let source = Int(kk_coroutine_launcher_arg_get(continuation, 0))
    let builder = Int(kk_coroutine_launcher_arg_get(continuation, 1))
    switch kk_coroutine_state_enter(continuation, sequenceYieldAllOuterFunctionID) {
    case 0:
        appendSequenceYieldAllTrace("outer:before")
        _ = kk_coroutine_state_set_label(continuation, 1)
        let result = __kk_sequence_builder_yieldAll_checked(builder, source, thrown)
        if result == Int(bitPattern: kk_coroutine_suspended()) { return result }
        fallthrough
    case 1:
        appendSequenceYieldAllTrace("outer:after")
        _ = kk_coroutine_state_set_label(continuation, 2)
        return __kk_sequence_builder_yield(builder, 99)
    default:
        return kk_coroutine_state_exit(continuation, 0)
    }
}

extension RuntimeSequenceTests {
    @Test(arguments: [false, true], [false, true])
    func sequenceYieldAllPullsNestedBuilderOneElementAtATime(
        outerUsesCPS: Bool,
        innerUsesCPS: Bool
    ) {
        resetSequenceYieldAllTrace()

        let inner = innerUsesCPS
            ? __kk_sequence_builder_build_coro(
                unsafeBitCast(sequenceYieldAllInnerCpsEntry, to: Int.self),
                sequenceYieldAllInnerFunctionID,
                0
            )
            : __kk_sequence_builder_build(
                unsafeBitCast(sequenceYieldAllInnerLegacyEntry, to: Int.self)
            )
        let outer = outerUsesCPS
            ? __kk_sequence_builder_build_coro(
                unsafeBitCast(sequenceYieldAllOuterCpsEntry, to: Int.self),
                sequenceYieldAllOuterFunctionID,
                inner
            )
            : __kk_sequence_builder_build(
                unsafeBitCast(sequenceYieldAllOuterLegacyEntry, to: Int.self),
                inner
            )

        var thrown = 0
        let iterator = kk_sequence_box_iterator(outer, &thrown)
        #expect(thrown == 0)
        #expect(kk_sequence_iterator_next(iterator, &thrown) == 1)
        #expect(readSequenceYieldAllTrace() == ["outer:before", "inner:1"])
        #expect(kk_sequence_iterator_next(iterator, &thrown) == 2)
        #expect(readSequenceYieldAllTrace() == ["outer:before", "inner:1", "inner:2"])
        #expect(kk_sequence_iterator_next(iterator, &thrown) == 3)
        #expect(readSequenceYieldAllTrace() == ["outer:before", "inner:1", "inner:2", "inner:3"])
        #expect(kk_sequence_iterator_next(iterator, &thrown) == 99)
        #expect(readSequenceYieldAllTrace() == ["outer:before", "inner:1", "inner:2", "inner:3", "outer:after"])
        #expect(kk_sequence_iterator_hasNext(iterator, &thrown) == 0)
        #expect(thrown == 0)
    }
}
#endif

extension RuntimeSequenceTests {
    @Test(arguments: [false, true])
    func filterIndexedAcceptsRawAndBoxedBooleanPredicates(boxed: Bool) throws {
        let specs = RuntimeABISpec.allFunctions.filter { $0.name == "kk_sequence_filterIndexed" }
        #expect(specs.count == 1)
        let spec = try #require(specs.first)
        #expect(spec.isThrowing && spec.returnType == .intptr)
        #expect(spec.parameters.map(\.type) == [.intptr, .intptr, .intptr, .nullableIntptrPointer])
        let predicate: @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = { context, index, value, thrown in
            let state = UnsafeMutablePointer<(Bool, Bool, [Int])>(bitPattern: context)!
            state.pointee.2.append(index * 100 + value)
            if state.pointee.1 && index == 1 {
                thrown?.pointee = runtimeAllocateIllegalStateException(message: "indexed predicate")
                return kk_box_bool(0)
            }
            let keep = index % 2 == 0 ? 1 : 0
            return state.pointee.0 ? kk_box_bool(keep) : keep
        }
        #expect(kk_box_bool(0) != 0)
        for fails in [false, true] {
            var state = (boxed, fails, [Int]())
            try withUnsafeMutablePointer(to: &state) { context in
                var thrown = 123
                let filtered = kk_sequence_filterIndexed(
                    makeSequence([10, 20, 30, 40]), unsafeBitCast(predicate, to: Int.self),
                    Int(bitPattern: context), &thrown
                )
                #expect(thrown == 0 && context.pointee.2.isEmpty)
                let result = kk_sequence_to_list(filtered, &thrown)
                if fails {
                    #expect(result == runtimeNullSentinelInt)
                    let error = try #require(runtimeThrowableBox(from: thrown))
                    #expect(error.exceptionFQName == "kotlin.IllegalStateException")
                    #expect(error.message == "indexed predicate")
                    #expect(context.pointee.2 == [10, 120])
                } else {
                    #expect(thrown == 0)
                    #expect(runtimeTestListElements(result) == [10, 30])
                    #expect(context.pointee.2 == [10, 120, 230, 340])
                }
            }
        }
    }
}
