@testable import Runtime
import Testing

private let checkedSequenceID = runtimeStableNominalTypeID(fqName: "kotlin.sequences.Sequence")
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

private func sourceSequence(value: Int, failure: Int, phase: Int) -> (Int, Int) {
    let iterator = kk_object_new(4, 0)
    _ = kk_array_set(iterator, 0, value, nil)
    _ = kk_array_set(iterator, 1, 0, nil)
    _ = kk_array_set(iterator, 2, failure, nil)
    _ = kk_array_set(iterator, 3, phase, nil)
    runtimeRegisterObjectType(rawValue: iterator, classID: checkedIteratorID)
    _ = kk_object_register_itable_iface(iterator, Int(checkedIteratorID), 0)
    _ = kk_object_register_itable_method(iterator, 0, 0, unsafeBitCast(checkedSourceHasNext, to: Int.self))
    _ = kk_object_register_itable_method(iterator, 0, 1, unsafeBitCast(checkedSourceNext, to: Int.self))
    let seq = kk_object_new(2, 0)
    _ = kk_array_set(seq, 0, iterator, nil)
    _ = kk_array_set(seq, 1, phase == 3 ? failure : 0, nil)
    runtimeRegisterObjectType(rawValue: seq, classID: checkedSequenceID)
    _ = kk_object_register_itable_iface(seq, Int(checkedSequenceID), 0)
    _ = kk_object_register_itable_method(seq, 0, 0, unsafeBitCast(checkedSourceIterator, to: Int.self))
    return (seq, iterator)
}

// Lifetime probe source fields: failure, collection phase (0 = fresh iterator,
// 2/3 = first element, 4 = deliberate checked throw after probing at 2), weak iterator, weak first element, observed liveness,
// hasNext count, optionally owned iterator. The source is explicitly rooted by
// the test. A dead weak referent produces a checked exception before raw reuse.
private let toListLifetimeHasNext: KKFunctionEntryPoint1 = { receiver, outThrown in
    let source = kk_array_get(receiver, 0, nil)
    let phase = kk_array_get(source, 1, nil)
    let check = kk_array_get(source, 5, nil) + 1
    _ = kk_array_set(source, 5, check, nil)
    // Resolve only the rooted source before collection. Never read the
    // iterator or list value after GC unless the weak witness is alive.
    let collectionProbe = phase == 4 ? 2 : phase
    if (phase == 0 && check == 1) || check == collectionProbe {
        let weak = kk_array_get(source, phase == 0 ? 2 : 3, nil)
        let threadID = runtimeGCCurrentThreadID()
        runtimeStorage.withGCLock { state in
            clearTransientReturnHandoffsLocked(threadID: threadID, state: &state)
        }
        kk_gc_collect()
        let live = kk_weak_ref_get(weak) != runtimeNullSentinelInt
        _ = kk_array_set(source, 4, live ? 1 : -1, nil)
        if !live || phase == 4 {
            outThrown?.pointee = kk_array_get(source, 0, nil)
            return 0
        }
    }
    outThrown?.pointee = 0
    if phase == 0 { return 0 }
    return kk_array_get(receiver, 1, nil) < 2 ? 1 : 0
}
private let toListLifetimeNext: KKFunctionEntryPoint1 = { receiver, outThrown in
    let source = kk_array_get(receiver, 0, nil)
    let index = kk_array_get(receiver, 1, nil)
    _ = kk_array_set(receiver, 1, index + 1, nil)
    outThrown?.pointee = 0
    if index != 0 { return 2 }
    let value = kk_object_new(1, 0)
    let weak = kk_weak_ref_create(value)
    _ = kk_array_set(source, 3, weak, nil)
    return value
}
private let toListLifetimeIterator: KKFunctionEntryPoint1 = { source, outThrown in
    let iterator = kk_object_new(2, 0)
    _ = kk_array_set(iterator, 0, source, nil)
    runtimeRegisterObjectType(rawValue: iterator, classID: checkedIteratorID)
    _ = kk_object_register_itable_iface(iterator, Int(checkedIteratorID), 0)
    _ = kk_object_register_itable_method(iterator, 0, 0, unsafeBitCast(toListLifetimeHasNext, to: Int.self))
    _ = kk_object_register_itable_method(iterator, 0, 1, unsafeBitCast(toListLifetimeNext, to: Int.self))
    _ = kk_array_set(source, 2, kk_weak_ref_create(iterator), nil)
    // Isolate element lifetime from iterator lifetime in the element cases.
    if kk_array_get(source, 1, nil) != 0 {
        _ = kk_array_set(source, 6, iterator, nil)
    }
    outThrown?.pointee = 0
    return iterator
}

@Suite(.runtimeIsolation(.all))
struct RuntimeCheckedSequenceMaterializationTests {
    @Test(arguments: [0, 2, 3, 4])
    func sourceToListKeepsFreshIteratorAndPreviouslyReturnedElementAliveAtProbe(phase: Int) throws {
        let source = kk_object_new(7, 0)
        let marker = kk_illegal_state_exception_new()
        _ = kk_array_set(source, 0, marker, nil)
        _ = kk_array_set(source, 1, phase, nil)
        runtimeRegisterObjectType(rawValue: source, classID: checkedSequenceID)
        _ = kk_object_register_itable_iface(source, Int(checkedSequenceID), 0)
        _ = kk_object_register_itable_method(source, 0, 0, unsafeBitCast(toListLifetimeIterator, to: Int.self))
        let roots = [source, marker].map(RuntimeGCRootedValue.init)
        defer {
            // Weak boxes are valid independently of their referents.
            for index in [2, 3] {
                let weak = kk_array_get(source, index, nil)
                _ = kk_array_set(source, index, 0, nil)
                if weak != 0 { _ = kk_object_release(weak) }
            }
            withExtendedLifetime(roots) {}
        }

        var thrown = 123
        let result = kk_sequence_to_list(source, &thrown)
        let observed = kk_array_get(source, 4, nil)
        #expect(observed == 1, "managed iterator/element died at the selected callback probe")
        func collectAfterHandoff() {
            let threadID = runtimeGCCurrentThreadID()
            runtimeStorage.withGCLock { state in
                clearTransientReturnHandoffsLocked(threadID: threadID, state: &state)
            }
            kk_gc_collect()
        }
        if phase == 4 {
            #expect(thrown == marker)
            #expect(result == runtimeNullSentinelInt)
            // No list takes ownership on intentional failure; scoped roots
            // must be gone when the terminal returns, even after a live probe.
            collectAfterHandoff()
            #expect(kk_weak_ref_get(kk_array_get(source, 3, nil)) == runtimeNullSentinelInt)
            return
        }
        #expect(thrown == 0)
        guard observed == 1, thrown == 0 else {
            // Lifetime failure is recorded and propagated by the callback
            // without dereferencing the collected raw pointer.
            #expect(thrown == marker)
            #expect(result == runtimeNullSentinelInt)
            return
        }
        if phase == 0 {
            #expect(runtimeTestListElements(result).isEmpty)
            collectAfterHandoff()
            // The iterator has no source owner and is no longer needed.
            #expect(kk_weak_ref_get(kk_array_get(source, 2, nil)) == runtimeNullSentinelInt)
            _ = kk_object_release(result)
        } else {
            // The actual registered list, not a leaked temporary traversal
            // root, must now retain the collected element.
            let weak = kk_array_get(source, 3, nil)
            do {
                // Generated callers root their live reference result in a
                // GC frame. Model that caller-owned root explicitly here.
                let resultRoot = RuntimeGCRootedValue(result)
                defer { withExtendedLifetime(resultRoot) {} }
                collectAfterHandoff()
                let liveValue = kk_weak_ref_get(weak)
                #expect(liveValue != runtimeNullSentinelInt)
                if liveValue != runtimeNullSentinelInt {
                    #expect(runtimeTestListElements(result) == [liveValue, 2])
                }
            }
            _ = kk_object_release(result)
            // The weak read itself creates a temporary handoff; retire it
            // before testing that no scope pin or list ownership remains.
            collectAfterHandoff()
            #expect(kk_weak_ref_get(weak) == runtimeNullSentinelInt)
        }
    }

    @Test(arguments: [1, 2, 3])
    func compatibilityTerminalsDoNotReturnPartialLists(phase: Int) {
        let failure = kk_illegal_state_exception_new()
        let pair = kk_pair_new(7, 9)
        var thrown = 123
        for call in [kk_sequence_toMutableList, kk_sequence_unzip, kk_sequence_to_list] {
            let (sequence, iterator) = sourceSequence(value: pair, failure: failure, phase: phase)
            #expect(call(sequence, &thrown) == runtimeNullSentinelInt)
            #expect(thrown == failure)
            #expect(kk_array_get(iterator, 1, nil) == (phase == 3 ? 0 : 1))
        }
    }

    @Test(arguments: [false, true], [false, true])
    func rawFlatMapCountStopsAfterNestedSourceIteratorFailure(indexed: Bool, fails: Bool) {
        let failure = kk_illegal_state_exception_new()
        let failureRoot = RuntimeGCRootedValue(failure)
        let (first, _) = sourceSequence(value: 10, failure: failure, phase: fails ? 3 : 0)
        let firstRoot = RuntimeGCRootedValue(first)
        let (second, _) = sourceSequence(value: 20, failure: 0, phase: 0)
        let secondRoot = RuntimeGCRootedValue(second)
        let context = runtimeTestMakeArray([first, second, 0])
        let contextRoot = RuntimeGCRootedValue(context)
        defer {
            withExtendedLifetime(failureRoot) {}
            withExtendedLifetime(firstRoot) {}
            withExtendedLifetime(secondRoot) {}
            withExtendedLifetime(contextRoot) {}
        }
        let transform: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { ctx, value, thrown in
            _ = kk_array_set(ctx, 2, kk_array_get(ctx, 2, nil) + 1, nil)
            thrown?.pointee = 0
            return kk_array_get(ctx, value - 1, nil)
        }
        let indexedTransform: @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = { ctx, index, _, thrown in
            _ = kk_array_set(ctx, 2, kk_array_get(ctx, 2, nil) + 1, nil)
            thrown?.pointee = 0
            return kk_array_get(ctx, index, nil)
        }
        let source = kk_sequence_from_list(runtimeTestMakeList([1, 2]))
        let sourceRoot = RuntimeGCRootedValue(source)
        defer { withExtendedLifetime(sourceRoot) {} }
        let flat = indexed
            ? kk_sequence_flatMapIndexed(source, unsafeBitCast(indexedTransform, to: Int.self), context)
            : kk_sequence_flatMap(source, unsafeBitCast(transform, to: Int.self), context)
        let flatRoot = RuntimeGCRootedValue(flat)
        defer { withExtendedLifetime(flatRoot) {} }
        var thrown = 0
        let count = kk_sequence_count(flat, &thrown)
        #expect(count == (fails ? 0 : 4))
        #expect(thrown == (fails ? failure : 0))
        #expect(kk_array_get(context, 2, nil) == (fails ? 1 : 2))
    }

    @Test(arguments: [false, true], [false, true])
    func flatMapCheckedMaterializationStopsAfterNestedFailure(indexed: Bool, fails: Bool) {
        let failure = kk_illegal_state_exception_new()
        let failureRoot = RuntimeGCRootedValue(failure)
        defer { withExtendedLifetime(failureRoot) {} }
        let generator: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { cause, thrown in
            thrown?.pointee = cause
            return 0
        }
        let first = fails
            ? __kk_sequence_generate_noarg(unsafeBitCast(generator, to: Int.self), failure)
            : registerRuntimeObject(RuntimeSequenceBox(steps: [.source(elements: [10])]))
        let second = registerRuntimeObject(RuntimeSequenceBox(steps: [.source(elements: [20])]))
        let firstRoot = RuntimeGCRootedValue(first)
        let secondRoot = RuntimeGCRootedValue(second)
        defer {
            withExtendedLifetime(firstRoot) {}
            withExtendedLifetime(secondRoot) {}
        }
        let context = kk_object_new(3, 0)
        let contextRoot = RuntimeGCRootedValue(context)
        defer { withExtendedLifetime(contextRoot) {} }
        _ = kk_array_set(context, 0, first, nil)
        _ = kk_array_set(context, 1, second, nil)
        _ = kk_array_set(context, 2, 0, nil)
        let transform: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { context, value, thrown in
            _ = kk_array_set(context, 2, kk_array_get(context, 2, nil) + 1, nil)
            thrown?.pointee = 0
            return kk_array_get(context, value - 1, nil)
        }
        let indexedTransform: @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = { context, index, _, thrown in
            _ = kk_array_set(context, 2, kk_array_get(context, 2, nil) + 1, nil)
            thrown?.pointee = 0
            return kk_array_get(context, index, nil)
        }
        let source = registerRuntimeObject(RuntimeSequenceBox(steps: [.source(elements: [1, 2])]))
        let sourceRoot = RuntimeGCRootedValue(source)
        defer { withExtendedLifetime(sourceRoot) {} }
        let flat = indexed
            ? kk_sequence_flatMapIndexed(source, unsafeBitCast(indexedTransform, to: Int.self), context)
            : kk_sequence_flatMap(source, unsafeBitCast(transform, to: Int.self), context)
        let flatRoot = RuntimeGCRootedValue(flat)
        defer { withExtendedLifetime(flatRoot) {} }
        var thrown = 0
        let result = kk_sequence_to_list(flat, &thrown)
        #expect(kk_array_get(context, 2, nil) == (fails ? 1 : 2))
        if fails {
            #expect(result == runtimeNullSentinelInt)
            #expect(thrown == failure)
        } else {
            #expect(thrown == 0)
            #expect(runtimeTestListElements(result) == [10, 20])
        }
    }

    @Test(arguments: [false, true])
    func toMapKeepsFirstKeyIdentityAndLastValue(sequence: Bool) throws {
        let first = runtimeMakeStringRaw("key")
        let equal = runtimeMakeStringRaw("key")
        let other = runtimeMakeStringRaw("other")
        #expect(first != equal)
        let pairs = [kk_pair_new(first, 1), kk_pair_new(other, 2), kk_pair_new(equal, 3)]
        let list = runtimeTestMakeList(pairs)
        let input = sequence ? kk_sequence_from_list(list) : list
        var thrown = 123
        let result = kk_sequence_toMap(input, &thrown)
        #expect(thrown == 0)
        let box = try #require(resolveRuntimeHandle(result, as: RuntimeMapBox.self))
        #expect(box.keys == [first, other])
        #expect(box.values == [3, 2])
        #expect(kk_map_get(result, equal) == 3)
        let empty = runtimeTestMakeList([])
        let emptyInput = sequence ? kk_sequence_from_list(empty) : empty
        #expect(kk_map_size(kk_sequence_toMap(emptyInput, nil)) == 0)
    }

    @Test
    func toMapKeepsSourceSequenceFailureAndNormalPairSemantics() {
        let pair = kk_pair_new(7, 9)
        let failure = kk_illegal_state_exception_new()
        var thrown = 123
        for phase in [0, 1, 2, 3] {
            let (source, iterator) = sourceSequence(value: pair, failure: failure, phase: phase)
            let result = kk_sequence_toMap(source, &thrown)
            if phase == 0 {
                #expect(thrown == 0)
                #expect(kk_map_size(result) == 1)
                #expect(kk_map_get(result, 7) == 9)
            } else {
                #expect(result == runtimeNullSentinelInt)
                #expect(thrown == failure)
            }
            #expect(kk_array_get(iterator, 1, nil) == (phase == 0 ? 2 : phase == 3 ? 0 : 1))
        }

        let (source, _) = sourceSequence(value: pair, failure: 0, phase: 0)
        #expect(kk_map_get(kk_sequence_toMap(source, nil), 7) == 9)
        let throwingGenerator: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { cause, thrown in
            thrown?.pointee = cause
            return 0
        }
        let native = __kk_sequence_generate_noarg(unsafeBitCast(throwingGenerator, to: Int.self), failure)
        #expect(kk_sequence_toMap(native, &thrown) == runtimeNullSentinelInt)
        #expect(thrown == failure)

    }

    @Test
    func compatibilityTerminalsPreserveNormalPairsAndCopiedValues() {
        let pair = kk_pair_new(7, 9)
        var thrown = 123
        let (first, _) = sourceSequence(value: pair, failure: 0, phase: 0)
        let list = kk_sequence_toMutableList(first, &thrown)
        #expect(thrown == 0)
        #expect(runtimeTestListElements(list) == [pair, pair])
        let (second, _) = sourceSequence(value: pair, failure: 0, phase: 0)
        let unzipped = kk_sequence_unzip(second, &thrown)
        #expect(thrown == 0)
        #expect(runtimeTestListElements(kk_pair_first(unzipped)) == [7, 7])
        #expect(runtimeTestListElements(kk_pair_second(unzipped)) == [9, 9])
    }

    @Test(arguments: ["plain", "delegated", "concat", "minus"], [false, true])
    func sourceKindsPreserveTraversalAndTransformDispatch(kind: String, iterator: Bool) {
        let (delegated, _) = sourceSequence(value: 2, failure: 0, phase: 0)
        var roots = [RuntimeGCRootedValue(delegated)]
        defer { withExtendedLifetime(roots) {} }
        let plain = registerRuntimeObject(RuntimeSequenceBox(steps: [.source(elements: [2, 2])]))
        roots.append(RuntimeGCRootedValue(plain))
        let delegatedBox = registerRuntimeObject(RuntimeSequenceBox(steps: [.delegatedSource(raw: delegated)]))
        roots.append(RuntimeGCRootedValue(delegatedBox))
        let source: Int
        let expected: [Int]
        switch kind {
        case "plain": source = plain; expected = [2, 2]
        case "delegated": source = delegatedBox; expected = [2, 2]
        case "concat": source = kk_sequence_plus_element(delegatedBox, 3); expected = [2, 2, 3]
        default: source = kk_sequence_minus(delegatedBox, 2); expected = [2]
        }
        roots.append(RuntimeGCRootedValue(source))
        let context = kk_array_new(1)
        roots.append(RuntimeGCRootedValue(context))
        _ = kk_array_set(context, 0, 0, nil)
        let transform: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { context, value, thrown in
            _ = kk_array_set(context, 0, kk_array_get(context, 0, nil) + 1, nil)
            thrown?.pointee = 0
            return value + 10
        }
        let mapped = kk_sequence_map(source, unsafeBitCast(transform, to: Int.self), context)
        roots.append(RuntimeGCRootedValue(mapped))
        #expect(kk_array_get(context, 0, nil) == 0)
        var thrown = 0
        var values: [Int] = []
        if iterator {
            let handle = kk_sequence_box_iterator(mapped, &thrown)
            let iteratorRoot = RuntimeGCRootedValue(handle)
            defer { withExtendedLifetime(iteratorRoot) {} }
            while kk_sequence_iterator_hasNext(handle, &thrown) != 0 {
                #expect(kk_sequence_iterator_hasNext(handle, &thrown) == 1)
                values.append(kk_sequence_iterator_next(handle, &thrown))
            }
        } else {
            values = runtimeTestListElements(kk_sequence_to_list(mapped, &thrown))
        }
        #expect(thrown == 0)
        #expect(values == expected.map { $0 + 10 })
        #expect(kk_array_get(context, 0, nil) == expected.count)
    }
}

extension RuntimeCheckedSequenceMaterializationTests {
    @Test(arguments: [false, true])
    func indexedForwardingPreservesTakeAndExceptionBoundaries(fails: Bool) {
        let failure = kk_illegal_state_exception_new()
        let failureRoot = RuntimeGCRootedValue(failure)
        defer { withExtendedLifetime(failureRoot) {} }
        let context = kk_array_new(4)
        let contextRoot = RuntimeGCRootedValue(context)
        defer { withExtendedLifetime(contextRoot) {} }
        _ = kk_array_set(context, 0, 0, nil)
        _ = kk_array_set(context, 1, 0, nil)
        _ = kk_array_set(context, 2, 0, nil)
        _ = kk_array_set(context, 3, fails ? failure : 0, nil)
        let indexed: @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = { context, index, value, thrown in
            _ = kk_array_set(context, 0, kk_array_get(context, 0, nil) + 1, nil)
            let failure = kk_array_get(context, 3, nil)
            if index == 1 && failure != 0 {
                thrown?.pointee = failure
                return 0
            }
            return index * 10 + value
        }
        let filter: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { context, value, _ in
            _ = kk_array_set(context, 1, kk_array_get(context, 1, nil) + 1, nil)
            return kk_box_bool(value == 1 ? 0 : 1)
        }
        let action: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { context, _, _ in
            _ = kk_array_set(context, 2, kk_array_get(context, 2, nil) + 1, nil)
            return 0
        }
        let seq = RuntimeSequenceBox(steps: [
            .source(elements: [1, 2, 3, 4]),
            .mapIndexedStep(fnPtr: unsafeBitCast(indexed, to: Int.self), closureRaw: context),
            .filterStep(fnPtr: unsafeBitCast(filter, to: Int.self), closureRaw: context),
            .onEachStep(fnPtr: unsafeBitCast(action, to: Int.self), closureRaw: context),
            .takeStep(count: 2),
        ])
        var thrown = 0
        let values = evaluateSequence(seq, outThrown: &thrown)
        #expect(values == (fails ? [] : [12, 23]))
        #expect(thrown == (fails ? failure : 0))
        #expect(kk_array_get(context, 0, nil) == (fails ? 2 : 3))
        #expect(kk_array_get(context, 1, nil) == (fails ? 1 : 3))
        #expect(kk_array_get(context, 2, nil) == (fails ? 0 : 2))
    }
}
