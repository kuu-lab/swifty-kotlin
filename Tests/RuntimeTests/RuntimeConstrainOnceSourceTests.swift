@testable import Runtime
import Testing

private let sequenceInterface = runtimeStableNominalTypeID(fqName: "kotlin.sequences.Sequence")
private let iteratorInterface = runtimeStableNominalTypeID(fqName: "kotlin.collections.Iterator")

private func sourceBox(_ raw: Int) -> RuntimeObjectBox? {
    guard let pointer = UnsafeMutableRawPointer(bitPattern: raw) else { return nil }
    return tryCast(pointer, to: RuntimeObjectBox.self)
}

// Sequence fields: iterator calls, iterator handle, optional acquisition error.
// Iterator fields: next calls, hasNext calls.
private let acquireIterator: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { raw, thrown in
    guard let box = sourceBox(raw) else { return 0 }
    box.elements[0] += 1
    if box.elements[2] != 0 {
        runtimeSetThrown(thrown, box.elements[2])
        return 0
    }
    return box.elements[1]
}
private let sourceHasNext: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { raw, _ in
    guard let box = sourceBox(raw) else { return 0 }
    box.elements[1] += 1
    return box.elements[0] < 3 ? 1 : 0
}
private let sourceNext: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { raw, thrown in
    guard let box = sourceBox(raw) else { return 0 }
    guard box.elements[0] < 3 else { return runtimeThrowIteratorExhausted(thrown) }
    box.elements[0] += 1
    return box.elements[0] * 10
}
private let incrementSourceValue: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, value, _ in
    value + 1
}

private func makeObservedSequence(error: Int = 0) -> (Int, Int) {
    let iterator = kk_object_new(2, 0)
    _ = kk_object_register_itable_iface(iterator, Int(iteratorInterface), 0)
    _ = kk_object_register_itable_method(iterator, 0, 0, unsafeBitCast(sourceHasNext, to: Int.self))
    _ = kk_object_register_itable_method(iterator, 0, 1, unsafeBitCast(sourceNext, to: Int.self))
    let sequence = kk_object_new(3, 0)
    _ = kk_array_set(sequence, 1, iterator, nil)
    _ = kk_array_set(sequence, 2, error, nil)
    _ = kk_object_register_itable_iface(sequence, Int(sequenceInterface), 0)
    _ = kk_object_register_itable_method(sequence, 0, 0, unsafeBitCast(acquireIterator, to: Int.self))
    return (sequence, iterator)
}

// The source stores only a weak reference, not the actual newly allocated
// iterator. This models a normal source Sequence.iterator() returning a new
// object whose lifetime must be maintained by its caller.
private let acquireFreshIterator: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { raw, _ in
    guard let box = sourceBox(raw) else { return 0 }
    box.elements[0] += 1
    let iterator = kk_object_new(2, 0)
    _ = kk_object_register_itable_iface(iterator, Int(iteratorInterface), 0)
    _ = kk_object_register_itable_method(iterator, 0, 0, unsafeBitCast(sourceHasNext, to: Int.self))
    _ = kk_object_register_itable_method(iterator, 0, 1, unsafeBitCast(sourceNext, to: Int.self))
    let weak = kk_weak_ref_create(iterator)
    _ = kk_array_set(raw, 1, weak, nil)
    return iterator
}

private let nestedSourceTransform: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { source, _, _ in
    source
}

@Suite(.runtimeIsolation(.all))
struct RuntimeConstrainOnceSourceTests {
    @Test(arguments: [false, true])
    func nestedCursorRootsFreshSourceIteratorOnlyForItsLifetime(flatMap: Bool) throws {
        let source = kk_object_new(2, 0)
        _ = kk_object_register_itable_iface(source, Int(sequenceInterface), 0)
        _ = kk_object_register_itable_method(source, 0, 0, unsafeBitCast(acquireFreshIterator, to: Int.self))
        let constrained = kk_sequence_constrainOnce(source)
        let singleton = kk_sequence_of_single(9)
        let nested = flatMap
            ? kk_sequence_flatMap(singleton, unsafeBitCast(nestedSourceTransform, to: Int.self), constrained)
            : kk_sequence_plus(constrained, singleton)
        var thrown = 0
        let outer = kk_sequence_box_iterator(nested, &thrown)
        try #require(outer != 0)
        #expect(thrown == 0)
        var releasedOuter = false
        defer {
            if !releasedOuter { _ = kk_object_release(outer) }
            _ = kk_object_release(nested)
            _ = kk_object_release(singleton)
            _ = kk_object_release(constrained)
        }

        #expect(kk_sequence_iterator_hasNext(outer, &thrown) == 1)
        #expect(thrown == 0)
        #expect(sourceBox(source)?.elements[0] == 1)
        let weak = try #require(sourceBox(source)?.elements[1])
        try #require(weak != 0)
        defer { _ = kk_object_release(weak) }

        // Retire the temporary return handoff before collection, just as a
        // generated caller would after installing its owned roots. No root
        // is added by the test for the newly allocated underlying iterator.
        func collectWithoutTransientReturnRoots() {
            let threadID = runtimeGCCurrentThreadID()
            runtimeStorage.withGCLock { state in
                clearTransientReturnHandoffsLocked(threadID: threadID, state: &state)
            }
            kk_gc_collect()
        }

        collectWithoutTransientReturnRoots()
        // Never call the cursor if the weak witness says its iterator died.
        try #require(kk_weak_ref_get(weak) != runtimeNullSentinelInt,
                     "A live nested cursor must root its underlying iterator")
        #expect(kk_sequence_iterator_next(outer, &thrown) == 10)
        #expect(thrown == 0)
        #expect(kk_sequence_box_iterator(constrained, &thrown) == 0)
        #expect(thrown != 0)

        #expect(kk_object_release(outer) == 1)
        releasedOuter = true
        collectWithoutTransientReturnRoots()
        #expect(kk_weak_ref_get(weak) == runtimeNullSentinelInt,
                "Releasing the last cursor must not leak its underlying iterator")
    }

    @Test
    func sourceViewAcquiresExactlyOneIteratorAndDoesNotPrefetch() throws {
        let (source, iterator) = makeObservedSequence()
        let sourceState = try #require(sourceBox(source))
        let iteratorState = try #require(sourceBox(iterator))
        let constrained = kk_sequence_constrainOnce(source)
        #expect(sourceState.elements[0] == 0)
        #expect(iteratorState.elements == [0, 0])
        let roots = runtimeStorage.withGCLock { state in
            Set(state.retainedObjectHeapFields[UInt(bitPattern: constrained)]?.values.map { $0 } ?? [])
        }
        #expect(roots.contains(UInt(bitPattern: source)))

        var thrown = 0
        let first = kk_sequence_box_iterator(constrained, &thrown)
        #expect(first != 0)
        #expect(thrown == 0)
        let iteratorRoots = runtimeStorage.withGCLock { state in
            Set(state.retainedObjectHeapFields[UInt(bitPattern: first)]?.values.map { $0 } ?? [])
        }
        #expect(iteratorRoots.contains(UInt(bitPattern: iterator)))
        #expect(sourceState.elements[0] == 1)
        #expect(iteratorState.elements == [0, 0])
        #expect(kk_sequence_iterator_hasNext(first, &thrown) == 1)
        #expect(kk_sequence_iterator_hasNext(first, &thrown) == 1)
        #expect(iteratorState.elements == [0, 2])
        #expect(kk_sequence_iterator_next(first, &thrown) == 10)
        #expect(iteratorState.elements == [1, 2])

        #expect(kk_sequence_box_iterator(constrained, &thrown) == 0)
        #expect(try #require(resolveRuntimeHandle(thrown, as: RuntimeThrowableBox.self)).exceptionFQName == "kotlin.IllegalStateException")
        #expect(sourceState.elements[0] == 1)
        #expect(iteratorState.elements == [1, 2])
        #expect(kk_sequence_iterator_next(first, &thrown) == 20)
        #expect(thrown == 0)
    }

    @Test
    func sourceAcquisitionExceptionConsumesTheOneShotView() throws {
        let exception = runtimeAllocateException(message: "iterator")
        let (source, iterator) = makeObservedSequence(error: exception)
        let constrained = kk_sequence_constrainOnce(source)
        var thrown = 0
        #expect(kk_sequence_box_iterator(constrained, &thrown) == 0)
        #expect(thrown == exception)
        #expect(kk_sequence_box_iterator(constrained, &thrown) == 0)
        #expect(try #require(resolveRuntimeHandle(thrown, as: RuntimeThrowableBox.self)).exceptionFQName == "kotlin.IllegalStateException")
        #expect(sourceBox(source)?.elements[0] == 1)
        #expect(sourceBox(iterator)?.elements == [0, 0])
    }

    @Test
    func mappedAndTakenViewShortCircuitsAndSharesConsumption() throws {
        let (source, iterator) = makeObservedSequence()
        let constrained = kk_sequence_constrainOnce(source)
        let mapped = kk_sequence_map(constrained, unsafeBitCast(incrementSourceValue, to: Int.self), 0)
        var thrown = 0
        let taken = kk_sequence_take(mapped, 1, &thrown)
        #expect(sourceBox(source)?.elements[0] == 0)
        #expect(sourceBox(iterator)?.elements == [0, 0])
        let box = try #require(runtimeSequenceBox(from: taken))
        #expect(evaluateSequence(box, outThrown: &thrown) == [11])
        #expect(thrown == 0)
        #expect(sourceBox(source)?.elements[0] == 1)
        #expect(sourceBox(iterator)?.elements == [1, 1])
        #expect(kk_sequence_box_iterator(constrained, &thrown) == 0)
        #expect(thrown != 0)
    }
}
