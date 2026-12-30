import Dispatch
import Foundation
@testable import Runtime
import Testing

private final class ScopeFailurePublicationGate: @unchecked Sendable {
    let entered = DispatchSemaphore(value: 0)
    let release = DispatchSemaphore(value: 0)
}

private func scopeFailureCloseGate(_ closure: Int, _: Int, _ thrown: UnsafeMutablePointer<Int>?) -> Int {
    let gate = Unmanaged<ScopeFailurePublicationGate>.fromOpaque(UnsafeRawPointer(bitPattern: closure)!).takeUnretainedValue()
    gate.entered.signal()
    _ = gate.release.wait(timeout: .now() + .seconds(5))
    thrown?.pointee = 0
    return 0
}

private func scopeContextWithContextReceiver(_ continuation: Int, _ thrown: UnsafeMutablePointer<Int>?) -> Int {
    thrown?.pointee = 0
    let scope = runtimeCoroutineScope(from: kk_coroutine_current_scope())!
    return kk_coroutine_state_exit(continuation, runtimeRegisterObject(scope))
}

private func scopeContextWithContextFailure(_ continuation: Int, _ thrown: UnsafeMutablePointer<Int>?) -> Int {
    let failure = Int(kk_coroutine_launcher_arg_get(continuation, 0))
    thrown?.pointee = failure
    return kk_coroutine_state_exit(continuation, 0)
}

@Suite(.serialized)
struct RuntimeCoroutineScopeContextTests {
    private func cancellationBox(_ raw: Int) -> RuntimeCancellationBox {
        Unmanaged<RuntimeCancellationBox>.fromOpaque(UnsafeRawPointer(bitPattern: raw)!).takeUnretainedValue()
    }

    @Test(arguments: [false, true], [false, true])
    func contextCancelPreservesExplicitCause(embedded: Bool, task: Bool) {
        let jobRaw = task ? runtimeRegisterObject(RuntimeAsyncTask()) : kk_job_new()
        let jobRoot = RuntimeGCRootedValue(jobRaw)
        let contextRaw = embedded ? runtimeRegisterObject(RuntimeCoroutineContext(jobHandleRaw: jobRaw)) : jobRaw
        let contextRoot = RuntimeGCRootedValue(contextRaw)
        let cause = runtimeAllocateCancellationException(message: "explicit context cause")
        let causeRoot = RuntimeGCRootedValue(cause)
        defer {
            withExtendedLifetime(jobRoot) {}
            withExtendedLifetime(contextRoot) {}
            withExtendedLifetime(causeRoot) {}
        }
        #expect(kk_context_cancel(contextRaw, cause) == 0)
        #expect(kk_job_is_cancelled(jobRaw) == 1)
        #expect(kk_job_get_cancellation_exception(jobRaw) == cause)
        let later = runtimeAllocateCancellationException(message: "later context cause")
        #expect(kk_context_cancel(contextRaw, later) == 0)
        #expect(kk_job_get_cancellation_exception(jobRaw) == cause)
    }

    @Test(arguments: [false, true], [false, true])
    func contextCancelWithoutCauseKeepsDefaultCancellation(embedded: Bool, nullCause: Bool) {
        let jobRaw = kk_job_new()
        let jobRoot = RuntimeGCRootedValue(jobRaw)
        let contextRaw = embedded ? runtimeRegisterObject(RuntimeCoroutineContext(jobHandleRaw: jobRaw)) : jobRaw
        let contextRoot = RuntimeGCRootedValue(contextRaw)
        defer {
            withExtendedLifetime(jobRoot) {}
            withExtendedLifetime(contextRoot) {}
        }
        #expect(kk_context_cancel(contextRaw, nullCause ? runtimeNullSentinelInt : 0) == 0)
        #expect(kk_job_is_cancelled(jobRaw) == 1)
        let cause = kk_job_get_cancellation_exception(jobRaw)
        #expect(cause != 0 && cause != runtimeNullSentinelInt)
        #expect(kk_is_cancellation_exception(cause) == 1)
    }

    @Test(arguments: [false, true])
    func contextCancelWithCauseDoesNotCancelNonCancellable(embedded: Bool) {
        let nonCancellable = kk_non_cancellable_instance()
        let contextRaw = embedded ? runtimeRegisterObject(RuntimeCoroutineContext(jobHandleRaw: nonCancellable)) : nonCancellable
        let contextRoot = RuntimeGCRootedValue(contextRaw)
        defer { withExtendedLifetime(contextRoot) {} }
        let cause = runtimeAllocateCancellationException(message: "ignored")
        #expect(kk_context_cancel(contextRaw, cause) == 0)
        #expect(kk_job_is_cancelled(nonCancellable) == 0)
        #expect(kk_job_is_active(nonCancellable) == 1)
    }

    @Test(arguments: [
        (false, "child"),
        (true, "parent"),
    ])
    func withContextReceiverRetainsItsOwnContextAfterReturn(
        testCase: (emptyOverride: Bool, expectedContextName: String)
    ) throws {
        let (emptyOverride, expectedContextName) = testCase
        let savedState = RuntimeContinuationState.current
        let savedScope = RuntimeCoroutineScope.current
        let savedJob = RuntimeJobHandle.current
        RuntimeContinuationState.current = nil
        let parent = RuntimeCoroutineScope(context: RuntimeCoroutineContext(name: "parent"))
        let parentJob = parent.installJob()
        RuntimeCoroutineScope.current = parent
        RuntimeJobHandle.current = parentJob
        defer {
            RuntimeContinuationState.current = savedState
            RuntimeCoroutineScope.current = savedScope
            RuntimeJobHandle.current = savedJob
        }
        let override = emptyOverride ? 0 : runtimeRegisterObject(RuntimeCoroutineContext(name: "child"))
        let continuation = kk_coroutine_continuation_new(9_596)
        let state = try #require(runtimeContinuationState(from: continuation))
        let entry = unsafeBitCast(scopeContextWithContextReceiver as @convention(c)
            (Int, UnsafeMutablePointer<Int>?) -> Int, to: Int.self)
        var thrown = 0
        let raw = kk_with_context_full(override, entry, continuation, &thrown)
        #expect(thrown == 0)
        let receiver = try #require(runtimeCoroutineScope(from: raw))
        #expect(receiver !== parent)
        #expect(receiver.job !== parentJob)
        #expect(receiver.job?.completedSnapshot() == true)
        let context = __kk_coroutine_scope_context(raw)
        #expect(resolveToCoroutineContext(context).name == expectedContextName)
        #expect(kk_context_get_job(context) == receiver.job?.identityHandle)
        #expect(receiver.context.jobHandleRaw == receiver.job?.identityHandle)
        #expect(parent.context.name == "parent")
        #expect(parentJob.isActiveSnapshot())
        #expect(state.scope == nil)
    }

    @Test
    func withContextSynchronousFailureUsesItsThrowingABI() {
        let saved = RuntimeContinuationState.current
        RuntimeContinuationState.current = nil
        defer { RuntimeContinuationState.current = saved }
        let failure = runtimeAllocateThrowable(message: "withContext body")
        let continuation = kk_coroutine_continuation_new(9_597)
        _ = kk_coroutine_launcher_arg_set(continuation, 0, Int64(failure))
        let entry = unsafeBitCast(scopeContextWithContextFailure as @convention(c)
            (Int, UnsafeMutablePointer<Int>?) -> Int, to: Int.self)
        var thrown = 0
        _ = kk_with_context_full(0, entry, continuation, &thrown)
        #expect(thrown == failure)
    }

    @Test(arguments: [0, 1, 2])
    func scopeConstructorsPreserveAmbientAndSupervisorPolicy(route: Int) throws {
        let savedState = RuntimeContinuationState.current
        let savedScope = RuntimeCoroutineScope.current
        let savedJob = RuntimeJobHandle.current
        defer {
            RuntimeContinuationState.current = savedState
            RuntimeCoroutineScope.current = savedScope
            RuntimeJobHandle.current = savedJob
        }
        RuntimeContinuationState.current = nil
        RuntimeCoroutineScope.current = nil
        RuntimeJobHandle.current = nil
        let parent = RuntimeCoroutineScope(context: RuntimeCoroutineContext(name: "constructor-parent"))
        let parentJob = parent.installJob()
        let state = RuntimeContinuationState(functionID: 9_599)
        state.scope = parent
        state.jobHandle = parentJob
        RuntimeContinuationState.current = state
        RuntimeCoroutineScope.current = parent
        RuntimeJobHandle.current = parentJob

        let raw = switch route {
        case 1: kk_supervisor_scope_new()
        case 2: kk_coroutine_scope_new_detached()
        default: kk_coroutine_scope_new()
        }
        let scope = try #require(runtimeCoroutineScope(from: raw))
        let job = try #require(scope.job)
        #expect(scope.context.name == "constructor-parent")
        #expect(scope.isSupervisor == (route == 1))
        #expect(job.isSupervisorMarker == (route == 1))
        #expect(job.defaultCancellationMessage == (route == 1 ? "SupervisorCoroutine was cancelled" : "ScopeCoroutine was cancelled"))
        #expect(job !== parentJob)
        #expect(parentJob.registeredChildrenSnapshot().count == 1)

        if route == 2 {
            #expect(RuntimeCoroutineScope.current === parent)
            #expect(RuntimeJobHandle.current === parentJob)
            #expect(state.scope === parent)
            #expect(state.jobHandle === parentJob)
        } else {
            #expect(RuntimeCoroutineScope.current === scope)
            #expect(RuntimeJobHandle.current === job)
            #expect(state.scope === scope)
            #expect(state.jobHandle === job)
        }
        #expect(kk_coroutine_scope_wait(raw) == runtimeNullSentinelInt)
        #expect(parentJob.registeredChildrenSnapshot().isEmpty)
        #expect(RuntimeCoroutineScope.current === parent)
        #expect(RuntimeJobHandle.current === parentJob)
        #expect(state.scope === parent)
        #expect(state.jobHandle === parentJob)
    }

    @Test(arguments: [false, true])
    func handledScopedFailureDetachesFromItsParent(supervisor: Bool) {
        let savedState = RuntimeContinuationState.current
        let savedScope = RuntimeCoroutineScope.current
        let savedJob = RuntimeJobHandle.current
        let parent = RuntimeCoroutineScope()
        let parentJob = parent.installJob()
        let state = RuntimeContinuationState(functionID: 9_598)
        state.scope = parent
        state.jobHandle = parentJob
        RuntimeContinuationState.current = state
        RuntimeCoroutineScope.current = parent
        RuntimeJobHandle.current = parentJob
        defer {
            RuntimeContinuationState.current = savedState
            RuntimeCoroutineScope.current = savedScope
            RuntimeJobHandle.current = savedJob
        }
        let raw = supervisor ? kk_supervisor_scope_new() : kk_coroutine_scope_new()
        #expect(parentJob.registeredChildrenSnapshot().count == 1)
        let failure = runtimeAllocateThrowable(message: "handled scoped failure")
        _ = kk_coroutine_scope_fail(raw, failure)
        #expect(kk_coroutine_scope_wait(raw) == failure)
        #expect(parentJob.registeredChildrenSnapshot().isEmpty)
        #expect(parentJob.isActiveSnapshot())
    }

    @Test(arguments: [false, true])
    func receiverContextUsesItsOwnJobInsteadOfAmbientJob(producerHandle: Bool) {
        let receiver = RuntimeCoroutineScope(context: RuntimeCoroutineContext(name: "receiver"))
        let job = receiver.installJob()
        let channel = RuntimeChannelHandle(capacity: 0)
        channel.bindProducerScope(receiver)
        let receiverRaw = runtimeRegisterObject(receiver)
        let channelRaw = runtimeRegisterObject(channel)
        let handle = producerHandle ? channelRaw : receiverRaw
        let saved = RuntimeContinuationState.current
        let ambient = RuntimeContinuationState(functionID: 9_591)
        ambient.scope = RuntimeCoroutineScope(context: RuntimeCoroutineContext(name: "ambient"))
        let ambientJob = RuntimeJobHandle()
        ambient.jobHandle = ambientJob
        RuntimeContinuationState.current = ambient
        defer { RuntimeContinuationState.current = saved }
        let contextRaw = __kk_coroutine_scope_context(handle)
        #expect(resolveToCoroutineContext(contextRaw).name == "receiver")
        #expect(kk_context_get_job(contextRaw) == job.identityHandle)
        #expect(__kk_coroutine_scope_context(handle) == contextRaw)
        #expect(receiver.context.jobHandleRaw == 0)
        #expect(ambient.jobHandle === ambientJob)
    }

    @Test(arguments: [false, true])
    func scopedBuilderInheritsContextAndRetainsItsOwnCancellation(supervisor: Bool) {
        let savedState = RuntimeContinuationState.current
        let savedScope = RuntimeCoroutineScope.current
        let savedJob = RuntimeJobHandle.current
        let parent = RuntimeCoroutineScope(context: RuntimeCoroutineContext(name: "parent"))
        let parentJob = parent.installJob()
        let state = RuntimeContinuationState(functionID: 9_592)
        state.scope = parent
        state.jobHandle = parentJob
        RuntimeContinuationState.current = state
        RuntimeCoroutineScope.current = parent
        RuntimeJobHandle.current = parentJob
        defer {
            RuntimeContinuationState.current = savedState
            RuntimeCoroutineScope.current = savedScope
            RuntimeJobHandle.current = savedJob
        }
        let raw = supervisor ? kk_supervisor_scope_new() : kk_coroutine_scope_new()
        let scope = runtimeCoroutineScope(from: raw)!
        #expect(scope.context.name == "parent")
        #expect(scope.job !== parentJob)
        let cause = runtimeAllocateCancellationException(message: "original scope reason")
        _ = scope.job!.cancel(cause: cause)
        #expect(kk_coroutine_scope_wait(raw) == cause)
        #expect(state.scope === parent)
        #expect(state.jobHandle === parentJob)
        #expect(parentJob.isActiveSnapshot())
    }

    @Test
    func contextScopeAdoptsTaskBackedJobIdentity() {
        let task = RuntimeAsyncTask()
        let taskRaw = runtimeRegisterObject(task)
        let contextRaw = runtimeRegisterObject(RuntimeCoroutineContext(name: "task", jobHandleRaw: taskRaw))
        let raw = kk_coroutine_scope_new_with_context(contextRaw)
        let scope = runtimeCoroutineScope(from: raw)!
        #expect(scope.job === task.completionJob)
        #expect(kk_context_get_job(__kk_coroutine_scope_context(raw)) == taskRaw)
        _ = kk_coroutine_scope_cancel(raw)
        #expect(task.completionJob.cancellationSnapshot())
    }

    @Test
    func escapedReceiverRetainsTaskIdentityAfterParentJoins() {
        let parent = RuntimeCoroutineScope()
        var escaped: RuntimeCoroutineScope?
        weak var observedTask: RuntimeAsyncTask?
        var taskRaw = 0
        do {
            let task = RuntimeAsyncTask()
            _ = task.markStarted()
            taskRaw = Int(bitPattern: Unmanaged.passRetained(task).toOpaque())
            parent.registerChild(taskRaw)
            escaped = RuntimeCoroutineScope()
            escaped!.adoptJob(task.completionJob)
            observedTask = task
            task.complete(with: 0)
        }
        #expect(parent.waitForChildren() == 0)
        #expect(observedTask != nil)
        #expect(runtimeAsyncTask(from: taskRaw) != nil)
        if runtimeAsyncTask(from: taskRaw) != nil {
            #expect(kk_job_is_completed(taskRaw) == 1)
        }
        escaped = nil
        #expect(observedTask == nil)
    }

    @Test(arguments: [false, true])
    func settlingUnstartedLazyTaskReleasesItsCapturedScope(cancel: Bool) {
        var scope: RuntimeCoroutineScope? = RuntimeCoroutineScope()
        weak var observedTask: RuntimeAsyncTask?
        do {
            let task = RuntimeAsyncTask()
            scope!.adoptJob(task.completionJob)
            task.installLazyStartBody { [task, capturedScope = scope!] in
                _ = capturedScope
                task.complete(with: 0)
            }
            observedTask = task
            if cancel { task.cancel() }
            else { task.complete(with: 0) }
        }
        #expect(observedTask != nil)
        scope = nil
        #expect(observedTask == nil)
    }

    @Test(arguments: [false, true])
    func cancellationCheckPreservesTheOriginalException(ambientCheck: Bool) {
        let saved = RuntimeJobHandle.current
        let job = RuntimeJobHandle()
        job.markStarted()
        let cause = runtimeAllocateCancellationException(message: "original")
        _ = job.cancel(cause: cause)
        RuntimeJobHandle.current = job
        defer { RuntimeJobHandle.current = saved }
        let continuation = kk_coroutine_continuation_new(9_593)
        runtimeContinuationState(from: continuation)!.jobHandle = job
        var thrown = 0
        if ambientCheck { _ = kk_ensure_active(&thrown) }
        else { #expect(kk_coroutine_check_cancellation(continuation, &thrown) == 1) }
        #expect(thrown == cause)
        #expect(kk_job_get_cancellation_exception(job.identityHandle) == cause)
        #expect(cancellationBox(cause).cancellationJob == nil)
    }

    @Test(arguments: [
        (false, false, "ScopeCoroutine was cancelled"),
        (false, true, "SupervisorCoroutine was cancelled"),
        (true, false, "ScopeCoroutine was cancelled"),
        (true, true, "SupervisorCoroutine was cancelled"),
    ])
    func scopeFailureAndCapturedJobKeepTheSameRoot(
        testCase: (cleanupAfterCancellation: Bool, supervisor: Bool, expectedMessage: String)
    ) {
        let (cleanupAfterCancellation, supervisor, expectedMessage) = testCase
        let savedScope = RuntimeCoroutineScope.current
        let savedJob = RuntimeJobHandle.current
        let savedState = RuntimeContinuationState.current
        RuntimeCoroutineScope.current = nil
        RuntimeJobHandle.current = nil
        RuntimeContinuationState.current = nil
        defer {
            RuntimeCoroutineScope.current = savedScope
            RuntimeJobHandle.current = savedJob
            RuntimeContinuationState.current = savedState
        }
        let raw = supervisor ? kk_supervisor_scope_new() : kk_coroutine_scope_new()
        let job = runtimeCoroutineScope(from: raw)!.job!
        let first = runtimeAllocateThrowable(message: "first failure")
        let cleanup = runtimeAllocateThrowable(message: "cleanup failure")
        let expectedFailure: Int
        if cleanupAfterCancellation {
            _ = job.cancel(cause: runtimeAllocateCancellationException(message: "prior cancellation"))
            expectedFailure = cleanup
        } else {
            _ = kk_coroutine_scope_fail(raw, first)
            expectedFailure = first
        }
        _ = kk_coroutine_scope_fail(raw, cleanup)
        #expect(kk_coroutine_scope_wait(raw) == expectedFailure)
        let exception = kk_job_get_cancellation_exception(job.identityHandle)
        #expect(kk_is_cancellation_exception(exception) == 1)
        #expect(cancellationBox(exception).cause == expectedFailure)
        #expect(cancellationBox(exception).message == expectedMessage)
        #expect(cancellationBox(exception).cancellationJob === job)
    }

    @Test
    func parentFailureCancelsContinuationWithACancellationException() {
        let parent = RuntimeJobHandle()
        parent.markStarted()
        let delegate = kk_coroutine_continuation_new(9_594)
        runtimeContinuationState(from: delegate)!.jobHandle = parent
        let continuation = __kk_cancellable_continuation_new(delegate)
        let failure = runtimeAllocateThrowable(message: "parent failure")
        _ = parent.completeExceptionally(with: failure)
        var thrown = 0
        _ = __kk_cancellable_continuation_get_result(continuation, &thrown)
        #expect(kk_is_cancellation_exception(thrown) == 1)
        #expect(cancellationBox(thrown).cause == failure)
    }

    @Test
    func undeliveredSuccessObservesFailureBeforeProducerCloseNotification() {
        let parent = RuntimeJobHandle()
        parent.markStarted()
        let channel = RuntimeChannelHandle(capacity: 0)
        parent.producerChannel = runtimeRegisterObject(channel)
        let gate = ScopeFailurePublicationGate()
        let callback = unsafeBitCast(scopeFailureCloseGate as @convention(c)
            (Int, Int, UnsafeMutablePointer<Int>?) -> Int, to: Int.self)
        channel.addCloseHandler(fnPtr: callback, closureRaw: runtimeRegisterObject(gate))
        let delegate = kk_coroutine_continuation_new(9_595)
        runtimeContinuationState(from: delegate)!.jobHandle = parent
        let continuation = __kk_cancellable_continuation_new(delegate)
        var thrown = 0
        __kk_cancellable_continuation_resume(continuation, runtimeResultSuccess(42), 0, &thrown)
        let failure = runtimeAllocateThrowable(message: "producer failure")
        let finished = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            _ = parent.completeExceptionally(with: failure)
            finished.signal()
        }
        defer {
            gate.release.signal()
            #expect(finished.wait(timeout: .now() + .seconds(2)) == .success)
        }
        let entered = gate.entered.wait(timeout: .now() + .seconds(2)) == .success
        #expect(entered)
        guard entered else { return }
        #expect(parent.isFailedSnapshot())
        #expect(!parent.completedSnapshot())
        _ = __kk_cancellable_continuation_get_result(continuation, &thrown)
        #expect(kk_is_cancellation_exception(thrown) == 1)
        if kk_is_cancellation_exception(thrown) != 0 {
            #expect(cancellationBox(thrown).cause == failure)
        }
    }
}

@Suite(.runtimeIsolation(.all))
struct RuntimeCoroutineContextElementTests {
    @Test func fixedAndExtraMembershipPreservesOrderedElements() {
        let dispatcher = kk_dispatcher_named(0)
        let name = kk_coroutine_name_create(runtimeMakeStringRaw("membership"))
        let job = kk_job_new()
        let handler = RuntimeExceptionHandlerBox { _, _ in }
        let handlerRaw = runtimeRegisterExceptionHandler(handler)
        let extraKey = registerRuntimeObject(RuntimeIntBox(41))
        let extraValue = registerRuntimeObject(RuntimeIntBox(42))
        let extra = RuntimeContextElementPair(key: extraKey, element: extraValue)

        let context = RuntimeCoroutineContext(
            name: "membership", exceptionHandler: handler, jobHandleRaw: job,
            nameHandleRaw: name, dispatcherHandleRaw: dispatcher,
            extras: [(key: extraKey, element: extraValue), (key: extraKey, element: extraValue)],
            elementOrder: [.job, .extra(key: extraKey, element: extraValue), .name, .exceptionHandler,
                           .extra(key: extraKey, element: extraValue), .dispatcher]
        )
        let dispatcherPair = RuntimeContextElementPair(key: kk_continuation_interceptor_key(), element: dispatcher)
        let namePair = RuntimeContextElementPair(key: kk_coroutine_name_key(), element: name)
        let handlerPair = RuntimeContextElementPair(key: kk_exception_handler_key(), element: handlerRaw)
        let jobPair = RuntimeContextElementPair(key: kk_job_key(), element: job)
        #expect(context.memberElementPairs == Set([dispatcherPair, namePair, handlerPair, jobPair, extra]))
        #expect(context.orderedElements == [jobPair, extra, namePair, handlerPair, extra, dispatcherPair])
        #expect(RuntimeCoroutineContext().memberElementPairs.isEmpty)
    }

    @Test func plusAndMinusKeepSingleElementIdentity() {
        let dispatcher = kk_dispatcher_named(0)
        let name = kk_coroutine_name_create(runtimeMakeStringRaw("identity"))
        let merged = kk_context_plus(name, dispatcher)
        #expect(merged != name && merged != dispatcher)
        #expect(kk_context_get(merged, kk_coroutine_name_key()) == name)
        #expect(kk_context_get(merged, kk_continuation_interceptor_key()) == dispatcher)
        #expect(kk_context_minusKey(merged, kk_coroutine_name_key()) == dispatcher)
        #expect(kk_context_minusKey(merged, kk_continuation_interceptor_key()) == name)

        let alternate = kk_coroutine_name_create(runtimeMakeStringRaw("replaced"))
        #expect(kk_context_plus(name, alternate) == alternate)
        let empty = kk_context_minusKey(name, kk_coroutine_name_key())
        #expect(resolveToCoroutineContext(empty).orderedElements.isEmpty)
    }
}
