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

@Suite(.runtimeIsolation(.all))
struct RuntimeCheckedSequenceMaterializationTests {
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
