import Foundation
@testable import Runtime
import Testing

private func jobCompletionTestEntry(_ continuation: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    outThrown?.pointee = 0
    return kk_coroutine_state_exit(continuation, 73)
}

private final class JobHandlerEvents: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [Int] = []

    func append(_ value: Int) {
        lock.lock()
        values.append(value)
        lock.unlock()
    }

    func snapshot() -> [Int] {
        lock.lock()
        defer { lock.unlock() }
        return values
    }
}

@Suite(.runtimeIsolation(.gcOnly))
struct JobCompletionHandlerTests {
    @Test func normalCompletionPreservesOrderAndDisposal() {
        let job = RuntimeJobHandle()
        let events = JobHandlerEvents()
        job.markStarted()
        _ = job.addCompletionHandler(onCancelling: false) { cause in
            #expect(cause == runtimeNullSentinelInt)
            #expect(job.completedSnapshot())
            events.append(1)
        }
        let disposed = job.addCompletionHandler(onCancelling: false) { _ in events.append(2) }
        _ = job.addCompletionHandler(onCancelling: true) { _ in events.append(3) }
        job.removeCompletionHandler(id: disposed)
        job.removeCompletionHandler(id: disposed)
        #expect(job.complete(with: 42))
        #expect(!job.complete(with: 43))
        #expect(events.snapshot() == [1, 3])
    }

    @Test func cancellationHandlersRunBeforeTerminalHandlersAndLateRegistrationHonorsFlags() {
        let job = RuntimeJobHandle()
        let events = JobHandlerEvents()
        let cause = runtimeAllocateCancellationException(message: "cancelled")
        job.markStarted()
        _ = job.addCompletionHandler(onCancelling: false) { value in
            #expect(value == cause)
            events.append(4)
        }
        _ = job.addCompletionHandler(onCancelling: true) { value in
            #expect(value == cause)
            events.append(1)
        }
        #expect(job.cancel(cause: cause))
        #expect(events.snapshot() == [1])
        #expect(job.addCompletionHandler(onCancelling: true) { _ in events.append(2) } == 0)
        #expect(job.addCompletionHandler(onCancelling: true, invokeImmediately: false) { _ in
            events.append(99)
        } == 0)
        let terminal = job.addCompletionHandler(onCancelling: false, invokeImmediately: false) { _ in
            events.append(5)
        }
        #expect(terminal != 0)
        #expect(events.snapshot() == [1, 2])
        #expect(job.complete(with: 0))
        #expect(events.snapshot() == [1, 2, 4, 5])
    }

    @Test func exceptionalCompletionAndTerminalRegistrationDeliverTheFailureOnce() {
        let job = RuntimeJobHandle()
        let events = JobHandlerEvents()
        let failure = runtimeAllocateThrowable(message: "failed")
        job.markStarted()
        _ = job.addCompletionHandler(onCancelling: true) { events.append($0) }
        #expect(job.completeExceptionally(with: failure))
        #expect(job.addCompletionHandler(onCancelling: false) { events.append($0) } == 0)
        #expect(job.addCompletionHandler(onCancelling: false, invokeImmediately: false) {
            events.append($0)
        } == 0)
        #expect(events.snapshot() == [failure, failure])
    }

    @Test func hierarchyBridgesExcludeCompletedChildrenAndDetachTheirParent() throws {
        let parent = RuntimeJobHandle()
        let first = RuntimeJobHandle()
        let second = RuntimeJobHandle()
        let parentRaw = runtimeRegisterObject(parent)
        let firstRaw = runtimeRegisterObject(first)
        let secondRaw = runtimeRegisterObject(second)
        parent.markStarted()
        first.markStarted()
        second.markStarted()
        parent.registerChild(firstRaw)
        parent.registerChild(secondRaw)
        #expect(__kk_job_parent(firstRaw) == parentRaw)
        #expect(__kk_job_parent(secondRaw) == parentRaw)
        #expect(__kk_job_parent(parentRaw) == runtimeNullSentinelInt)
        let listRaw = __kk_job_children(parentRaw)
        let list = try #require(runtimeListBox(from: listRaw))
        #expect(list.elements == [firstRaw, secondRaw])
        #expect(first.complete(with: 0))
        #expect(parent.childrenSnapshot() == [secondRaw])
        #expect(__kk_job_parent(firstRaw) == runtimeNullSentinelInt)
        #expect(parent.isActiveSnapshot())
        #expect(__kk_job_parent(0) == runtimeNullSentinelInt)
        #expect(try #require(runtimeListBox(from: __kk_job_children(0))).elements.isEmpty)
    }

    @Test func contextScopeLaunchAttachesToItsContextJob() {
        let parentRaw = kk_job_new()
        let scopeRaw = kk_coroutine_scope_new_with_context(parentRaw)
        let scope = runtimeCoroutineScope(from: scopeRaw)
        #expect(scope?.job === runtimeJobHandle(from: parentRaw))
    }

    @Test func launchedBodyRestoresAmbientScopeAndJob() throws {
        let previousJob = RuntimeJobHandle.current
        let previousScope = RuntimeCoroutineScope.current
        defer {
            RuntimeJobHandle.current = previousJob
            RuntimeCoroutineScope.current = previousScope
        }
        let parent = RuntimeJobHandle()
        parent.markStarted()
        let parentScope = RuntimeCoroutineScope()
        RuntimeJobHandle.current = parent
        RuntimeCoroutineScope.current = parentScope

        let child = RuntimeJobHandle()
        let childScope = RuntimeCoroutineScope()
        let continuation = kk_coroutine_continuation_new(9103)
        let state = try #require(runtimeContinuationState(from: continuation))
        state.jobHandle = child
        state.scope = childScope
        let events = JobHandlerEvents()
        let entry = unsafeBitCast(
            jobCompletionTestEntry as @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int,
            to: Int.self
        )
        runtimeStartLaunchedBody(
            entryPointRaw: entry,
            continuation: continuation,
            scope: childScope,
            job: child
        ) { result, thrown in
            #expect(RuntimeJobHandle.current === child)
            #expect(RuntimeCoroutineScope.current === childScope)
            #expect(thrown == 0)
            events.append(result)
            _ = child.complete(with: result)
        }
        #expect(events.snapshot() == [73])
        #expect(RuntimeJobHandle.current === parent)
        #expect(RuntimeCoroutineScope.current === parentScope)
        #expect(parent.isActiveSnapshot())
    }

    @Test func deferredCompletionAndCancellationParticipateInJobCallbacksAndHierarchy() {
        let parent = RuntimeJobHandle()
        let task = RuntimeAsyncTask()
        let taskRaw = runtimeRegisterObject(task)
        let parentRaw = runtimeRegisterObject(parent)
        let events = JobHandlerEvents()
        parent.registerChild(taskRaw)
        _ = task.completionJob.addCompletionHandler(onCancelling: false) { events.append($0) }
        #expect(__kk_job_parent(taskRaw) == parentRaw)
        #expect(parent.childrenSnapshot() == [taskRaw])
        task.complete(with: 42)
        #expect(events.snapshot() == [runtimeNullSentinelInt])
        #expect(__kk_job_parent(taskRaw) == runtimeNullSentinelInt)
        #expect(parent.childrenSnapshot().isEmpty)

        let cancelled = RuntimeAsyncTask()
        let cause = runtimeAllocateCancellationException(message: "cancelled")
        _ = cancelled.completionJob.addCompletionHandler(onCancelling: true) { events.append($0) }
        cancelled.cancel(cause: cause)
        cancelled.cancel()
        #expect(events.snapshot() == [runtimeNullSentinelInt, cause])
    }
}

private final class JobStartCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    func increment() {
        lock.lock()
        value += 1
        lock.unlock()
    }

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}

@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeJobStartTests {
    @Test
    func lazyJobPublishesActiveStateAndStartsOnce() {
        let job = RuntimeJobHandle()
        let handle = runtimeRegisterObject(job)
        let calls = JobStartCounter()
        job.installLazyStartBody {
            #expect(job.isActiveSnapshot())
            calls.increment()
        }
        #expect(kk_job_is_active(handle) == 0)
        #expect(kk_job_start(handle) == 1)
        #expect(kk_job_is_active(handle) == 1)
        #expect(kk_job_start(handle) == 0)
        #expect(calls.count == 1)
        job.markStarted()
        #expect(job.complete(with: 42))
        #expect(kk_job_start(handle) == 0)
    }

    @Test
    func lazyDeferredPublishesActiveStateBeforeDispatch() {
        let task = RuntimeAsyncTask()
        let handle = runtimeRegisterObject(task)
        let calls = JobStartCounter()
        task.installLazyStartBody {
            #expect(task.isActiveSnapshot())
            #expect(task.completionJob.isActiveSnapshot())
            calls.increment()
        }
        #expect(kk_job_is_active(handle) == 0)
        #expect(kk_job_start(handle) == 1)
        #expect(kk_job_is_active(handle) == 1)
        #expect(kk_job_start(handle) == 0)
        #expect(calls.count == 1)
        task.markStarted()
        task.complete(with: 42)
        #expect(kk_job_start(handle) == 0)
        #expect(kk_kxmini_async_await(handle, 0) == 42)
    }

    @Test(arguments: [false, true])
    func cancelledLazyHandlesNeverStart(deferred: Bool) {
        let calls = JobStartCounter()
        let handle: Int
        if deferred {
            let task = RuntimeAsyncTask()
            task.installLazyStartBody { calls.increment() }
            handle = runtimeRegisterObject(task)
        } else {
            let job = RuntimeJobHandle()
            job.installLazyStartBody { calls.increment() }
            handle = runtimeRegisterObject(job)
        }
        _ = kk_job_cancel(handle)
        #expect(kk_job_start(handle) == 0)
        #expect(kk_job_start(handle) == 0)
        #expect(calls.count == 0)
        #expect(kk_job_is_cancelled(handle) == 1)
        #expect(kk_job_is_completed(handle) == 1)
    }

    @Test
    func explicitDeferredStartDoesNotEnterTheBodyBeforeDispatch() {
        let task = RuntimeAsyncTask()
        let handle = runtimeRegisterObject(task)
        task.installLazyStartBody {}
        #expect(kk_job_start(handle) == 1)
        #expect(kk_job_is_active(handle) == 1)
        task.cancel()
        #expect(kk_job_is_completed(handle) == 1)
        #expect(kk_job_is_cancelled(handle) == 1)
        #expect(kk_job_start(handle) == 0)
    }

    @Test(arguments: [false, true])
    func completedLazyHandlesNeverStart(deferred: Bool) {
        let calls = JobStartCounter()
        let handle: Int
        if deferred {
            let task = RuntimeAsyncTask()
            task.installLazyStartBody { calls.increment() }
            task.complete(with: 42)
            handle = runtimeRegisterObject(task)
        } else {
            let job = RuntimeJobHandle()
            job.installLazyStartBody { calls.increment() }
            #expect(job.complete(with: 42))
            handle = runtimeRegisterObject(job)
        }
        #expect(kk_job_start(handle) == 0)
        #expect(calls.count == 0)
    }

    @Test(arguments: [false, true])
    func concurrentStartsClaimLazyBodyExactlyOnce(deferred: Bool) {
        let calls = JobStartCounter()
        let successes = JobStartCounter()
        let handle: Int
        if deferred {
            let task = RuntimeAsyncTask()
            task.installLazyStartBody { calls.increment() }
            handle = runtimeRegisterObject(task)
        } else {
            let job = RuntimeJobHandle()
            job.installLazyStartBody { calls.increment() }
            handle = runtimeRegisterObject(job)
        }
        DispatchQueue.concurrentPerform(iterations: 32) { _ in
            if kk_job_start(handle) == 1 { successes.increment() }
        }
        #expect(successes.count == 1)
        #expect(calls.count == 1)
        #expect(kk_job_is_active(handle) == 1)
        _ = kk_job_cancel(handle)
    }

    @Test
    func eagerBodylessAndNonCancellableJobsDoNotStartAgain() {
        let job = kk_job_new()
        #expect(kk_job_start(job) == 0)
        let wrapper = runtimeRegisterObject(RuntimeObjectBox(length: 0, classID: 1))
        _ = __kk_job_bind_wrapper(wrapper, job, runtimeNullSentinelInt)
        #expect(kk_job_start(wrapper) == 0)
        #expect(kk_job_is_active(wrapper) == 1)
        _ = kk_job_complete_unit(wrapper)
        #expect(kk_job_start(wrapper) == 0)
        #expect(kk_job_start(kk_non_cancellable_instance()) == 0)
        let task = RuntimeAsyncTask()
        task.markStarted()
        let handle = runtimeRegisterObject(task)
        #expect(kk_job_start(handle) == 0)
        task.complete(with: 0)
        #expect(kk_job_start(handle) == 0)
    }
}

@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeCompletableCoroutinesTests {
    private func makeWrapper(parent: Int = runtimeNullSentinelInt) -> Int {
        let wrapper = runtimeRegisterObject(RuntimeObjectBox(length: 0, classID: 1))
        _ = __kk_job_bind_wrapper(wrapper, kk_job_new(), parent)
        return wrapper
    }

    @Test
    func hierarchyQueriesPreserveSourceWrapperIdentity() throws {
        let parent = makeWrapper()
        let child = makeWrapper(parent: parent)
        #expect(__kk_job_parent(child) == parent)
        let children = try #require(runtimeListBox(from: __kk_job_children(parent)))
        #expect(children.elements == [child])
        #expect(kk_job_complete(child, kk_box_unit(0)) == 1)
        #expect(__kk_job_parent(child) == runtimeNullSentinelInt)
        #expect(try #require(runtimeListBox(from: __kk_job_children(parent))).elements.isEmpty)
    }

    @Test
    func completionQueriesRejectIncompleteAndPreserveResults() {
        let wrapper = makeWrapper()
        var thrown = 0
        #expect(__kk_deferred_get_completed(wrapper, &thrown) == 0)
        #expect(thrown != 0)
        #expect(__kk_deferred_completion_exception(wrapper, &thrown) == runtimeNullSentinelInt)
        #expect(thrown != 0)
        #expect(kk_job_complete(wrapper, 42) == 1)
        #expect(kk_job_complete(wrapper, 99) == 0)
        #expect(__kk_deferred_get_completed(wrapper, &thrown) == 42)
        #expect(thrown == 0)
        #expect(kk_job_is_cancelled(wrapper) == 0)
        #expect(__kk_deferred_completion_exception(wrapper, &thrown) == runtimeNullSentinelInt)
        #expect(kk_job_is_completed(wrapper) == 1)
        #expect(kk_job_is_active(wrapper) == 0)
    }

    @Test
    func suspendedAwaitPropagatesExceptionalCompletion() throws {
        let wrapper = makeWrapper()
        let continuation = kk_coroutine_continuation_new(9310)
        defer { _ = kk_coroutine_state_exit(continuation, 0) }
        let state = try #require(runtimeContinuationState(from: continuation))
        #expect(kk_kxmini_async_await(wrapper, continuation) == Int(bitPattern: kk_coroutine_suspended()))
        let failure = runtimeAllocateIllegalStateException(message: "failed")
        #expect(kk_job_complete_exceptionally(wrapper, failure) == 1)
        #expect(state.thrownException == failure)
        #expect(kk_job_is_cancelled(wrapper) == 1)
        var thrown = 0
        #expect(__kk_deferred_get_completed(wrapper, &thrown) == 0)
        #expect(thrown == failure)
        #expect(__kk_deferred_completion_exception(wrapper, &thrown) == failure)
        #expect(thrown == 0)
        let completedContinuation = kk_coroutine_continuation_new(9311)
        defer { _ = kk_coroutine_state_exit(completedContinuation, 0) }
        let completedState = try #require(runtimeContinuationState(from: completedContinuation))
        #expect(kk_kxmini_async_await(wrapper, completedContinuation) == Int(bitPattern: kk_coroutine_suspended()))
        #expect(completedState.thrownException == failure)
    }

    @Test
    func parentCancellationCompletesBodylessChildrenImmediately() {
        let parent = makeWrapper()
        let child = makeWrapper(parent: parent)
        _ = kk_job_cancel(parent)
        #expect(kk_job_is_cancelled(child) == 1)
        #expect(kk_job_is_completed(child) == 1)
        #expect(kk_job_complete(child, 42) == 0)
        let lateChild = makeWrapper(parent: parent)
        #expect(kk_job_is_cancelled(lateChild) == 1)
        #expect(kk_job_is_completed(lateChild) == 1)
    }

    @Test
    func childFailuresCancelOrdinaryButNotSupervisorParents() {
        let failure = runtimeAllocateIllegalStateException(message: "failure")
        let parent = makeWrapper()
        let child = makeWrapper(parent: parent)
        _ = kk_job_complete_exceptionally(child, failure)
        #expect(kk_job_is_cancelled(parent) == 1)
        let supervisor = kk_supervisor_job_new()
        let supervisedChild = makeWrapper(parent: supervisor)
        _ = kk_job_complete_exceptionally(supervisedChild, failure)
        #expect(kk_job_is_active(supervisor) == 1)
        let cancellationParent = makeWrapper()
        let cancellationChild = makeWrapper(parent: cancellationParent)
        _ = kk_job_complete_exceptionally(cancellationChild, runtimeAllocateCancellationException())
        #expect(kk_job_is_active(cancellationParent) == 1)
    }

    @Test
    func completionQueriesAlsoSupportLegacyAsyncHandles() {
        let task = RuntimeAsyncTask()
        let handle = runtimeRegisterObject(task)
        task.complete(with: 17)
        var thrown = 0
        #expect(__kk_deferred_get_completed(handle, &thrown) == 17)
        #expect(thrown == 0)
        task.cancel()
        #expect(__kk_deferred_get_completed(handle, &thrown) == 17)
        #expect(thrown == 0)
        #expect(__kk_deferred_completion_exception(handle, &thrown) == runtimeNullSentinelInt)
        let failedTask = RuntimeAsyncTask()
        let failedHandle = runtimeRegisterObject(failedTask)
        let failure = runtimeAllocateIllegalStateException(message: "async failed")
        failedTask.completeExceptionally(with: failure)
        #expect(__kk_deferred_get_completed(failedHandle, &thrown) == 0)
        #expect(thrown == failure)
        #expect(__kk_deferred_completion_exception(failedHandle, &thrown) == failure)
        #expect(thrown == 0)
        let cancelledTask = RuntimeAsyncTask()
        let cancelledHandle = runtimeRegisterObject(cancelledTask)
        cancelledTask.cancel()
        #expect(__kk_deferred_get_completed(cancelledHandle, &thrown) == 0)
        #expect(thrown != 0)
        let cancellation = thrown
        #expect(__kk_deferred_completion_exception(cancelledHandle, &thrown) == cancellation)
        #expect(thrown == 0)
    }
}

@Suite(.runtimeIsolation(.all))
struct RuntimeNominalJobDispatcherTypeTests {
    @Test
    func legacyJobAndDispatcherValuesKeepTheirDistinctNominalAncestry() {
        func token(_ name: String) -> Int {
            runtimeNominalTypeToken(runtimeStableNominalTypeID(fqName: name))
        }
        let jobToken = token("kotlinx.coroutines.Job")
        let dispatcherToken = token("kotlinx.coroutines.CoroutineDispatcher")
        let mainToken = token("kotlinx.coroutines.MainCoroutineDispatcher")
        let elementToken = token("kotlin.coroutines.CoroutineContext.Element")
        let interceptorToken = token("kotlin.coroutines.ContinuationInterceptor")
        let contextToken = token("kotlin.coroutines.CoroutineContext")

        let string = registerRuntimeObject(RuntimeStringBox("nominal"))
        #expect(kk_op_is(string, token("kotlin.String")) == 1)
        #expect(kk_op_is(string, jobToken) == 0)
        for job in [kk_job_new(), kk_supervisor_job_new()] {
            defer { _ = kk_job_cancel(job) }
            #expect(kk_op_is(job, jobToken) == 1)
            #expect(kk_op_is(job, elementToken) == 1)
            #expect(kk_op_is(job, contextToken) == 1)
            #expect(kk_op_is(job, dispatcherToken) == 0)
        }
        for (tag, isMain) in [(kk_dispatcher_default(), false), (kk_dispatcher_io(), false),
            (RuntimeDispatcherTag.mainDispatcher, true), (RuntimeDispatcherTag.mainImmediateDispatcher, true)] {
            #expect(kk_op_is(tag, dispatcherToken) == 1)
            #expect(kk_op_is(tag, mainToken) == (isMain ? 1 : 0))
            #expect(kk_op_is(tag, elementToken) == 1)
            #expect(kk_op_is(tag, interceptorToken) == 1)
            #expect(kk_op_is(tag, contextToken) == 1)
            #expect(kk_op_is(tag, jobToken) == 0)
        }
    }
}

private let throwingJobCallback: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { failure, _, outThrown in
    outThrown?.pointee = failure
    return 0
}

private let throwingJobCallbackRaw = unsafeBitCast(throwingJobCallback, to: Int.self)

extension JobCompletionHandlerTests {
    @Test(arguments: ["unit", "value", "failure", "cancel", "cause"])
    func handlerFailuresAreSeparateFromCompletion(operation: String) throws {
        // Job() binds a bodyless source wrapper. A raw started coroutine
        // instead remains cancelling until its running body finishes.
        let raw = runtimeRegisterObject(RuntimeObjectBox(length: 0, classID: 1))
        _ = __kk_job_bind_wrapper(raw, kk_job_new(), runtimeNullSentinelInt)
        let job = try #require(runtimeJobHandle(from: raw))
        let first = runtimeAllocateIllegalStateException(message: "first")
        let second = runtimeAllocateIllegalArgumentException(message: "second")
        let cancel = runtimeAllocateCancellationException(message: "cancelled")
        let original = runtimeAllocateIllegalStateException(message: "original")
        let roots = [raw, first, second, cancel, original].map(RuntimeGCRootedValue.init)
        defer { withExtendedLifetime(roots) {} }
        let events = JobHandlerEvents()
        var error = 0
        _ = __kk_job_invoke_on_completion_checked(raw, 0, 1, throwingJobCallbackRaw, first, &error)
        _ = job.addCompletionHandler(onCancelling: false) { cause in
            #expect(job.completedSnapshot())
            events.append(cause)
        }
        // A callback registered through the old ABI participates in the same batch.
        _ = __kk_job_invoke_on_completion(raw, 0, 1, throwingJobCallbackRaw, second)
        #expect(error == 0)
        switch operation {
        case "unit": #expect(__kk_job_complete_unit_checked(raw, &error) == 1)
        case "value": #expect(__kk_job_complete_checked(raw, 42, &error) == 1)
        case "failure": #expect(__kk_job_complete_exceptionally_checked(raw, original, &error) == 1)
        case "cancel": _ = __kk_job_cancel_checked(raw, &error)
        default: _ = __kk_job_cancel_with_cause_checked(raw, cancel, &error)
        }
        let wrapper = try #require(runtimeThrowableBox(from: error))
        #expect(wrapper.exceptionFQName == "kotlinx.coroutines.CompletionHandlerException")
        #expect(wrapper.cause == first)
        #expect(wrapper.suppressed == [second])
        let observed = events.snapshot()
        #expect(observed.count == 1)
        switch operation {
        case "failure": #expect(observed == [original])
        case "cause": #expect(observed == [cancel])
        case "cancel": #expect(observed.first.map { kk_is_cancellation_exception($0) } == 1)
        default: #expect(observed == [runtimeNullSentinelInt])
        }
        var late = 0
        #expect(__kk_job_invoke_on_completion_checked(raw, 0, 0, throwingJobCallbackRaw, second, &late) == 0)
        #expect(late == 0)
        #expect(__kk_job_invoke_on_completion_checked(raw, 0, 1, throwingJobCallbackRaw, second, &late) == 0)
        #expect(late == second)
    }

    @Test func activeCancellationReportsOnlyTheCurrentPhase() throws {
        let reports = JobHandlerEvents()
        let context = RuntimeCoroutineContext(exceptionHandler: RuntimeExceptionHandlerBox { _, exception in
            reports.append(exception)
        })
        let job = RuntimeJobHandle(completionContext: context)
        job.markStarted()
        let raw = runtimeRegisterObject(job)
        let first = runtimeAllocateIllegalStateException(message: "cancelling")
        let last = runtimeAllocateIllegalArgumentException(message: "completed")
        let cancel = runtimeAllocateCancellationException(message: "cancelled")
        let roots = [raw, first, last, cancel].map(RuntimeGCRootedValue.init)
        defer { withExtendedLifetime(roots) {} }
        var error = first
        _ = __kk_job_invoke_on_completion_checked(raw, 1, 1, throwingJobCallbackRaw, first, &error)
        #expect(error == 0)
        _ = __kk_job_invoke_on_completion_checked(raw, 0, 1, throwingJobCallbackRaw, last, &error)
        _ = __kk_job_cancel_with_cause_checked(raw, cancel, &error)
        #expect(error == 0)
        #expect(!job.completedSnapshot())
        #expect(reports.snapshot().compactMap { runtimeThrowableBox(from: $0)?.cause } == [first])
        #expect(job.complete(with: 0))
        #expect(reports.snapshot().compactMap { runtimeThrowableBox(from: $0)?.cause } == [first, last])
        #expect(job.cancellationCauseSnapshot() == cancel)
    }

    @Test func completionJobReportsFailuresToItsOwnCoroutineHandler() throws {
        let reports = JobHandlerEvents()
        let context = RuntimeCoroutineContext(exceptionHandler: RuntimeExceptionHandlerBox { _, exception in
            reports.append(exception)
        })
        let task = RuntimeAsyncTask(context: context)
        let job = task.completionJob
        let failure = runtimeAllocateIllegalStateException(message: "callback")
        let raw = runtimeRegisterObject(job)
        var thrown = 0
        _ = __kk_job_invoke_on_completion_checked(raw, 0, 1, throwingJobCallbackRaw, failure, &thrown)
        #expect(job.complete(with: 42, outThrown: &thrown))
        #expect(thrown == 0)
        #expect(job.join() == 42)
        let errors = reports.snapshot()
        try #require(errors.count == 1)
        let wrapper = try #require(runtimeThrowableBox(from: errors[0]))
        #expect(wrapper.cause == failure)
        #expect(wrapper.suppressed.isEmpty)
    }
}
