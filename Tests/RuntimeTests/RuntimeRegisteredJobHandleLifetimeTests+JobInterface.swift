@testable import Runtime
import Testing

extension RuntimeRegisteredJobHandleLifetimeTests {
    @Test
    func jobCancellationDispatchRequiresRawJobAndExactInterfaceSlot() throws {
        let raw = kk_job_new()
        let wrapper = kk_object_new(0, 123)
        let cause = runtimeAllocateCancellationException(message: "typed")
        defer {
            _ = runtimeReleaseObject(wrapper)
            _ = runtimeReleaseObject(raw)
            _ = runtimeReleaseObject(cause)
        }
        #expect(__kk_job_bind_wrapper(wrapper, raw, 0) == raw)
        let job = Int(runtimeStableNominalTypeID(fqName: "kotlinx.coroutines.Job"))
        let other = Int(runtimeStableNominalTypeID(fqName: "other.Job"))
        #expect(kk_itable_lookup_dynamic(raw, other, 6) == 0)
        #expect(kk_itable_lookup_dynamic(raw, job, 5) == 0)
        #expect(kk_itable_lookup_dynamic(wrapper, job, 6) == 0)
        #expect(kk_itable_lookup_dynamic(cause, job, 6) == 0)
        let entry = kk_itable_lookup_dynamic(raw, job, 6)
        try #require(entry != 0)
        let cancel = unsafeBitCast(entry, to: (@convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int).self)
        var thrown = 0
        _ = cancel(raw, cause, &thrown)
        #expect(thrown == 0)
        #expect(kk_job_get_cancellation_exception(raw) == cause)
    }
}
