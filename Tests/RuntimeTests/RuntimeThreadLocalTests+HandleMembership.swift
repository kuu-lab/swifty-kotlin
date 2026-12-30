#if canImport(Testing)
@testable import Runtime
import Testing

extension RuntimeThreadLocalTests {
    @Test func ignoresNonThreadLocalHandlesWithoutChangingStoredValues() {
        let receiver = __kk_thread_local_new()
        _ = __kk_thread_local_store(receiver, 42)
        let unrelated = registerRuntimeObject(RuntimeListBox(elements: []))
        for invalid in [0, unrelated] {
            _ = __kk_thread_local_store(invalid, 7)
            #expect(__kk_thread_local_has_value(invalid) == 0)
            #expect(__kk_thread_local_value(invalid) == runtimeNullSentinelInt)
            _ = __kk_thread_local_remove(invalid)
        }
        #expect(__kk_thread_local_value(receiver) == 42)
    }
}
#endif
