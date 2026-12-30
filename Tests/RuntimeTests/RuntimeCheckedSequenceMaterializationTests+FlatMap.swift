@testable import Runtime
import Testing

private let tracedSourceIterator: KKFunctionEntryPoint1 = { receiver, thrown in
    _ = kk_mutable_list_add(kk_array_get(receiver, 2, nil), 20 + kk_array_get(receiver, 1, nil) / 10, nil)
    thrown?.pointee = 0
    return kk_array_get(receiver, 0, nil)
}

private let tracedSourceHasNext: KKFunctionEntryPoint1 = { receiver, thrown in
    let index = kk_array_get(receiver, 1, nil)
    let phase = kk_array_get(receiver, 2, nil)
    let trace = kk_array_get(receiver, 4, nil)
    if phase == 2 && index == 1 {
        _ = kk_mutable_list_add(trace, 92, nil)
        thrown?.pointee = kk_array_get(receiver, 3, nil)
        return 0
    }
    _ = kk_mutable_list_add(trace, 31 + index, nil)
    thrown?.pointee = 0
    return index < 2 ? 1 : 0
}

private let tracedSourceNext: KKFunctionEntryPoint1 = { receiver, thrown in
    let index = kk_array_get(receiver, 1, nil)
    let phase = kk_array_get(receiver, 2, nil)
    let trace = kk_array_get(receiver, 4, nil)
    if phase == 1 && index == 1 {
        _ = kk_mutable_list_add(trace, 91, nil)
        thrown?.pointee = kk_array_get(receiver, 3, nil)
        return 0
    }
    _ = kk_mutable_list_add(trace, 41 + index, nil)
    _ = kk_array_set(receiver, 1, index + 1, nil)
    thrown?.pointee = 0
    return kk_array_get(receiver, 0, nil) + index
}

private func tracedSourceSequence(base: Int, phase: Int, failure: Int, trace: Int) -> Int {
    let iterator = kk_object_new(5, 0)
    for (index, raw) in [base, 0, phase, failure, trace].enumerated() {
        _ = kk_array_set(iterator, index, raw, nil)
    }
    runtimeRegisterObjectType(rawValue: iterator, classID: RuntimeCheckedSequenceMaterializationNominals.iterator)
    _ = kk_object_register_itable_iface(iterator, Int(RuntimeCheckedSequenceMaterializationNominals.iterator), 0)
    _ = kk_object_register_itable_method(iterator, 0, 0, unsafeBitCast(tracedSourceHasNext, to: Int.self))
    _ = kk_object_register_itable_method(iterator, 0, 1, unsafeBitCast(tracedSourceNext, to: Int.self))
    let sequence = kk_object_new(3, 0)
    _ = kk_array_set(sequence, 0, iterator, nil)
    _ = kk_array_set(sequence, 1, base, nil)
    _ = kk_array_set(sequence, 2, trace, nil)
    runtimeRegisterObjectType(rawValue: sequence, classID: RuntimeCheckedSequenceMaterializationNominals.sequence)
    _ = kk_object_register_itable_iface(sequence, Int(RuntimeCheckedSequenceMaterializationNominals.sequence), 0)
    _ = kk_object_register_itable_method(sequence, 0, 0, unsafeBitCast(tracedSourceIterator, to: Int.self))
    return sequence
}

// The sequence does not retain the newly acquired iterator, and the
// iterator does not retain each returned String. Both are true runtime handles.
private let transientSourceHasNext: KKFunctionEntryPoint1 = { receiver, thrown in
    thrown?.pointee = 0
    guard resolveRuntimeHandle(receiver, as: RuntimeObjectBox.self) != nil else { return 0 }
    return kk_array_get(receiver, 0, nil) < 2 ? 1 : 0
}

private let transientSourceNext: KKFunctionEntryPoint1 = { receiver, thrown in
    thrown?.pointee = 0
    guard resolveRuntimeHandle(receiver, as: RuntimeObjectBox.self) != nil else { return 0 }
    let index = kk_array_get(receiver, 0, nil)
    _ = kk_array_set(receiver, 0, index + 1, nil)
    return runtimeMakeStringRaw(index == 0 ? "first" : "second")
}

private let transientSourceIterator: KKFunctionEntryPoint1 = { _, thrown in
    let raw = kk_object_new(1, 0)
    _ = kk_array_set(raw, 0, 0, nil)
    runtimeRegisterObjectType(rawValue: raw, classID: RuntimeCheckedSequenceMaterializationNominals.iterator)
    _ = kk_object_register_itable_iface(raw, Int(RuntimeCheckedSequenceMaterializationNominals.iterator), 0)
    _ = kk_object_register_itable_method(raw, 0, 0, unsafeBitCast(transientSourceHasNext, to: Int.self))
    _ = kk_object_register_itable_method(raw, 0, 1, unsafeBitCast(transientSourceNext, to: Int.self))
    thrown?.pointee = 0
    return raw
}

extension RuntimeCheckedSequenceMaterializationTests {
    @Test(arguments: [(false, 0), (false, 1), (false, 2), (true, 0), (true, 1), (true, 2)], [false, true])
    func rawFlatMapSourcePrefixFollowsDemandAndStopsOnFailure(mode: (Bool, Int), takeOne: Bool) {
        let (indexed, phase) = mode
        let failure = kk_illegal_state_exception_new()
        let trace = runtimeTestMakeList([])
        let failureRoot = RuntimeGCRootedValue(failure)
        let traceRoot = RuntimeGCRootedValue(trace)
        let first = tracedSourceSequence(base: 10, phase: phase, failure: failure, trace: trace)
        let firstRoot = RuntimeGCRootedValue(first)
        let second = tracedSourceSequence(base: 20, phase: 0, failure: failure, trace: trace)
        let secondRoot = RuntimeGCRootedValue(second)
        let context = runtimeTestMakeArray([first, second, trace])
        let contextRoot = RuntimeGCRootedValue(context)
        defer {
            withExtendedLifetime(failureRoot) {}
            withExtendedLifetime(traceRoot) {}
            withExtendedLifetime(firstRoot) {}
            withExtendedLifetime(secondRoot) {}
            withExtendedLifetime(contextRoot) {}
        }
        let transform: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { ctx, value, thrown in
            _ = kk_mutable_list_add(kk_array_get(ctx, 2, nil), 10 + value, nil)
            thrown?.pointee = 0
            return kk_array_get(ctx, value - 1, nil)
        }
        let indexedTransform: @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = { ctx, index, _, thrown in
            _ = kk_mutable_list_add(kk_array_get(ctx, 2, nil), 11 + index, nil)
            thrown?.pointee = 0
            return kk_array_get(ctx, index, nil)
        }
        let onEach: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { trace, value, thrown in
            _ = kk_mutable_list_add(trace, 50 + value, nil)
            thrown?.pointee = 0
            return 0
        }
        let source = kk_sequence_from_list(runtimeTestMakeList([1, 2]))
        let sourceRoot = RuntimeGCRootedValue(source)
        let flat = indexed
            ? kk_sequence_flatMapIndexed(source, unsafeBitCast(indexedTransform, to: Int.self), context)
            : kk_sequence_flatMap(source, unsafeBitCast(transform, to: Int.self), context)
        let flatRoot = RuntimeGCRootedValue(flat)
        var thrown = 0
        let observed = kk_sequence_onEach(flat, unsafeBitCast(onEach, to: Int.self), trace, &thrown)
        let observedRoot = RuntimeGCRootedValue(observed)
        #expect(thrown == 0)
        let terminal = takeOne ? kk_sequence_take(observed, 1, &thrown) : observed
        let terminalRoot = RuntimeGCRootedValue(terminal)
        defer {
            withExtendedLifetime(sourceRoot) {}
            withExtendedLifetime(flatRoot) {}
            withExtendedLifetime(observedRoot) {}
            withExtendedLifetime(terminalRoot) {}
        }
        #expect(thrown == 0)
        let count = kk_sequence_count(terminal, &thrown)
        if takeOne {
            #expect(count == 1)
            #expect(thrown == 0)
            #expect(runtimeTestListElements(trace) == [11, 21, 31, 41, 60])
        } else if phase == 0 {
            #expect(count == 4)
            #expect(thrown == 0)
            #expect(runtimeTestListElements(trace) == [11, 21, 31, 41, 60, 32, 42, 61, 33, 12, 22, 31, 41, 70, 32, 42, 71, 33])
        } else {
            #expect(count == 0)
            #expect(thrown == failure)
            #expect(runtimeTestListElements(trace) == (phase == 1 ? [11, 21, 31, 41, 60, 32, 91] : [11, 21, 31, 41, 60, 92]))
        }
    }


    @Test(arguments: [false, true])
    func rawFlatMapKeepsTransientSourceIteratorAndElementAliveThroughCollection(indexed: Bool) {
        let inner = kk_object_new(0, 0)
        runtimeRegisterObjectType(rawValue: inner, classID: RuntimeCheckedSequenceMaterializationNominals.sequence)
        _ = kk_object_register_itable_iface(inner, Int(RuntimeCheckedSequenceMaterializationNominals.sequence), 0)
        _ = kk_object_register_itable_method(inner, 0, 0, unsafeBitCast(transientSourceIterator, to: Int.self))
        let innerRoot = RuntimeGCRootedValue(inner)
        let trace = runtimeTestMakeList([])
        let traceRoot = RuntimeGCRootedValue(trace)
        let transform: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { raw, _, thrown in
            thrown?.pointee = 0
            return raw
        }
        let indexedTransform: @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = { raw, _, _, thrown in
            thrown?.pointee = 0
            return raw
        }
        let onEach: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { trace, value, thrown in
            kk_gc_collect()
            let observed = runtimeStringFromRaw(value)
            _ = kk_mutable_list_add(trace, observed == "first" ? 1 : observed == "second" ? 2 : -1, nil)
            thrown?.pointee = 0
            return 0
        }
        let source = kk_sequence_from_list(runtimeTestMakeList([1]))
        let sourceRoot = RuntimeGCRootedValue(source)
        let flat = indexed
            ? kk_sequence_flatMapIndexed(source, unsafeBitCast(indexedTransform, to: Int.self), inner)
            : kk_sequence_flatMap(source, unsafeBitCast(transform, to: Int.self), inner)
        let flatRoot = RuntimeGCRootedValue(flat)
        var thrown = 0
        let observed = kk_sequence_onEach(flat, unsafeBitCast(onEach, to: Int.self), trace, &thrown)
        let observedRoot = RuntimeGCRootedValue(observed)
        defer {
            withExtendedLifetime(innerRoot) {}
            withExtendedLifetime(traceRoot) {}
            withExtendedLifetime(sourceRoot) {}
            withExtendedLifetime(flatRoot) {}
            withExtendedLifetime(observedRoot) {}
        }
        #expect(thrown == 0)
        #expect(kk_sequence_count(observed, &thrown) == 2)
        #expect(thrown == 0)
        #expect(runtimeTestListElements(trace) == [1, 2])
    }

}
