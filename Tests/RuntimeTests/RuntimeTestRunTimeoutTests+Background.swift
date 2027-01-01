@testable import Runtime
import Testing

extension RuntimeTestRunTimeoutTests {
    @Test
    func backgroundScopeHasIndependentJobAndSharesVirtualClock() throws {
        let owner = kk_test_scope_new_with_context(0)
        let foreground = try #require(runtimeCoroutineScope(from: owner))
        let job = foreground.installJob()
        let background = kk_test_scope_background_scope(owner)
        let child = try #require(runtimeCoroutineScope(from: background))
        let scheduler = try #require(foreground.testSchedulerIfPresent())
        #expect(background != owner)
        #expect(kk_test_scope_background_scope(owner) == background)
        #expect(child.testSchedulerIfPresent() === scheduler)
        #expect(child.job !== job)
        #expect(child.job?.parentSnapshot() == nil)
        #expect(child.job?.isSupervisorMarker == true)
        #expect(job.childrenSnapshot().isEmpty)

        final class Probe: @unchecked Sendable { var resumed = false }
        let pending = Probe()
        scheduler.schedule(after: 25, scope: child) { pending.resumed = true }
        scheduler.schedule(after: 10, scope: foreground) {}
        scheduler.advanceUntilIdle()
        #expect(scheduler.currentTimeMillis == 10)
        _ = kk_coroutine_scope_cancel(background)
        #expect(kk_coroutine_scope_is_active(background) == 0)
        #expect(child.job?.completedSnapshot() == true)
        #expect(kk_coroutine_scope_is_active(owner) == 1)
        #expect(!job.cancellationSnapshot())
        #expect(scheduler.finishBackground().isEmpty)
        scheduler.advanceTimeBy(20)
        #expect(scheduler.currentTimeMillis == 30)
        #expect(!pending.resumed)
    }

    @Test
    func runTestClosureCancelsItsBackgroundChildrenBeforeReturning() throws {
        let entry: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { owner, _ in
            let background = kk_test_scope_background_scope(owner)
            let job = RuntimeJobHandle()
            job.markScheduled()
            let handle = runtimeRegisterObject(job)
            runtimeCoroutineScope(from: background)?.registerChild(handle)
            return handle
        }
        var thrown = 0
        let handle = kk_test_run_blocking(0, 0, unsafeBitCast(entry, to: Int.self), 0, &thrown)
        let job = try #require(runtimeJobHandle(from: handle))
        #expect(thrown == 0)
        #expect(job.cancellationSnapshot())
        #expect(job.completedSnapshot())
    }

    @Test
    func runTestKeepsBodyErrorAndSuppressesBackgroundFailure() throws {
        let failure = runtimeAllocateIllegalStateException(message: "background")
        let entry: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { captured, owner, thrown in
            let background = kk_test_scope_background_scope(owner)
            let context = runtimeCoroutineScope(from: background)?.context
            runtimeHandleUncaughtCoroutineException(context: context, exception: captured)
            thrown?.pointee = runtimeAllocateIllegalStateException(message: "body")
            return 0
        }
        var thrown = 0
        _ = kk_test_run_blocking(0, 0, unsafeBitCast(entry, to: Int.self), failure, &thrown)
        let body = try #require(resolveRuntimeHandle(thrown, as: RuntimeThrowableBox.self))
        #expect(body.message == "body")
        #expect(body.suppressed == [failure])
    }
}
