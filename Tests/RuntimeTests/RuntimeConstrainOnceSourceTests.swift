@testable import Runtime
import RuntimeABI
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

private let iteratorYieldAllFunctionID = 734_400
private let iteratorClosureEnvFunctionID = 734_401
private let iteratorYieldAllEntry: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { continuation, thrown in
    // Suspend-entry launcher ABI: slot 0 is the closure environment, slot 1
    // the SequenceScope receiver (KUU-1359).
    let source = Int(kk_coroutine_launcher_arg_get(continuation, 0))
    let builder = Int(kk_coroutine_launcher_arg_get(continuation, 1))
    switch kk_coroutine_state_enter(continuation, iteratorYieldAllFunctionID) {
    case 0:
        _ = kk_coroutine_state_set_label(continuation, 1)
        let result = __kk_sequence_builder_yieldAll_checked(builder, source, thrown)
        if result == Int(bitPattern: kk_coroutine_suspended()) { return result }
        fallthrough
    case 1:
        _ = kk_coroutine_state_set_label(continuation, 2)
        return __kk_sequence_builder_yield(builder, 99)
    default:
        return kk_coroutine_state_exit(continuation, 0)
    }
}

extension RuntimeSequenceTests {
    @Test
    func iteratorYieldAllLegacyResumesAfterDelegate() {
        let producer: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { builder, thrown in
            let source = registerRuntimeObject(RuntimeListBox(elements: [1, 2, 3]))
            _ = __kk_sequence_builder_yieldAll_checked(builder, source, thrown)
            _ = __kk_sequence_builder_yield(builder, 4)
            return 0
        }
        let iterator = __kk_iterator_builder_build(unsafeBitCast(producer, to: Int.self))
        var thrown = 0
        for value in 1...4 {
            #expect(kk_iterator_next(iterator, &thrown) == value)
        }
        #expect(kk_iterator_hasNext(iterator, &thrown) == 0)
        #expect(thrown == 0)
        for _ in 0..<2 {
            #expect(kk_iterator_next(iterator, &thrown) == 0)
            #expect(runtimeThrowableBox(from: thrown)?.exceptionFQName == "kotlin.NoSuchElementException")
        }
        #expect(kk_iterator_hasNext(iterator, &thrown) == 0)
        #expect(thrown == 0)
    }

    @Test(arguments: [false, true])
    func iteratorYieldAllCPSResumesAfterEntireDelegate(empty: Bool) {
        let source = registerRuntimeObject(RuntimeListBox(elements: empty ? [] : [1, 2, 3]))
        let iterator = __kk_iterator_builder_build_coro(
            unsafeBitCast(iteratorYieldAllEntry, to: Int.self), iteratorYieldAllFunctionID, source
        )
        var thrown = 0
        for value in (empty ? [] : [1, 2, 3]) + [99] {
            #expect(kk_iterator_hasNext(iterator, &thrown) == 1)
            #expect(kk_iterator_hasNext(iterator, &thrown) == 1)
            #expect(kk_iterator_next(iterator, &thrown) == value)
            #expect(thrown == 0)
        }
        #expect(kk_iterator_hasNext(iterator, &thrown) == 0)
        #expect(kk_iterator_hasNext(iterator, &thrown) == 0)
        #expect(thrown == 0)
        for _ in 0..<2 {
            #expect(kk_iterator_next(iterator, &thrown) == 0)
            #expect(runtimeThrowableBox(from: thrown)?.exceptionFQName == "kotlin.NoSuchElementException")
        }
        #expect(kk_iterator_hasNext(iterator, &thrown) == 0)
        #expect(thrown == 0)
    }

    @Test
    func iteratorYieldAllCPSAcceptsRuntimeRange() {
        let source = kk_op_rangeTo(1, 3)
        let iterator = __kk_iterator_builder_build_coro(
            unsafeBitCast(iteratorYieldAllEntry, to: Int.self), iteratorYieldAllFunctionID, source
        )
        var thrown = 0
        for value in 1...3 {
            #expect(kk_unbox_int(kk_iterator_next(iterator, &thrown)) == value)
        }
        #expect(kk_iterator_next(iterator, &thrown) == 99)
        #expect(kk_iterator_hasNext(iterator, &thrown) == 0)
        #expect(thrown == 0)
    }

    @Test
    func iteratorBuilderCPSDeliversClosureEnvironment() {
        // KUU-1359: the CPS producer's launcher ABI is (closureRaw, receiver) —
        // slot 0 carries the builder lambda's environment, slot 1 the
        // SequenceScope handle. Entries that capture external state read their
        // captures through slot 0.
        let captured = kk_box_int(123)
        let entry: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { continuation, _ in
            let env = Int(kk_coroutine_launcher_arg_get(continuation, 0))
            let builder = Int(kk_coroutine_launcher_arg_get(continuation, 1))
            switch kk_coroutine_state_enter(continuation, iteratorClosureEnvFunctionID) {
            case 0:
                _ = kk_coroutine_state_set_label(continuation, 1)
                return __kk_iterator_builder_yield(builder, env)
            default:
                return kk_coroutine_state_exit(continuation, 0)
            }
        }
        let iterator = __kk_iterator_builder_build_coro(
            unsafeBitCast(entry, to: Int.self), iteratorClosureEnvFunctionID, captured
        )
        var thrown = 0
        #expect(kk_iterator_hasNext(iterator, &thrown) == 1)
        #expect(kk_unbox_int(kk_iterator_next(iterator, &thrown)) == 123)
        #expect(kk_iterator_hasNext(iterator, &thrown) == 0)
        #expect(thrown == 0)
    }

    @Test(arguments: [false, true])
    func iteratorBuilderYieldResumesBeforeDeliveringFailure(usesCPS: Bool) {
        let legacy: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { builder, thrown in
            let failure = runtimeAllocateIllegalArgumentException(message: "after yield")
            let root = RuntimeGCRootedValue(failure)
            defer { withExtendedLifetime(root) {} }
            let result = __kk_iterator_builder_yield(builder, failure)
            thrown?.pointee = result == 0 ? failure
                : runtimeAllocateIllegalStateException(message: "legacy yield result")
            return 0
        }
        let cps: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { continuation, thrown in
            let failure = Int(kk_coroutine_launcher_arg_get(continuation, 0))
            let builder = Int(kk_coroutine_launcher_arg_get(continuation, 1))
            switch kk_coroutine_state_enter(continuation, 734_409) {
            case 0:
                _ = kk_coroutine_state_set_label(continuation, 1)
                let result = __kk_iterator_builder_yield(builder, failure)
                if result == Int(bitPattern: kk_coroutine_suspended()) { return result }
                thrown?.pointee = runtimeAllocateIllegalStateException(message: "CPS yield result")
                return 0
            default:
                thrown?.pointee = failure
                return 0
            }
        }
        let failure = runtimeAllocateIllegalArgumentException(message: "after yield")
        let root = RuntimeGCRootedValue(failure)
        defer { withExtendedLifetime(root) {} }
        let iterator = usesCPS
            ? __kk_iterator_builder_build_coro(unsafeBitCast(cps, to: Int.self), 734_409, failure)
            : __kk_iterator_builder_build(unsafeBitCast(legacy, to: Int.self))
        var thrown = failure
        #expect(kk_iterator_hasNext(iterator, &thrown) == 1)
        #expect(thrown == 0)
        #expect(kk_iterator_hasNext(iterator, &thrown) == 1)
        #expect(thrown == 0)
        let value = kk_iterator_next(iterator, &thrown)
        let valueRoot = RuntimeGCRootedValue(value)
        defer { withExtendedLifetime(valueRoot) {} }
        #expect(runtimeThrowableBox(from: value)?.message == "after yield")
        if usesCPS { #expect(value == failure) }
        #expect(thrown == 0)
        #expect(kk_iterator_hasNext(iterator, &thrown) == 0)
        #expect(thrown == value)
        #expect(runtimeThrowableBox(from: thrown)?.exceptionFQName == "kotlin.IllegalArgumentException")
        #expect(kk_iterator_hasNext(iterator, &thrown) == 0)
        #expect(runtimeThrowableBox(from: thrown)?.exceptionFQName == "kotlin.IllegalStateException")
    }

    @Test
    func iteratorBuilderYieldHasNoDirectThrownResultChannel() throws {
        let name = "__kk_iterator_builder_yield"
        let spec = try #require(RuntimeABISpec.byName[name])
        #expect(spec.parameters.map(\.name) == ["builderRaw", "value"])
        #expect(spec.parameterTypeStrings == ["intptr_t", "intptr_t"])
        #expect(spec.returnType == .intptr)
        #expect(!spec.isThrowing)
        #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
        let extern = try #require(RuntimeABIExterns.externDecl(named: name))
        #expect(extern.parameterTypes == spec.parameterTypeStrings)
        let checked = try #require(RuntimeABISpec.byName["__kk_sequence_builder_yieldAll_checked"])
        #expect(checked.isThrowing)
        #expect(checked.parameters.last?.name == "outThrown")
    }

    @Test
    func iteratorYieldAllCPSKeepsNestedIteratorLazyAndPropagatesFailure() throws {
        let inner: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { builder, thrown in
            _ = __kk_sequence_builder_yield(builder, 7)
            thrown?.pointee = runtimeAllocateIllegalArgumentException(message: "delegate failed")
            return 0
        }
        let source = __kk_iterator_builder_build(unsafeBitCast(inner, to: Int.self))
        let iterator = __kk_iterator_builder_build_coro(
            unsafeBitCast(iteratorYieldAllEntry, to: Int.self), iteratorYieldAllFunctionID, source
        )
        var thrown = 0
        #expect(kk_iterator_next(iterator, &thrown) == 7)
        #expect(thrown == 0)
        #expect(kk_iterator_hasNext(iterator, &thrown) == 0)
        let error = try #require(resolveRuntimeHandle(thrown, as: RuntimeThrowableBox.self))
        #expect(error.message == "delegate failed")
        #expect(kk_iterator_hasNext(iterator, &thrown) == 0)
        let failed = try #require(resolveRuntimeHandle(thrown, as: RuntimeThrowableBox.self))
        #expect(failed.exceptionFQName == "kotlin.IllegalStateException")
    }
}

extension RuntimeSequenceTests {
    @Test
    func longBuilderDirectAndDelegatedValuesDrainWithoutReplay() throws {
        let thunk: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, builder, thrown in
            for value in 1...2048 { _ = __kk_sequence_builder_yield(builder, value) }
            _ = __kk_sequence_builder_yieldAll_checked(builder, kk_op_rangeTo(2049, 4096), thrown)
            if thrown?.pointee == 0 { _ = __kk_sequence_builder_yield(builder, 4097) }
            return 0
        }
        let template = RuntimeSequenceCoroutine(fnPtr: unsafeBitCast(thunk, to: Int.self), closureRaw: 0)
        for _ in 0..<2 {
            let coroutine = template.freshIterator()
            var thrown = 0
            for expected in 1...4097 {
                guard case let .value(actual) = coroutine.nextElement(outThrown: &thrown) else {
                    Issue.record("Builder ended before value \(expected)")
                    return
                }
                // The delegated IntRange iterator yields boxed Int words; direct yields return the supplied raw words.
                if (2049...4096).contains(expected) {
                    #expect(kk_unbox_int(actual) == expected)
                } else {
                    #expect(actual == expected)
                }
                #expect(thrown == 0)
            }
            for _ in 0..<3 {
                if case .value = coroutine.nextElement(outThrown: &thrown) {
                    Issue.record("Exhausted builder must not replay values")
                }
                #expect(thrown == 0)
            }
        }
    }

    @Test
    func drainedBuilderDoesNotRetainYieldedManagedObject() {
        let thunk: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { value, builder, _ in
            _ = __kk_sequence_builder_yield(builder, value)
            return 0
        }
        let value = kk_object_new(0, 0x51_217)
        let weak = kk_weak_ref_create(value)
        var root = UnsafeMutableRawPointer(bitPattern: value)
        defer { _ = kk_object_release(weak) }
        let coroutine = RuntimeSequenceCoroutine(fnPtr: unsafeBitCast(thunk, to: Int.self), closureRaw: value)
        withUnsafeMutablePointer(to: &root) { rootSlot in
            _ = kk_register_global_root(rootSlot)
            defer { kk_unregister_global_root(rootSlot) }
            kk_gc_collect()
            kk_gc_collect()
            guard case let .value(actual) = coroutine.nextElement() else {
                Issue.record("Expected managed object from builder")
                return
            }
            #expect(actual == value)
            if case .value = coroutine.nextElement() { Issue.record("Expected end of builder") }
            kk_gc_collect()
            #expect(kk_weak_ref_get(weak) == value)
        }
        kk_gc_collect()
        kk_gc_collect()
        #expect(kk_weak_ref_get(weak) == runtimeNullSentinelInt)
        withExtendedLifetime(coroutine) {}
    }
}
