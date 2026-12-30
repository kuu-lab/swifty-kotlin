#if canImport(Testing)
@testable import Runtime
import Testing

private let listLookupEquals: @convention(c) (
    Int, Int, UnsafeMutablePointer<Int>?
) -> Int = { receiver, other, outThrown in
    outThrown?.pointee = 0
    return kk_array_get(receiver, 0, nil) == other ? 1 : 0
}

extension RuntimeAnyEqualityTests {
    @Test
    func listLookupUsesTheProbeAsEqualsReceiver() {
        let stored = kk_object_new(1, 0x51_78)
        let probe = kk_object_new(1, 0x51_78)
        _ = kk_array_set(stored, 0, runtimeNullSentinelInt, nil)
        _ = kk_array_set(probe, 0, stored, nil)
        for value in [stored, probe] {
            _ = kk_object_register_equals_override(value, unsafeBitCast(listLookupEquals, to: Int.self))
        }
        let values = registerRuntimeObject(RuntimeListBox(elements: [stored, stored]))
        #expect(kk_op_contains(values, probe) == 1)
        #expect(kk_list_index_of(values, probe, nil) == 0)
        #expect(kk_list_lastIndexOf(values, probe, nil) == 1)

        let reverse = registerRuntimeObject(RuntimeListBox(elements: [probe]))
        #expect(kk_op_contains(reverse, stored) == 0)
        #expect(kk_list_index_of(reverse, stored, nil) == -1)
        #expect(kk_list_lastIndexOf(reverse, stored, nil) == -1)
    }
}
#endif
