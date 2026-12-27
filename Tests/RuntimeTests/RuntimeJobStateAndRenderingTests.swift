import Dispatch
@testable import Runtime
import Testing

@Suite(.runtimeIsolation(.gcOnly))
struct JobComprehensiveTests {
    // MARK: - Job State Transitions Tests

    @Test func jobStateTransitionsCompleteLifecycle() {
        let job = RuntimeJobHandle()

        // Initial state: New
        #expect(!job.isActiveSnapshot())
        #expect(!job.completedSnapshot())
        #expect(!job.cancellationSnapshot())

        job.markStarted()
        #expect(job.isActiveSnapshot())
        #expect(!job.completedSnapshot())
        #expect(!job.cancellationSnapshot())

        // Complete normally
        #expect(job.complete(with: 42))
        #expect(!job.isActiveSnapshot())
        #expect(job.completedSnapshot())
        #expect(!job.cancellationSnapshot())
        #expect(job.join() == 42)
    }

    @Test func jobStateTransitionsCancellationLifecycle() {
        let job = RuntimeJobHandle()

        job.markStarted()
        #expect(job.isActiveSnapshot())

        #expect(job.cancel())
        #expect(!job.isActiveSnapshot())
        #expect(job.cancellationSnapshot())

        #expect(job.complete(with: 0))
        #expect(job.completedSnapshot())
        #expect(job.cancellationSnapshot())
    }

    @Test func jobStateTransitionsExceptionalFailure() {
        let job = RuntimeJobHandle()
        job.markStarted()

        let exception = runtimeAllocateThrowable(message: "test error")
        #expect(job.completeExceptionally(with: exception))

        #expect(!job.isActiveSnapshot())
        #expect(job.completedSnapshot())
        #expect(job.isFailedSnapshot())
        #expect(!job.cancellationSnapshot())
        #expect(job.join() == exception)
    }

    // MARK: - Job Hierarchy Tests

    @Test func jobParentChildRelationship() {
        let parent = RuntimeJobHandle()
        let child = RuntimeJobHandle()

        parent.markStarted()
        child.markStarted()

        // Establish parent-child relationship
        let childHandle = Int(bitPattern: Unmanaged.passUnretained(child).toOpaque())
        parent.registerChild(childHandle)

        // Cancel parent should propagate to child
        #expect(parent.cancel())
        #expect(parent.cancellationSnapshot())
        #expect(child.cancellationSnapshot())
    }

    @Test func jobChildRegistrationAfterParentCancelled() {
        let parent = RuntimeJobHandle()
        let child = RuntimeJobHandle()

        parent.markStarted()
        child.markStarted()

        // Cancel parent first
        #expect(parent.cancel())

        // Then register child - should be cancelled immediately
        let childHandle = Int(bitPattern: Unmanaged.passUnretained(child).toOpaque())
        parent.registerChild(childHandle)

        #expect(child.cancellationSnapshot())
    }

    // MARK: - Job Cancellation Tests

    @Test func jobCancelWithCause() {
        let job = RuntimeJobHandle()
        job.markStarted()

        let cause = runtimeAllocateThrowable(message: "cancellation cause")
        #expect(job.cancel(cause: cause))

        #expect(job.cancellationSnapshot())
        #expect(job.complete(with: 0))
        #expect(job.join() == cause)
    }

    @Test func jobCancelIdempotent() {
        let job = RuntimeJobHandle()
        job.markStarted()

        // First cancel should succeed
        #expect(job.cancel())

        // Subsequent cancels should return false
        #expect(!job.cancel())

        let cause = runtimeAllocateThrowable(message: "test")
        #expect(!job.cancel(cause: cause))
    }

    @Test func jobCancelAfterComplete() {
        let job = RuntimeJobHandle()
        job.markStarted()

        #expect(job.complete(with: 42))
        #expect(job.completedSnapshot())

        // Then cancel should fail
        #expect(!job.cancel())
    }

    // MARK: - Job Completion Tests

    @Test func jobCompleteIdempotent() {
        let job = RuntimeJobHandle()
        job.markStarted()

        // First complete should succeed
        #expect(job.complete(with: 42))

        // Subsequent completes should fail
        #expect(!job.complete(with: 100))
        #expect(!job.completeExceptionally(with: runtimeAllocateThrowable(message: "error")))
    }

    @Test func jobCompleteExceptionallyIdempotent() {
        let job = RuntimeJobHandle()
        job.markStarted()

        let exception = runtimeAllocateThrowable(message: "test error")
        #expect(job.completeExceptionally(with: exception))

        // Subsequent completions should fail
        #expect(!job.complete(with: 42))
        #expect(!job.completeExceptionally(with: runtimeAllocateThrowable(message: "another error")))
    }

    // MARK: - Job Join Tests

    @Test func jobJoinReturnsCorrectValue() {
        let job = RuntimeJobHandle()
        job.markStarted()

        // Normal completion
        #expect(job.complete(with: 123))
        #expect(job.join() == 123)

        // Exceptional completion
        let job2 = RuntimeJobHandle()
        job2.markStarted()
        let exception = runtimeAllocateThrowable(message: "error")
        #expect(job2.completeExceptionally(with: exception))
        #expect(job2.join() == exception)

        // Cancellation
        let job3 = RuntimeJobHandle()
        job3.markStarted()
        let cause = runtimeAllocateThrowable(message: "cancelled")
        #expect(job3.cancel(cause: cause))
        #expect(job3.complete(with: 0))
        #expect(job3.join() == cause)
    }

    @Test func jobAwaitCompletionSameAsJoin() {
        let job = RuntimeJobHandle()
        job.markStarted()

        #expect(job.complete(with: 456))
        #expect(job.awaitCompletion() == 456)
        #expect(job.join() == 456)
    }

    /// KUU-4477: joining a job whose body burst is an ancestor frame on the
    /// calling thread can never be satisfied by waiting — the job only
    /// completes when this stack unwinds past the join. `join()` must return
    /// the current terminal snapshot instead of parking/draining forever.
    /// Without the ancestor check this test deadlocks.
    @Test func jobJoinReturnsEarlyWhenJobBurstIsAncestorOnThisThread() {
        let job = RuntimeJobHandle()
        job.markStarted()
        let unrelated = RuntimeJobHandle()
        unrelated.markStarted()

        RuntimeBurstJobStack.current.push(job)
        defer { RuntimeBurstJobStack.current.pop() }

        #expect(RuntimeBurstJobStack.isBurstingOnCurrentThread(job))
        #expect(!RuntimeBurstJobStack.isBurstingOnCurrentThread(unrelated))
        #expect(job.join() == 0)
    }

    // MARK: - ABI Function Tests

    @Test func abiJobStateQueries() {
        let job = RuntimeJobHandle()
        let jobHandle = Int(bitPattern: Unmanaged.passRetained(job).toOpaque())

        // Initial state
        #expect(kk_job_is_active(jobHandle) == 0)
        #expect(kk_job_is_completed(jobHandle) == 0)
        #expect(kk_job_is_cancelled(jobHandle) == 0)
        #expect(kk_job_is_failed(jobHandle) == 0)

        job.markStarted()
        #expect(kk_job_is_active(jobHandle) == 1)
        #expect(kk_job_is_completed(jobHandle) == 0)
        #expect(kk_job_is_cancelled(jobHandle) == 0)
        #expect(kk_job_is_failed(jobHandle) == 0)

        #expect(job.complete(with: 789))
        #expect(kk_job_is_active(jobHandle) == 0)
        #expect(kk_job_is_completed(jobHandle) == 1)
        #expect(kk_job_is_cancelled(jobHandle) == 0)
        #expect(kk_job_is_failed(jobHandle) == 0)

        Unmanaged<AnyObject>.fromOpaque(UnsafeRawPointer(bitPattern: jobHandle)!).release()
    }

    @Test func abiJobFailedState() {
        let job = RuntimeJobHandle()
        let jobHandle = Int(bitPattern: Unmanaged.passRetained(job).toOpaque())

        job.markStarted()

        // Complete with exception
        let exception = runtimeAllocateThrowable(message: "test error")
        #expect(job.completeExceptionally(with: exception))

        #expect(kk_job_is_active(jobHandle) == 0)
        #expect(kk_job_is_completed(jobHandle) == 1)
        // kotlinx.coroutines Job.isCancelled is true after completeExceptionally
        // as well as explicit cancel; kk_job_is_cancelled follows that.
        #expect(kk_job_is_cancelled(jobHandle) == 1)
        #expect(kk_job_is_failed(jobHandle) == 1)

        Unmanaged<AnyObject>.fromOpaque(UnsafeRawPointer(bitPattern: jobHandle)!).release()
    }

    @Test func abiCancelFunctions() {
        let job = RuntimeJobHandle()
        let jobHandle = Int(bitPattern: Unmanaged.passRetained(job).toOpaque())

        job.markStarted()

        // Normal cancel
        #expect(kk_job_cancel(jobHandle) == 0)
        #expect(job.cancellationSnapshot())

        Unmanaged<AnyObject>.fromOpaque(UnsafeRawPointer(bitPattern: jobHandle)!).release()
    }

    @Test func abiCompleteFunctions() {
        let job = RuntimeJobHandle()
        let jobHandle = Int(bitPattern: Unmanaged.passRetained(job).toOpaque())

        job.markStarted()

        // Normal complete
        #expect(kk_job_complete(jobHandle, 999) == 1)
        #expect(job.completedSnapshot())

        // Exceptional complete (new job)
        let job2 = RuntimeJobHandle()
        let job2Handle = Int(bitPattern: Unmanaged.passRetained(job2).toOpaque())
        job2.markStarted()

        let exception = runtimeAllocateThrowable(message: "test")
        #expect(kk_job_complete_exceptionally(job2Handle, exception) == 1)
        #expect(job2.isFailedSnapshot())

        Unmanaged<AnyObject>.fromOpaque(UnsafeRawPointer(bitPattern: jobHandle)!).release()
        Unmanaged<AnyObject>.fromOpaque(UnsafeRawPointer(bitPattern: job2Handle)!).release()
    }

    // MARK: - AsyncTask Job Compatibility Tests

    @Test func asyncTaskJobInterfaceCompatibility() {
        let task = RuntimeAsyncTask()
        let taskHandle = Int(bitPattern: Unmanaged.passRetained(task).toOpaque())

        // Initial state
        #expect(kk_job_is_active(taskHandle) == 0)
        #expect(kk_job_is_completed(taskHandle) == 0)
        #expect(kk_job_is_cancelled(taskHandle) == 0)

        task.complete(with: 555)
        #expect(kk_job_is_active(taskHandle) == 0)
        #expect(kk_job_is_completed(taskHandle) == 1)
        #expect(kk_job_is_cancelled(taskHandle) == 0)

        Unmanaged<AnyObject>.fromOpaque(UnsafeRawPointer(bitPattern: taskHandle)!).release()
    }

    // MARK: - Edge Cases Tests

    @Test func jobInvalidHandleHandling() {
        // Invalid handles should not crash
        #expect(kk_job_is_active(0) == 0)
        #expect(kk_job_is_completed(0) == 1) // Invalid treated as completed
        #expect(kk_job_is_cancelled(0) == 1) // Invalid treated as cancelled
        #expect(kk_job_join(0, 0) == 0)
        #expect(kk_job_await_completion(0, 0) == 0)
    }

    @Test func jobConcurrentAccess() {
        let job = RuntimeJobHandle()
        job.markStarted()
        let jobHandle = Int(bitPattern: Unmanaged.passRetained(job).toOpaque())

        let group = DispatchGroup()

        // Concurrent state queries
        for _ in 0..<10 {
            group.enter()
            DispatchQueue.global().async {
                let active = kk_job_is_active(jobHandle)
                let completed = kk_job_is_completed(jobHandle)
                let cancelled = kk_job_is_cancelled(jobHandle)

                // Should not crash and return valid boolean values
                #expect(active == 0 || active == 1)
                #expect(completed == 0 || completed == 1)
                #expect(cancelled == 0 || cancelled == 1)

                group.leave()
            }
        }

        #expect(group.wait(timeout: .now() + 5.0) == .success)

        Unmanaged<AnyObject>.fromOpaque(UnsafeRawPointer(bitPattern: jobHandle)!).release()
    }
}

import Foundation
@testable import Runtime
import Testing

/// KUU-1352: Job-family `toString()` renders kotlinx's `Name{State}@hex`
/// shape instead of the generic Any fallback's raw address integer.
@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeJobToStringTests {
    private func render(_ raw: Int) -> String {
        extractString(from: kk_any_to_string(raw, 0)) ?? "<nil>"
    }

    @Test
    func factoryJobsRenderKotlinxShape() {
        let jobRaw = kk_job_new()
        #expect(render(jobRaw) == "JobImpl{Active}@\(String(jobRaw, radix: 16))")
        #expect(runtimeRenderAnyForPrint(jobRaw) == "JobImpl{Active}@\(String(jobRaw, radix: 16))")

        let supervisorRaw = kk_supervisor_job_new()
        #expect(render(supervisorRaw) == "SupervisorJobImpl{Active}@\(String(supervisorRaw, radix: 16))")
    }

    @Test
    func rawHandleStatesRenderKotlinxNames() {
        let job = RuntimeJobHandle()
        job.debugName = "StandaloneCoroutine"
        let raw = Int(bitPattern: Unmanaged.passUnretained(job).toOpaque())

        // Deliberately unregistered from objectPointers: coroutine handles
        // resolve through the liveness registry instead.
        #expect(render(raw) == "StandaloneCoroutine{New}@\(String(raw, radix: 16))")

        job.markStarted()
        #expect(render(raw) == "StandaloneCoroutine{Active}@\(String(raw, radix: 16))")

        #expect(job.complete(with: 0))
        #expect(render(raw) == "StandaloneCoroutine{Completed}@\(String(raw, radix: 16))")
    }

    @Test
    func cancelledAndFailedJobsRenderCancelled() {
        // kotlinx prints Cancelling while a started job's cancellation is
        // still in flight (upstream's Finishing+isCancelling branch).
        let cancelling = RuntimeJobHandle()
        cancelling.debugName = "BlockingCoroutine"
        cancelling.markStarted()
        let cancellingRaw = Int(bitPattern: Unmanaged.passUnretained(cancelling).toOpaque())
        _ = cancelling.cancel(cause: 0)
        #expect(render(cancellingRaw) == "BlockingCoroutine{Cancelling}@\(String(cancellingRaw, radix: 16))")

        // A job cancelled before its body runs settles straight into
        // Cancelled, like the bodyless `Job()` factory result.
        let cancelled = RuntimeJobHandle()
        cancelled.debugName = "JobImpl"
        _ = cancelled.cancel(cause: 0)
        let cancelledRaw = Int(bitPattern: Unmanaged.passUnretained(cancelled).toOpaque())
        #expect(render(cancelledRaw) == "JobImpl{Cancelled}@\(String(cancelledRaw, radix: 16))")

        // kotlinx prints `Cancelled` for an exceptionally completed Deferred.
        let failed = RuntimeJobHandle()
        failed.debugName = "CompletableDeferredImpl"
        failed.markStarted()
        let failedRaw = Int(bitPattern: Unmanaged.passUnretained(failed).toOpaque())
        _ = failed.completeExceptionally(with: 1)
        #expect(render(failedRaw) == "CompletableDeferredImpl{Cancelled}@\(String(failedRaw, radix: 16))")
    }

    @Test
    func asyncTaskRendersThroughCompletionJob() {
        let task = RuntimeAsyncTask(debugName: "LazyDeferredCoroutine")
        let raw = Int(bitPattern: Unmanaged.passUnretained(task).toOpaque())
        #expect(render(raw) == "LazyDeferredCoroutine{New}@\(String(raw, radix: 16))")

        task.completionJob.markStarted()
        #expect(render(raw) == "LazyDeferredCoroutine{Active}@\(String(raw, radix: 16))")

        task.complete(with: 7)
        #expect(render(raw) == "LazyDeferredCoroutine{Completed}@\(String(raw, radix: 16))")
    }

    @Test
    func boundWrapperBoxRendersWrapperClassName() {
        let job = RuntimeJobHandle()
        job.markStarted()
        let wrapper = RuntimeObjectBox(
            length: 0,
            classID: runtimeStableNominalTypeID(fqName: "kotlinx.coroutines.CompletableJobImpl")
        )
        let wrapperRaw = runtimeRegisterObject(wrapper)
        let jobRaw = Int(bitPattern: Unmanaged.passUnretained(job).toOpaque())
        wrapper.withCoroutineJobHandle { $0 = jobRaw }
        job.bindSourceWrapper(wrapper)
        job.nominalJobTypeID = runtimeStableNominalTypeID(fqName: "kotlinx.coroutines.CompletableJobImpl")

        // kotlinx's hexAddress identifies the Kotlin-side wrapper object.
        #expect(render(wrapperRaw) == "JobImpl{Active}@\(String(wrapperRaw, radix: 16))")
        // The bound job handle renders the same wrapper identity.
        #expect(render(jobRaw) == "JobImpl{Active}@\(String(wrapperRaw, radix: 16))")

        let deferredWrapper = RuntimeObjectBox(
            length: 0,
            classID: runtimeStableNominalTypeID(fqName: "kotlinx.coroutines.CompletableDeferredImpl")
        )
        let deferredRaw = runtimeRegisterObject(deferredWrapper)
        let deferredJob = RuntimeJobHandle()
        deferredJob.markStarted()
        let deferredJobRaw = Int(bitPattern: Unmanaged.passUnretained(deferredJob).toOpaque())
        deferredWrapper.withCoroutineJobHandle { $0 = deferredJobRaw }
        deferredJob.bindSourceWrapper(deferredWrapper)
        deferredJob.nominalJobTypeID = runtimeStableNominalTypeID(
            fqName: "kotlinx.coroutines.CompletableDeferredImpl"
        )
        #expect(render(deferredRaw) == "CompletableDeferredImpl{Active}@\(String(deferredRaw, radix: 16))")
    }

    @Test
    func nonCancellableRendersBareName() {
        let raw = kk_non_cancellable_instance()
        #expect(render(raw) == "NonCancellable")
        #expect(runtimeRenderAnyForPrint(raw) == "NonCancellable")
    }

    @Test
    func nonJobValuesKeepExistingRendering() {
        #expect(render(42) == "42")
        let box = RuntimeObjectBox(length: 0, classID: 0)
        let boxRaw = runtimeRegisterObject(box)
        #expect(render(boxRaw) == "<object \(UnsafeMutableRawPointer(bitPattern: boxRaw)!)>")
    }
}
