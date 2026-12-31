@testable import Runtime
import Testing

extension RuntimeCancellableContinuationTests {
    @Test func emptyCancellationHandlerStillOccupiesRegistration() throws {
        let delegate = kk_coroutine_continuation_new(9003)
        defer { _ = kk_coroutine_state_exit(delegate, 0) }
        let handle = __kk_cancellable_continuation_new(delegate)
        defer { _ = runtimeReleaseObject(handle) }
        var thrown = 0
        __kk_cancellable_continuation_invoke_on_cancellation(handle, 0, &thrown)
        try #require(thrown == 0)
        __kk_cancellable_continuation_invoke_on_cancellation(handle, 0, &thrown)
        try #require(thrown != 0)
        _ = runtimeReleaseObject(thrown)
        #expect(__kk_cancellable_continuation_cancel(handle, 0) == 1)
        #expect(__kk_cancellable_continuation_cancel(handle, 0) == 0)
    }
}
