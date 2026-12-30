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

private func yieldRangeBetweenValues(_ builder: Int, checked: Bool, outThrown: UnsafeMutablePointer<Int>?) -> Int {
    _ = __kk_sequence_builder_yield(builder, 1)
    let range = kk_op_rangeTo(2, 3)
    let root = RuntimeGCRootedValue(range)
    defer { withExtendedLifetime(root) {} }
    if checked {
        _ = __kk_sequence_builder_yieldAll_checked(builder, range, outThrown)
        if (outThrown?.pointee ?? 0) != 0 { return 0 }
    } else {
        _ = __kk_sequence_builder_yieldAll(builder, range)
    }
    _ = __kk_sequence_builder_yield(builder, 4)
    return 0
}

@Suite(.runtimeIsolation(.all))
struct RuntimeCheckedSequenceMaterializationTests {
    @Test(arguments: [false, true], [false, true])
    func legacyAndCheckedYieldAllKeepBothLiveBuilderKinds(iteratorBuilder: Bool, checked: Bool) {
        let sequenceProducer: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { mode, builder, thrown in
            yieldRangeBetweenValues(builder, checked: mode != 0, outThrown: thrown)
        }
        let legacyIteratorProducer: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { builder, thrown in
            yieldRangeBetweenValues(builder, checked: false, outThrown: thrown)
        }
        let checkedIteratorProducer: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { builder, thrown in
            yieldRangeBetweenValues(builder, checked: true, outThrown: thrown)
        }
        var thrown = 0
        if iteratorBuilder {
            let source = __kk_iterator_builder_build(unsafeBitCast(checked ? checkedIteratorProducer : legacyIteratorProducer, to: Int.self))
            let root = RuntimeGCRootedValue(source)
            defer { withExtendedLifetime(root) {} }
            var values: [Int] = []
            while kk_iterator_hasNext(source, &thrown) != 0 {
                #expect(kk_iterator_hasNext(source, &thrown) == 1)
                values.append(kk_unbox_int(kk_iterator_next(source, &thrown)))
            }
            #expect(values == [1, 2, 3, 4])
        } else {
            let source = __kk_sequence_builder_build(unsafeBitCast(sequenceProducer, to: Int.self), checked ? 1 : 0)
            let root = RuntimeGCRootedValue(source)
            defer { withExtendedLifetime(root) {} }
            let values = runtimeTestListElements(kk_sequence_to_list(source, &thrown))
            #expect(values.map(kk_unbox_int) == [1, 2, 3, 4])
        }
        #expect(thrown == 0)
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
}
