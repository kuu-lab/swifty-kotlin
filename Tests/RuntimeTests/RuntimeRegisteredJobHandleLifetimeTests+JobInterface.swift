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

private let failingDynamicJobHandler: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { failure, _, outThrown in
    outThrown?.pointee = failure
    return 0
}

extension RuntimeRegisteredJobHandleLifetimeTests {
    @Test
    func dynamicJobCancellationKeepsCheckedCompletionHandlerFailure() throws {
        let raw = runtimeRegisterObject(RuntimeJobHandle())
        let failure = runtimeAllocateIllegalStateException(message: "handler failure")
        let cause = runtimeAllocateCancellationException(message: "typed")
        let roots = [raw, failure, cause].map(RuntimeGCRootedValue.init)
        defer { withExtendedLifetime(roots) {} }
        var thrown = 0
        _ = __kk_job_invoke_on_completion_checked(
            raw, 0, 1, unsafeBitCast(failingDynamicJobHandler, to: Int.self), failure, &thrown
        )
        #expect(thrown == 0)
        let owner = Int(runtimeStableNominalTypeID(fqName: "kotlinx.coroutines.Job"))
        let entry = kk_itable_lookup_dynamic(raw, owner, 6)
        try #require(entry != 0)
        let cancel = unsafeBitCast(entry, to: (@convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int).self)
        _ = cancel(raw, cause, &thrown)
        let exception = try #require(runtimeThrowableBox(from: thrown))
        #expect(exception.exceptionFQName == "kotlinx.coroutines.CompletionHandlerException")
        #expect(exception.cause == failure)
        #expect(kk_job_get_cancellation_exception(raw) == cause)
    }
}
