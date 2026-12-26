import Foundation
@testable import Runtime
import Testing

private typealias AwaitCancellationEntry = @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int

@_cdecl("runtime_test_await_cancellation_wrapper_body")
func runtime_test_await_cancellation_wrapper_body(_ continuation: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    if kk_coroutine_state_enter(continuation, 9_584) == 0 {
        _ = kk_coroutine_state_set_label(continuation, 1)
        return kk_await_cancellation(continuation)
    }
    outThrown?.pointee = kk_coroutine_state_get_thrown_exception(continuation)
    return kk_coroutine_state_exit(continuation, 0)
}

@_cdecl("runtime_test_suspend_wrapper_throw_body")
func runtime_test_suspend_wrapper_throw_body(_ continuation: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    outThrown?.pointee = runtimeAllocateThrowable(message: "wrapper failure")
    return kk_coroutine_state_exit(continuation, 0)
}

@_cdecl("runtime_test_suspend_wrapper_throw_thunk")
func runtime_test_suspend_wrapper_throw_thunk(_ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    let entry = unsafeBitCast(runtime_test_suspend_wrapper_throw_body as AwaitCancellationEntry, to: Int.self)
    return kk_coroutine_call_suspend_wrapper(entry, kk_coroutine_continuation_new(9_585), outThrown)
}

@Suite(.runtimeIsolation(.gcOnly))
struct RuntimeAwaitCancellationTests {
    @Test(arguments: [false, true])
    func scopeJobCancellationWakesAwaitAndRestoresEnclosingJob(isSupervisor: Bool) {
        let previousState = RuntimeContinuationState.current
        let previousScope = RuntimeCoroutineScope.current
        let previousJob = RuntimeJobHandle.current
        let previousLoop = RuntimeEventLoop.current
        defer {
            RuntimeContinuationState.current = previousState
            RuntimeCoroutineScope.current = previousScope
            RuntimeJobHandle.current = previousJob
            RuntimeEventLoop.current = previousLoop
        }
        let continuation = kk_coroutine_continuation_new(9_588)
        let state = runtimeContinuationState(from: continuation)!
        let enclosingJob = RuntimeJobHandle()
        enclosingJob.markStarted()
        state.jobHandle = enclosingJob
        RuntimeContinuationState.current = state
        RuntimeCoroutineScope.current = nil
        RuntimeJobHandle.current = enclosingJob
        let scopeRaw = isSupervisor ? kk_supervisor_scope_new() : kk_coroutine_scope_new()
        let scope = runtimeCoroutineScope(from: scopeRaw)!
        #expect(state.jobHandle === scope.job)
        #expect(RuntimeJobHandle.current === scope.job)
        let loop = RuntimeEventLoop()
        state.eventLoop = loop
        RuntimeEventLoop.current = loop
        #expect(kk_await_cancellation(continuation) == Int(bitPattern: kk_coroutine_suspended()))
        let resumed = RuntimeCompletionFlag()
        state.installResumeContinuation { resumed.set() }
        _ = scope.job!.cancel()
        let didResume = loop.run(until: { resumed.isSet }, deadline: Date().addingTimeInterval(1))
        #expect(didResume)
        state.consumeCancellableDelivery()
        #expect(state.thrownException == scope.job!.cancellationCauseSnapshot())
        _ = kk_coroutine_scope_wait(scopeRaw)
        #expect(state.jobHandle === enclosingJob)
        #expect(RuntimeJobHandle.current === enclosingJob)
        #expect(!enclosingJob.cancellationSnapshot())
        _ = enclosingJob.complete(with: 0)
    }

    @Test func suspendWrapperReturnsBeforeItsParkedBodyCompletes() {
        let previousState = RuntimeContinuationState.current
        let previousLoop = RuntimeEventLoop.current
        defer {
            RuntimeContinuationState.current = previousState
            RuntimeEventLoop.current = previousLoop
        }
        let callerRaw = kk_coroutine_continuation_new(9_586)
        let caller = runtimeContinuationState(from: callerRaw)!
        let job = RuntimeJobHandle()
        job.markStarted()
        caller.jobHandle = job
        let loop = RuntimeEventLoop()
        caller.eventLoop = loop
        RuntimeEventLoop.current = loop
        RuntimeContinuationState.current = caller
        let entry = unsafeBitCast(runtime_test_await_cancellation_wrapper_body as AwaitCancellationEntry, to: Int.self)
        var thrown = 0
        let result = kk_coroutine_call_suspend_wrapper(entry, kk_coroutine_continuation_new(9_584), &thrown)
        #expect(result == Int(bitPattern: kk_coroutine_suspended()))
        #expect(thrown == 0)
        let resumed = RuntimeCompletionFlag()
        caller.installResumeContinuation { resumed.set() }
        _ = job.cancel()
        let didResume = loop.run(until: { resumed.isSet }, deadline: Date().addingTimeInterval(1))
        #expect(didResume)
        #expect(caller.thrownException == job.cancellationCauseSnapshot())
        _ = job.complete(with: 0)
    }

    @Test func suspendFunctionValuePreservesImmediateWrapperFailure() {
        let previousState = RuntimeContinuationState.current
        defer { RuntimeContinuationState.current = previousState }
        let callerRaw = kk_coroutine_continuation_new(9_587)
        let caller = runtimeContinuationState(from: callerRaw)!
        RuntimeContinuationState.current = caller
        typealias Thunk = @convention(c) (UnsafeMutablePointer<Int>?) -> Int
        let thunk = unsafeBitCast(runtime_test_suspend_wrapper_throw_thunk as Thunk, to: Int.self)
        var thrown = 0
        let result = kk_suspend_function_invoke_0(thunk, callerRaw, &thrown)
        #expect(result == Int(bitPattern: kk_coroutine_suspended()))
        #expect(thrown == 0)
        #expect(caller.thrownException != 0)
    }

    @Test func suspendWrapperForOrdinaryCallerForwardsFailure() {
        let previousState = RuntimeContinuationState.current
        defer { RuntimeContinuationState.current = previousState }
        RuntimeContinuationState.current = nil
        var thrown = 0
        _ = runtime_test_suspend_wrapper_throw_thunk(&thrown)
        #expect(thrown != 0)
    }

    @Test(arguments: [false, true], [false, true])
    func scopeCancellationWakesParkedContinuation(isSupervisor: Bool, cancelledBeforeParking: Bool) {
        let previousJob = RuntimeJobHandle.current
        let parent = RuntimeJobHandle()
        parent.markStarted()
        RuntimeJobHandle.current = parent
        defer { RuntimeJobHandle.current = previousJob }

        let scope = RuntimeCoroutineScope(isSupervisor: isSupervisor)
        let scopeJob = scope.installJob()
        let continuation = kk_coroutine_continuation_new(9_580)
        let state = runtimeContinuationState(from: continuation)!
        state.scope = scope
        state.jobHandle = scopeJob
        // A scope block's continuation is not the job's launcher continuation.
        #expect(scopeJob.continuationState == nil)
        let loop = RuntimeEventLoop()
        state.eventLoop = loop
        let resumed = RuntimeCompletionFlag()

        if cancelledBeforeParking {
            _ = parent.cancel()
        }
        let suspended = Int(bitPattern: kk_coroutine_suspended())
        #expect(kk_await_cancellation(continuation) == suspended)
        state.installResumeContinuation { resumed.set() }
        if !cancelledBeforeParking {
            _ = parent.cancel()
        }

        let didResume = loop.run(until: { resumed.isSet }, deadline: Date().addingTimeInterval(1))
        #expect(didResume)
        state.consumeCancellableDelivery()
        #expect(state.thrownException == scopeJob.cancellationCauseSnapshot())
        #expect(scopeJob.cancellationSnapshot())
        #expect(scope.isCancelled)
        _ = scopeJob.complete(with: 0)
        _ = parent.complete(with: 0)
    }

    @Test func cancellingJobWakesEveryParkedContinuation() {
        let job = RuntimeJobHandle()
        job.markStarted()
        let loop = RuntimeEventLoop()
        let continuations = (0..<2).map { offset in
            let continuation = kk_coroutine_continuation_new(9_581 + offset)
            let state = runtimeContinuationState(from: continuation)!
            state.jobHandle = job
            state.eventLoop = loop
            let resumed = RuntimeCompletionFlag()
            #expect(kk_await_cancellation(continuation) == Int(bitPattern: kk_coroutine_suspended()))
            state.installResumeContinuation { resumed.set() }
            return (state, resumed)
        }

        _ = job.cancel()
        for (state, resumed) in continuations {
            let didResume = loop.run(until: { resumed.isSet }, deadline: Date().addingTimeInterval(1))
            #expect(didResume)
            state.consumeCancellableDelivery()
            #expect(state.thrownException == job.cancellationCauseSnapshot())
        }
        _ = job.complete(with: 0)
    }

    @Test func normalJobCompletionDoesNotResumeAwaitCancellation() {
        let job = RuntimeJobHandle()
        job.markStarted()
        let continuation = kk_coroutine_continuation_new(9_583)
        let state = runtimeContinuationState(from: continuation)!
        state.jobHandle = job
        let loop = RuntimeEventLoop()
        state.eventLoop = loop
        let resumed = RuntimeCompletionFlag()
        #expect(kk_await_cancellation(continuation) == Int(bitPattern: kk_coroutine_suspended()))
        state.installResumeContinuation { resumed.set() }

        _ = job.complete(with: 0)
        let didResume = loop.run(until: { resumed.isSet }, deadline: Date().addingTimeInterval(0.02))
        #expect(!didResume)
        #expect(state.thrownException == 0)
    }
}

@Suite(.runtimeIsolation(.gcOnly))
struct RuntimeMutexContinuationTests {
    @Test(arguments: [false, true])
    func alreadyCancelledWaiterReceivesCancellation(owner: Bool) throws {
        let mutex = RuntimeMutexHandle()
        #expect(mutex.tryLock())
        let job = RuntimeJobHandle()
        job.markStarted()
        #expect(job.cancel())
        let continuation = kk_coroutine_continuation_new(2138)
        let state = try #require(runtimeContinuationState(from: continuation))
        state.jobHandle = job
        let token = owner ? 42 : 0
        #expect(mutex.lockSync(continuation: continuation, owner: token, outThrown: nil)
            == Int(bitPattern: kk_coroutine_suspended()))
        state.consumeCancellableDelivery()
        #expect(kk_is_cancellation_exception(state.takeThrownException()) == 1)
        #expect(mutex.unlock() == 0)
        #expect(!mutex.isLocked)
    }

    @Test(arguments: [false, true], [false, true])
    func cancelledAcquisitionReturnsOwnership(owner: Bool, cancelAfterHandoff: Bool) throws {
        let mutex = RuntimeMutexHandle()
        #expect(mutex.tryLock())
        let job = RuntimeJobHandle()
        job.markStarted()
        let continuation = kk_coroutine_continuation_new(2139)
        let state = try #require(runtimeContinuationState(from: continuation))
        state.jobHandle = job
        job.continuationState = state
        let token = owner ? 42 : 0
        var thrown = 0
        #expect(mutex.lockSync(continuation: continuation, owner: token, outThrown: &thrown)
            == Int(bitPattern: kk_coroutine_suspended()))
        #expect(thrown == 0)
        if cancelAfterHandoff {
            #expect(mutex.unlock() == 0)
            #expect(mutex.isLocked)
        }
        #expect(job.cancel())
        state.consumeCancellableDelivery()
        #expect(kk_is_cancellation_exception(state.takeThrownException()) == 1)
        if !cancelAfterHandoff {
            #expect(mutex.unlock() == 0)
        }
        #expect(!mutex.isLocked)
        #expect(!mutex.holdsLock(owner: token))
        #expect(mutex.tryLock())
        #expect(mutex.unlock() == 0)
    }

    @Test(arguments: [false, true])
    func deliveredAcquisitionSurvivesLaterCancellation(owner: Bool) throws {
        let mutex = RuntimeMutexHandle()
        #expect(mutex.tryLock())
        let job = RuntimeJobHandle()
        job.markStarted()
        let continuation = kk_coroutine_continuation_new(2140)
        let state = try #require(runtimeContinuationState(from: continuation))
        state.jobHandle = job
        job.continuationState = state
        let token = owner ? 42 : 0
        #expect(mutex.lockSync(continuation: continuation, owner: token, outThrown: nil)
            == Int(bitPattern: kk_coroutine_suspended()))
        #expect(mutex.unlock() == 0)
        state.consumeCancellableDelivery()
        #expect(state.takeThrownException() == 0)
        #expect(job.cancel())
        #expect(mutex.isLocked)
        if owner { #expect(mutex.holdsLock(owner: token)) }
        #expect(mutex.unlock(expectedOwner: token) == 0)
    }
}

private final class AsyncCancellationCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    func record() {
        lock.lock()
        count += 1
        lock.unlock()
    }

    func snapshot() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }

    func reset() {
        lock.lock()
        count = 0
        lock.unlock()
    }
}

private let asyncCancellationCounter = AsyncCancellationCounter()

private func asyncCancellationBody(_ continuation: Int, _ thrown: UnsafeMutablePointer<Int>?) -> Int {
    asyncCancellationCounter.record()
    thrown?.pointee = 0
    return kk_coroutine_state_exit(continuation, 42)
}

@Suite(.runtimeIsolation(.gcOnly, resetAdditionalState: { asyncCancellationCounter.reset() }))
struct RuntimeAsyncCancellationTests {
    private typealias Entry = @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int

    @Test(
        arguments: [
            ("default", false, 0),
            ("default", true, 0),
            ("lazy", false, 0),
            ("lazy", true, 0),
            ("atomic", false, 1),
            ("atomic", true, 1),
            ("scopeDefault", false, 0),
            ("scopeDefault", true, 0),
            ("scopeLazy", false, 0),
            ("scopeLazy", true, 0),
            ("scopeAtomic", false, 1),
            ("scopeAtomic", true, 1),
        ]
    )
    func cancelBeforeDispatch(
        testCase: (mode: String, withContinuation: Bool, expectedCancellationCount: Int)
    ) throws {
        let (mode, withContinuation, expectedCancellationCount) = testCase
        let savedLoop = RuntimeEventLoop.current
        let loop = RuntimeEventLoop()
        RuntimeEventLoop.current = loop
        defer { RuntimeEventLoop.current = savedLoop }
        let entry = unsafeBitCast(asyncCancellationBody as Entry, to: Int.self)
        let continuation = kk_coroutine_continuation_new(9700)
        let scope = kk_coroutine_scope_new_with_context(0)
        let handle: Int
        switch mode {
        case "default":
            handle = withContinuation ? kk_kxmini_async_with_cont(entry, continuation) : kk_kxmini_async(entry, 9700)
        case "lazy":
            handle = withContinuation ? kk_kxmini_async_lazy_with_cont(entry, continuation) : kk_kxmini_async_lazy(entry, 9700)
        case "atomic":
            handle = withContinuation ? kk_kxmini_async_atomic_with_cont(entry, continuation) : kk_kxmini_async_atomic(entry, 9700)
        default:
            let start = mode == "scopeLazy" ? 1 : (mode == "scopeAtomic" ? 2 : 0)
            handle = kk_coroutine_scope_async_with_cont(scope, 0, start, entry, continuation, 0)
        }
        let task = try #require(runtimeAsyncTask(from: handle))
        // Exercise cancellation after a LAZY start has enqueued work, too.
        if withContinuation { task.startIfNeeded() }
        _ = kk_job_cancel(handle)
        let expectedCompletedBeforeDrain = expectedCancellationCount == 0
        #expect(task.isCompletedSnapshot() == expectedCompletedBeforeDrain)
        #expect(kk_job_join(handle, 0) == 0)
        let drained = RuntimeCompletionFlag()
        loop.enqueue { drained.set() }
        let didDrain = loop.run(until: { drained.isSet }, deadline: Date().addingTimeInterval(2))
        #expect(didDrain)
        #expect(asyncCancellationCounter.snapshot() == expectedCancellationCount)
        #expect(kk_job_is_completed(handle) == 1)
        #expect(kk_job_is_cancelled(handle) == 1)
        let caller = kk_coroutine_continuation_new(9701)
        #expect(kk_kxmini_async_await(handle, caller) == Int(bitPattern: kk_coroutine_suspended()))
        #expect(kk_is_cancellation_exception(Int(kk_coroutine_state_get_thrown_exception(caller))) == 1)
        _ = kk_coroutine_state_exit(caller, 0)
        _ = kk_coroutine_scope_wait(scope)
    }

    @Test(arguments: [false, true])
    func completedJoinIgnoresFailureButAwaitPropagates(cancelled: Bool) throws {
        let task = RuntimeAsyncTask()
        let handle = Int(bitPattern: Unmanaged.passRetained(task).toOpaque())
        defer { Unmanaged<RuntimeAsyncTask>.fromOpaque(UnsafeRawPointer(bitPattern: handle)!).release() }
        if cancelled {
            task.cancel()
        } else {
            task.completeExceptionally(with: runtimeAllocateThrowable(message: "failed"))
        }
        let exception = task.completionSnapshot().exception
        let joiner = kk_coroutine_continuation_new(9702)
        #expect(kk_job_join(handle, joiner) == 0)
        #expect(kk_job_join(handle, 0) == 0)
        #expect(kk_coroutine_state_get_thrown_exception(joiner) == 0)
        #expect(kk_kxmini_async_await(handle, joiner) == Int(bitPattern: kk_coroutine_suspended()))
        #expect(kk_coroutine_state_get_thrown_exception(joiner) == exception)
        _ = kk_coroutine_state_exit(joiner, 0)
    }

    @Test(arguments: [false, true])
    func pendingJoinAndAwaitHaveDistinctResumers(cancelled: Bool) throws {
        let task = RuntimeAsyncTask()
        let handle = Int(bitPattern: Unmanaged.passRetained(task).toOpaque())
        defer { Unmanaged<RuntimeAsyncTask>.fromOpaque(UnsafeRawPointer(bitPattern: handle)!).release() }
        #expect(task.markStarted())
        let joiner = kk_coroutine_continuation_new(9703)
        let awaiter = kk_coroutine_continuation_new(9704)
        #expect(kk_job_join(handle, joiner) == Int(bitPattern: kk_coroutine_suspended()))
        #expect(kk_kxmini_async_await(handle, awaiter) == Int(bitPattern: kk_coroutine_suspended()))
        let completion = AsyncCancellationCounter()
        task.addCompletionResumer { _, _ in completion.record() }
        let failure = runtimeAllocateThrowable(message: "failed")
        if cancelled {
            task.cancel()
            task.cancel()
            #expect(!task.isCompletedSnapshot())
            #expect(!task.completionJob.completedSnapshot())
            #expect(completion.snapshot() == 0)
            task.complete(with: 42)
        } else {
            task.completeExceptionally(with: failure)
        }
        #expect(task.isCompletedSnapshot())
        #expect(task.completionJob.completedSnapshot())
        #expect(kk_coroutine_state_get_thrown_exception(joiner) == 0)
        #expect(kk_coroutine_state_get_thrown_exception(awaiter) == task.completionSnapshot().exception)
        task.complete(with: 99)
        task.cancel()
        #expect(completion.snapshot() == 1)
        _ = kk_coroutine_state_exit(joiner, 0)
        _ = kk_coroutine_state_exit(awaiter, 0)
    }

    @Test
    func cancellationPreservesExplicitCauseAndNormalizesNull() {
        let cause = runtimeAllocateCancellationException(message: "explicit cause")
        let task = RuntimeAsyncTask()
        task.cancel(cause: cause)
        #expect(task.completionSnapshot().exception == cause)
        let nullCauseTask = RuntimeAsyncTask()
        nullCauseTask.cancel(cause: runtimeNullSentinelInt)
        #expect(kk_is_cancellation_exception(nullCauseTask.completionSnapshot().exception) == 1)
    }

    @Test
    func cancelledBodyFailureStillPropagatesThroughAwait() throws {
        let task = RuntimeAsyncTask()
        #expect(task.markStarted())
        task.cancel()
        let failure = runtimeAllocateThrowable(message: "finally failed")
        task.completeExceptionally(with: failure)
        let outcome = task.awaitResult(callerState: nil)
        guard case .completed(let result, let exception) = outcome else {
            Issue.record("completed task suspended")
            return
        }
        #expect(result == 0)
        #expect(exception == failure)
        #expect(task.isCancelledSnapshot())
        #expect(task.completionJob.completedSnapshot())
    }

    @Test
    func cancellationRacingCompletionKeepsJobStateConsistent() {
        for _ in 0..<100 {
            let task = RuntimeAsyncTask()
            #expect(task.markStarted())
            let group = DispatchGroup()
            DispatchQueue.global().async(group: group) { task.cancel() }
            DispatchQueue.global().async(group: group) { task.complete(with: 42) }
            group.wait()
            #expect(task.isCompletedSnapshot())
            #expect(task.completionJob.completedSnapshot())
            #expect(task.isCancelledSnapshot() == task.completionJob.cancellationSnapshot())
        }
    }

    @Test
    func joinStillChecksCallingCoroutineCancellation() throws {
        let task = RuntimeAsyncTask()
        let handle = Int(bitPattern: Unmanaged.passRetained(task).toOpaque())
        defer { Unmanaged<RuntimeAsyncTask>.fromOpaque(UnsafeRawPointer(bitPattern: handle)!).release() }
        task.complete(with: 42)
        let caller = kk_coroutine_continuation_new(9705)
        let state = try #require(runtimeContinuationState(from: caller))
        let callerJob = RuntimeJobHandle()
        state.jobHandle = callerJob
        _ = callerJob.cancel()
        #expect(kk_job_join(handle, caller) == Int(bitPattern: kk_coroutine_suspended()))
        #expect(kk_is_cancellation_exception(state.thrownException) == 1)
        _ = kk_coroutine_state_exit(caller, 0)
    }
}
