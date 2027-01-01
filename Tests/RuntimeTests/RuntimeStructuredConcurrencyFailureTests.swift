import Foundation
@testable import Runtime
import Testing

private func failLaunchDescendant(
    _ failure: Int, _ scopeHandle: Int, _ thrown: UnsafeMutablePointer<Int>?
) -> Int {
    guard let scope = runtimeCoroutineScope(from: scopeHandle) else { return 0 }
    let child = RuntimeJobHandle()
    child.markStarted()
    scope.registerChild(Int(bitPattern: Unmanaged.passRetained(child).toOpaque()))
    _ = child.completeExceptionally(with: failure)
    thrown?.pointee = runtimeAllocateCancellationException()
    return 0
}

@Suite
struct RuntimeStructuredConcurrencyFailureTests {
    @Test
    func supervisorLaunchReportsDescendantFailureInsteadOfBodyCancellation() {
        let failure = runtimeAllocateIllegalStateException(message: "child")
        let notified = DispatchSemaphore(value: 0)
        let handler = RuntimeExceptionHandlerBox { _, exception in
            #expect(exception == failure)
            notified.signal()
        }
        let parent = kk_supervisor_job_new()
        let context = runtimeRegisterObject(RuntimeCoroutineContext(
            exceptionHandler: handler, jobHandleRaw: parent
        ))
        let scope = kk_coroutine_scope_new_with_context(context)
        typealias Entry = @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int
        let entry = unsafeBitCast(failLaunchDescendant as Entry, to: Int.self)
        let job = __kk_coroutine_scope_launch_context(scope, 0, 3, entry, failure)
        _ = kk_job_join(job, 0)
        #expect(notified.wait(timeout: .now() + 2) == .success)
        #expect(notified.wait(timeout: .now()) == .timedOut)
        #expect(runtimeAsyncTask(from: job)?.completionSnapshot().exception == failure)
        #expect(kk_job_is_active(parent) == 1)
        _ = kk_coroutine_scope_wait(scope)
    }

    @Test(arguments: [false, true])
    func childFailureCancelsAncestorsBeforeCompletionObservers(async: Bool) {
        let root = RuntimeJobHandle()
        root.markStarted()
        let parent = RuntimeJobHandle()
        parent.markStarted()
        let sibling = RuntimeJobHandle()
        sibling.markScheduled()
        let failed = RuntimeAsyncTask()
        let failedJob = async ? failed.completionJob : RuntimeJobHandle()
        failedJob.markStarted()
        let parentHandle = runtimeRegisterObject(parent)
        let siblingHandle = runtimeRegisterObject(sibling)
        let failedHandle = runtimeRegisterObject(async ? failed as AnyObject : failedJob as AnyObject)
        root.registerChild(parentHandle)
        root.registerChild(siblingHandle)
        parent.registerChild(failedHandle)
        let exception = runtimeAllocateIllegalStateException(message: "kill")
        _ = failedJob.addCompletionHandler(onCancelling: false) { cause in
            #expect(cause == exception)
            #expect(root.cancellationSnapshot())
            #expect(parent.cancellationSnapshot())
            #expect(sibling.cancellationSnapshot())
        }
        if async {
            failed.completeExceptionally(with: exception)
        } else {
            _ = failedJob.completeExceptionally(with: exception)
        }
        #expect(root.cancellationCauseSnapshot() == exception)
    }

    @Test(arguments: [false, true], [false, true])
    func scopeCancellationPreservesFirstMessageCauseAndLateChildren(explicit: Bool, hasJob: Bool) {
        let scope = RuntimeCoroutineScope()
        let job = hasJob ? scope.installJob() : nil
        let original = runtimeAllocateCancellationException(message: "first")
        let ignored = runtimeAllocateCancellationException(message: "second")
        let firstChild = RuntimeJobHandle()
        firstChild.markScheduled()
        scope.registerChild(Int(bitPattern: Unmanaged.passRetained(firstChild).toOpaque()))

        if explicit {
            scope.cancel(message: "first", cause: original)
        } else {
            scope.cancel()
        }
        let expectedMessage = explicit ? "first" : "CancellationException"
        let expectedCause = explicit ? original : 0
        #expect(scope.isCancelled)
        #expect(scope.cancellationMessage == expectedMessage)
        #expect(scope.cancellationCause == expectedCause)
        #expect(firstChild.cancellationSnapshot())
        let firstCause = firstChild.cancellationCauseSnapshot()
        if let job {
            #expect(job.cancellationSnapshot())
            #expect(job.cancellationMessageSnapshot() == expectedMessage)
            if explicit { #expect(job.cancellationCauseSnapshot() == original) }
        }

        scope.cancel(message: "second", cause: ignored)
        scope.cancel()
        #expect(scope.cancellationMessage == expectedMessage)
        #expect(scope.cancellationCause == expectedCause)
        let lateChild = RuntimeJobHandle()
        lateChild.markScheduled()
        scope.registerChild(Int(bitPattern: Unmanaged.passRetained(lateChild).toOpaque()))
        #expect(lateChild.cancellationSnapshot())
        let lateCause = lateChild.cancellationCauseSnapshot()
        #expect(firstChild.cancellationCauseSnapshot() == firstCause)
        if explicit && !hasJob {
            #expect(firstCause == original)
            #expect(lateCause == original)
        } else {
            // A parent Job cancels its children with their own default
            // causes before the scope's second cancellation pass. Late
            // registration on that Job follows the same ordering.
            #expect(firstCause != original && firstCause != ignored)
            #expect(lateCause != original && lateCause != ignored)
            #expect(firstCause != lateCause)
            #expect(kk_is_cancellation_exception(firstCause) == 1)
            #expect(kk_is_cancellation_exception(lateCause) == 1)
        }
        #expect(scope.waitForChildren() == 0)
    }

    @Test
    func regularScopeFailureCancelsSiblingAndPropagatesException() {
        let scope = RuntimeCoroutineScope(isSupervisor: false)
        let job = scope.installJob()
        let sibling = RuntimeJobHandle()
        sibling.markScheduled()
        let failed = RuntimeAsyncTask()
        let siblingHandle = Int(bitPattern: Unmanaged.passRetained(sibling).toOpaque())
        let failedHandle = Int(bitPattern: Unmanaged.passRetained(failed).toOpaque())
        scope.registerChild(siblingHandle)
        scope.registerChild(failedHandle)
        let exception = runtimeAllocateIllegalStateException(message: "kill")
        failed.completeExceptionally(with: exception)
        #expect(!job.isActiveSnapshot())
        #expect(sibling.cancellationSnapshot())
        _ = sibling.complete(with: 0)
        #expect(scope.waitForChildren() == exception)
    }

    @Test
    func supervisorScopeIsolatesChildFailure() {
        let scope = RuntimeCoroutineScope(isSupervisor: true)
        let job = scope.installJob()
        let sibling = RuntimeJobHandle()
        sibling.markScheduled()
        let failed = RuntimeAsyncTask()
        let siblingHandle = Int(bitPattern: Unmanaged.passRetained(sibling).toOpaque())
        let failedHandle = Int(bitPattern: Unmanaged.passRetained(failed).toOpaque())
        scope.registerChild(siblingHandle)
        scope.registerChild(failedHandle)
        let exception = runtimeAllocateIllegalStateException(message: "kill")
        failed.completeExceptionally(with: exception)
        #expect(job.isActiveSnapshot())
        #expect(!sibling.cancellationSnapshot())
        _ = sibling.complete(with: 0)
        #expect(scope.waitForChildren() == 0)
    }

    @Test(arguments: [false, true])
    func cleanupFailureAfterCancellationIsNotLost(nullableCause: Bool) {
        let scope = RuntimeCoroutineScope()
        scope.installJob()
        let child = RuntimeJobHandle()
        child.markStarted()
        let handle = Int(bitPattern: Unmanaged.passRetained(child).toOpaque())
        scope.registerChild(handle)
        if nullableCause {
            _ = scope.job?.cancel(cause: runtimeNullSentinelInt)
        } else {
            scope.cancel()
        }
        #expect(kk_is_cancellation_exception(scope.job?.cancellationCauseSnapshot() ?? 0) == 1)
        let failure = runtimeAllocateIllegalStateException(message: "cleanup")
        _ = child.completeExceptionally(with: failure)
        #expect(child.join() == failure)
        #expect(scope.waitForChildren() == failure)
    }

    @Test(arguments: [false, true])
    func firstFailureSurvivesFinallyFailure(async: Bool) {
        let task = RuntimeAsyncTask()
        let job = async ? task.completionJob : RuntimeJobHandle()
        job.markStarted()
        let first = runtimeAllocateIllegalStateException(message: "first")
        let cleanup = runtimeAllocateIllegalStateException(message: "cleanup")
        _ = job.cancel(cause: first)
        if async {
            task.completeExceptionally(with: cleanup)
            #expect(task.completionSnapshot().exception == first)
        } else {
            _ = job.completeExceptionally(with: cleanup)
        }
        #expect(job.join() == first)
    }

    @Test(arguments: [false, true])
    func successfulChildDoesNotCancelScopeWithoutJob(async: Bool) {
        let scope = RuntimeCoroutineScope()
        let task = RuntimeAsyncTask()
        let completed = async ? task.completionJob : RuntimeJobHandle()
        let sibling = RuntimeJobHandle()
        sibling.markScheduled()
        let childObject: AnyObject = async ? task : completed
        let childHandle = Int(bitPattern: Unmanaged.passRetained(childObject).toOpaque())
        let siblingHandle = Int(bitPattern: Unmanaged.passRetained(sibling).toOpaque())
        scope.registerChild(childHandle)
        scope.registerChild(siblingHandle)
        if async { task.complete(with: 42) } else { _ = completed.complete(with: 42) }
        #expect(!scope.isCancelled)
        #expect(sibling.isActiveSnapshot())
        _ = sibling.complete(with: 0)
        #expect(scope.waitForChildren() == 0)
    }

    @Test
    func childCancellationDoesNotFailParent() {
        let parent = RuntimeJobHandle()
        parent.markStarted()
        let child = RuntimeJobHandle()
        parent.registerChild(runtimeRegisterObject(child))
        _ = child.completeExceptionally(with: runtimeAllocateCancellationException())
        #expect(parent.isActiveSnapshot())
    }

    @Test(arguments: [false, true])
    func childCancelledNonCancellationFailureCancelsParentSynchronously(async: Bool) {
        let parent = RuntimeJobHandle()
        parent.markStarted()
        let task = RuntimeAsyncTask()
        let childJob = async ? task.completionJob : RuntimeJobHandle()
        childJob.markStarted()
        let childObject: AnyObject = async ? (task as AnyObject) : childJob
        let childHandle = runtimeRegisterObject(childObject)
        parent.registerChild(childHandle)

        let failure = runtimeAllocateIllegalStateException(message: "child failure")
        #expect(kk_job_child_cancelled(childHandle, failure) == 1)
        #expect(childJob.cancellationSnapshot())
        #expect(!parent.isActiveSnapshot())
        #expect(parent.cancellationCauseSnapshot() == failure)
    }

    @Test
    func childCancelledCancellationExceptionLeavesJobAndParentActive() {
        let parent = RuntimeJobHandle()
        parent.markStarted()
        let child = RuntimeJobHandle()
        child.markStarted()
        let childHandle = runtimeRegisterObject(child)
        parent.registerChild(childHandle)

        let cancellation = runtimeAllocateCancellationException(message: "normal cancellation")
        #expect(kk_job_child_cancelled(childHandle, cancellation) == 1)
        #expect(child.isActiveSnapshot())
        #expect(parent.isActiveSnapshot())
    }

    @Test
    func coroutineScopeJobCancellationWakesItsBlockContinuation() throws {
        let outerTaskKey = RuntimeCoroutineScopeTaskKey.installedKey
        let outerJob = RuntimeJobHandle.current
        let continuation = kk_coroutine_continuation_new(1410)
        let state = try #require(runtimeContinuationState(from: continuation))
        let previousStateJob = state.jobHandle
        let taskKey = RuntimeCoroutineScopeTaskKey.installFreshKey()
        RuntimeContinuationState.installState(state, forTask: taskKey)
        RuntimeCoroutineScope.installScope(nil, forTask: taskKey)
        RuntimeJobHandle.current = nil

        let scopeHandle = kk_coroutine_scope_new()
        defer {
            _ = kk_coroutine_scope_wait(scopeHandle)
            state.jobHandle = previousStateJob
            RuntimeContinuationState.removeState(forTask: taskKey)
            RuntimeCoroutineScope.removeScope(forTask: taskKey)
            RuntimeCoroutineScopeTaskKey.restoreKey(outerTaskKey)
            RuntimeJobHandle.current = outerJob
            _ = kk_coroutine_state_exit(continuation, 0)
        }

        let scope = try #require(runtimeCoroutineScope(from: scopeHandle))
        let scopeJob = try #require(scope.job)
        let resumed = RuntimeCompletionFlag()
        state.resumesInline = true
        state.installResumeContinuation { resumed.set() }

        _ = scopeJob.cancel(cause: runtimeAllocateIllegalStateException(message: "child failure"))

        #expect(scopeJob.continuationState === state)
        #expect(resumed.isSet)
    }
}

@_cdecl("noncancellable_return_block_job")
func noncancellable_return_block_job(_ continuation: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    outThrown?.pointee = 0
    return RuntimeContinuationState.current?.jobHandle?.identityHandle ?? 0
}

@_cdecl("noncancellable_throw_from_block")
func noncancellable_throw_from_block(_ continuation: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    let state = runtimeContinuationState(from: continuation)
    state?.setLauncherArg(0, value: Int64(state?.jobHandle?.identityHandle ?? 0))
    outThrown?.pointee = runtimeAllocateIllegalStateException(message: "cleanup")
    return 0
}

@Suite(.runtimeIsolation(.gcAndMetadata))
struct RuntimeNonCancellableTests {
    private func nominalToken(_ name: String) -> Int {
        let typeID = runtimeStableNominalTypeID(fqName: name)
        return Int(RuntimeTypeTokenEncoding.nominalBase | (typeID << RuntimeTypeTokenEncoding.payloadShift))
    }

    @Test func singletonSupportsNominalChecksAndCasts() {
        let singleton = kk_non_cancellable_instance()
        #expect(kk_non_cancellable_instance() == singleton)
        for name in [
            "kotlinx.coroutines.NonCancellable", "kotlinx.coroutines.Job",
            "kotlin.coroutines.AbstractCoroutineContextElement",
            "kotlin.coroutines.CoroutineContext.Element", "kotlin.coroutines.CoroutineContext",
        ] {
            let token = nominalToken(name)
            #expect(kk_op_is(singleton, token) == 1)
            #expect(kk_op_safe_cast(singleton, token) == singleton)
            var thrown = 123
            #expect(kk_op_cast(singleton, token, &thrown) == singleton)
            #expect(thrown == 0)
        }
        let unrelated = nominalToken("kotlinx.coroutines.Deferred")
        #expect(kk_op_is(singleton, unrelated) == 0)
        #expect(kk_op_safe_cast(singleton, unrelated) == runtimeNullSentinelInt)
        var thrown = 0
        _ = kk_op_cast(singleton, unrelated, &thrown)
        #expect(thrown != 0)
    }

    @Test func joinThrowsButAwaitCancellationStillSuspends() throws {
        let continuation = kk_coroutine_continuation_new(1087)
        var thrown = 0
        #expect(kk_job_join(kk_non_cancellable_instance(), continuation, &thrown) == 0)
        let pointer = try #require(UnsafeMutableRawPointer(bitPattern: thrown))
        let exception = try #require(tryCast(pointer, to: RuntimeThrowableBox.self))
        #expect(exception.message == "This job is always active")
        #expect(runtimeThrowableMatchesNominalTypeID(
            exception,
            targetTypeID: runtimeStableNominalTypeID(fqName: "kotlin.UnsupportedOperationException")
        ))
        #expect(kk_await_cancellation(continuation) == Int(bitPattern: kk_coroutine_suspended()))
        thrown = 0
        #expect(kk_job_await_completion(kk_non_cancellable_instance(), continuation, &thrown) == 0)
        #expect(thrown != 0)
    }

    @Test func nestedShieldSuppressesOnlyCancellationResumes() {
        let state = RuntimeContinuationState(functionID: 1087)
        let loop = RuntimeEventLoop()
        state.eventLoop = loop
        let resumed = RuntimeCompletionFlag()
        state.beginCancellationShield()
        state.beginCancellationShield()
        state.signalResume(isCancellation: true)
        state.installResumeContinuation { resumed.set() }
        let outerCancellationResumed = loop.run(until: { resumed.isSet }, deadline: Date().addingTimeInterval(0.01))
        #expect(!outerCancellationResumed)
        state.endCancellationShield()
        state.signalResume(isCancellation: true)
        let nestedCancellationResumed = loop.run(until: { resumed.isSet }, deadline: Date().addingTimeInterval(0.01))
        #expect(!nestedCancellationResumed)
        state.signalResume()
        let completionResumed = loop.run(until: { resumed.isSet }, deadline: Date().addingTimeInterval(1))
        #expect(completionResumed)
        state.endCancellationShield()

        let cancelled = RuntimeCompletionFlag()
        state.installResumeContinuation { cancelled.set() }
        state.signalResume(isCancellation: true)
        let unshieldedCancellationResumed = loop.run(until: { cancelled.isSet }, deadline: Date().addingTimeInterval(1))
        #expect(unshieldedCancellationResumed)
    }

    @Test func ordinaryCompletedJobJoinClearsThrowSlot() {
        let job = kk_job_new()
        _ = kk_job_complete(job, 42)
        var thrown = 123
        #expect(kk_job_join(job, 0, &thrown) == 42)
        #expect(thrown == 0)
    }

    @Test func forwardedCancellationRespectsChildShield() {
        let caller = RuntimeContinuationState(functionID: 1087)
        let child = RuntimeContinuationState(functionID: 1088)
        let loop = RuntimeEventLoop()
        child.eventLoop = loop
        let resumed = RuntimeCompletionFlag()
        caller.bindSuspendedCallChild(child)
        child.beginCancellationShield()
        child.installResumeContinuation { resumed.set() }
        caller.signalResume(isCancellation: true)
        let cancelled = loop.run(until: { resumed.isSet }, deadline: Date().addingTimeInterval(0.01))
        #expect(!cancelled)
        caller.signalResume()
        let completed = loop.run(until: { resumed.isSet }, deadline: Date().addingTimeInterval(1))
        #expect(completed)
        child.endCancellationShield()
        caller.unbindSuspendedCallChild(child)
    }

    @Test(arguments: [false, true])
    func withContextUsesDistinctBlockJobAndRestoresCancelledCaller(fullContext: Bool) throws {
        let continuation = kk_coroutine_continuation_new(1087)
        let state = try #require(runtimeContinuationState(from: continuation))
        let original = RuntimeJobHandle()
        state.jobHandle = original
        _ = original.cancel()
        let entry = unsafeBitCast(
            noncancellable_return_block_job as @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int,
            to: Int.self
        )
        let context = kk_non_cancellable_instance()
        let result = fullContext
            ? kk_with_context_full(context, entry, continuation)
            : kk_with_context(context, entry, continuation)
        let blockJob = try #require(runtimeJobHandle(from: result))
        #expect(result != context)
        #expect(blockJob !== original)
        #expect(blockJob.completedSnapshot())
        #expect(!blockJob.cancellationSnapshot())
        #expect(state.jobHandle === original)
        var thrown = 0
        #expect(kk_coroutine_check_cancellation(continuation, &thrown) == 1)
    }

    @Test func throwingWithContextCompletesBlockJobAndRestoresCaller() throws {
        let continuation = kk_coroutine_continuation_new(1087)
        let state = try #require(runtimeContinuationState(from: continuation))
        let original = RuntimeJobHandle()
        state.jobHandle = original
        let entry = unsafeBitCast(
            noncancellable_throw_from_block as @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int,
            to: Int.self
        )
        _ = kk_with_context_full(kk_non_cancellable_instance(), entry, continuation)
        let blockJob = try state.withRetainedLauncherArgs { args in
            try #require(runtimeJobHandle(from: Int(args[0] ?? 0)))
        }
        #expect(blockJob.isFailedSnapshot())
        #expect(blockJob.completedSnapshot())
        #expect(state.jobHandle === original)
    }
}
