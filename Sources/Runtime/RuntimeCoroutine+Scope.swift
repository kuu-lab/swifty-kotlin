import Dispatch
import Foundation

private let runtimeCoroutineScopeInterfaceTypeID = runtimeStableNominalTypeID(
    fqName: "kotlinx.coroutines.CoroutineScope"
)

final class RuntimeCoroutineScope: @unchecked Sendable {
    private let lock = NSLock()
    private var children: [Int] = []
    private var firstChildFailure = 0
    private(set) var isCancelled = false
    private(set) var cancellationMessage: String = "CancellationException"
    private(set) var cancellationCause: Int = 0
    let isSupervisor: Bool
    let context: RuntimeCoroutineContext
    var blockingScheduler: RuntimeBlockingScheduler?
    private(set) var job: RuntimeJobHandle?
    // Task-backed Jobs use the task pointer as their source identity. An
    // escaped receiver must keep that object alive after its parent joins it.
    private var adoptedTaskIdentity: RuntimeAsyncTask?
    fileprivate var parent: RuntimeCoroutineScope?
    fileprivate var enclosingJob: RuntimeJobHandle?
    var name: String?

    private var testSchedulerHandle = 0

    func schedulerForTest() -> Int {
        lock.lock()
        defer { lock.unlock() }
        if testSchedulerHandle == 0 {
            testSchedulerHandle = runtimeRegisterObject(RuntimeTestScheduler())
        }
        return testSchedulerHandle
    }

    func testSchedulerIfPresent() -> RuntimeTestScheduler? {
        lock.lock()
        let handle = testSchedulerHandle
        let parentScope = parent
        lock.unlock()
        if handle != 0,
           let scheduler = resolveLiveRuntimeHandle(handle, as: RuntimeTestScheduler.self)
        {
            return scheduler
        }
        return parentScope?.testSchedulerIfPresent()
    }

    private static let taskScopeLock = NSLock()
    // Protected by taskScopeLock — all accesses go through installScope/removeScope/scopeForTask.
    nonisolated(unsafe) private static var taskScopeMap: [RuntimeTaskKey: RuntimeCoroutineScope] = [:]

    static func installScope(_ scope: RuntimeCoroutineScope?, forTask key: RuntimeTaskKey) {
        taskScopeLock.lock()
        if let scope {
            taskScopeMap[key] = scope
        } else {
            taskScopeMap.removeValue(forKey: key)
        }
        taskScopeLock.unlock()
    }

    static func removeScope(forTask key: RuntimeTaskKey) {
        taskScopeLock.lock()
        taskScopeMap.removeValue(forKey: key)
        taskScopeLock.unlock()
    }

    static func scopeForTask(_ key: RuntimeTaskKey) -> RuntimeCoroutineScope? {
        taskScopeLock.lock()
        defer { taskScopeLock.unlock() }
        return taskScopeMap[key]
    }

    static var current: RuntimeCoroutineScope? {
        get {
            let key = RuntimeCoroutineScopeTaskKey.currentTaskKey
            return scopeForTask(key)
        }
        set {
            let key = RuntimeCoroutineScopeTaskKey.currentTaskKey
            installScope(newValue, forTask: key)
        }
    }

    init(isSupervisor: Bool = false, context: RuntimeCoroutineContext = RuntimeCoroutineContext()) {
        self.isSupervisor = isSupervisor
        self.context = context
        self.name = context.name
        RuntimeLiveHandles.register(self)
        // The scope handle doubles as the Kotlin-visible `CoroutineScope`
        // value: `this` inside coroutine builder lambdas and the receiver of
        // implicit CoroutineScope calls are both this raw pointer. Tag it with
        // the interface's nominal type ID so `is`/`as`/`as?` checks against
        // CoroutineScope succeed. Member calls keep dispatching through the
        // external kk_coroutine_scope_* bridges, which already accept the raw
        // handle, so no vtable/itable registration is needed for them.
        runtimeRegisterObjectType(
            rawValue: Int(bitPattern: Unmanaged.passUnretained(self).toOpaque()),
            classID: runtimeCoroutineScopeInterfaceTypeID
        )
    }

    deinit {
        RuntimeLiveHandles.unregister(self)
    }

    @discardableResult
    func installJob(defaultCancellationMessage: String = "CancellationException") -> RuntimeJobHandle {
        let scopeJob = RuntimeJobHandle(defaultCancellationMessage: defaultCancellationMessage)
        scopeJob.debugName = isSupervisor ? "SupervisorCoroutine" : "ScopeCoroutine"
        scopeJob.propagatesFailureToParent = false
        scopeJob.isSupervisorMarker = isSupervisor
        scopeJob.markStarted()
        job = scopeJob
        installJobCancellationLink(scopeJob)
        let scopeJobRaw = runtimeRegisterObject(scopeJob)
        RuntimeJobHandle.current?.registerChild(scopeJobRaw)
        return scopeJob
    }

    func adoptJob(_ existing: RuntimeJobHandle) {
        job = existing
        adoptedTaskIdentity = runtimeAsyncTask(from: existing.identityHandle)
        installJobCancellationLink(existing)
    }

    /// When the scope's job starts cancelling (e.g. via its parent), tear down
    /// the scope — `cancel()` then cancels every registered child and re-enters
    /// `job.cancel()`, which is a no-op by then. The job side references the
    /// scope weakly: the job is registered for the process lifetime while the
    /// scope can be released at `kk_coroutine_scope_wait`.
    ///
    /// Completion handlers run on EVERY terminal transition — including the
    /// normal `complete()` `kk_coroutine_scope_wait` performs when the scope
    /// finishes — so only a job that is actually cancelling (or was cancelled
    /// before it started) may tear the scope down; a normal completion must
    /// not cancel the scope's children.
    private func installJobCancellationLink(_ scopeJob: RuntimeJobHandle) {
        scopeJob.addChildFailureObserver { [weak self] exception in
            self?.recordChildFailure(exception)
        }
        _ = scopeJob.addCompletionHandler(onCancelling: true) { [weak self, weak scopeJob] cause in
            guard scopeJob?.cancellationSnapshot() == true else { return }
            self?.recordChildFailure(cause)
            self?.cancel(cause: cause)
        }
    }

    func childFailureSnapshot() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return firstChildFailure
    }

    func recordBodyFailure(_ exception: Int) {
        guard exception != 0, exception != runtimeNullSentinelInt,
              kk_is_cancellation_exception(exception) == 0 else { return }
        lock.lock()
        if firstChildFailure == 0 { firstChildFailure = exception }
        lock.unlock()
    }

    private func recordChildFailure(_ exception: Int) {
        guard !isSupervisor, exception != 0, exception != runtimeNullSentinelInt,
              kk_is_cancellation_exception(exception) == 0 else { return }
        lock.lock()
        if firstChildFailure == 0 { firstChildFailure = exception }
        lock.unlock()
    }

    private func cancel(cause: Int) {
        cancel(message: "CancellationException", cause: cause)
    }

    func registerChild(_ handle: Int) {
        let childJob = runtimeJobHandle(from: handle) ?? runtimeAsyncTask(from: handle)?.completionJob
        if let job {
            job.registerChild(handle)
        } else {
            _ = childJob?.addCompletionHandler(onCancelling: false) { [weak self] cause in
                guard let self, !self.isSupervisor, cause != 0, cause != runtimeNullSentinelInt,
                      kk_is_cancellation_exception(cause) == 0 else { return }
                self.recordChildFailure(cause)
                self.cancel(cause: cause)
            }
        }
        // Take an additional retain so the scope keeps the child alive
        // even if user code calls takeRetainedValue (e.g. kk_kxmini_async_await)
        if let ptr = UnsafeMutableRawPointer(bitPattern: handle) {
            _ = Unmanaged<AnyObject>.fromOpaque(ptr).retain()
        }
        lock.lock()
        children.append(handle)
        let cancelled = isCancelled
        let cause = cancellationCause
        lock.unlock()
        if cancelled {
            runtimeCancelChild(handle, cause: cause)
        }
    }

    func cancel() {
        lock.lock()
        if isCancelled {
            lock.unlock()
            return
        }
        isCancelled = true
        let currentChildren = children
        let scopeJob = job
        let message = cancellationMessage
        let cause = cancellationCause
        lock.unlock()
        scopeJob?.cancel(message: message, cause: cause)
        for child in currentChildren {
            runtimeCancelChild(child, cause: cause)
        }
    }

    func cancel(message: String, cause: Int) {
        lock.lock()
        if isCancelled {
            lock.unlock()
            return
        }
        cancellationMessage = message
        cancellationCause = cause
        isCancelled = true
        let currentChildren = children
        let scopeJob = job
        lock.unlock()
        scopeJob?.cancel(message: message, cause: cause)
        for child in currentChildren {
            runtimeCancelChild(child, cause: cause)
        }
    }

    /// kotlinx `Job.isActive` covers every non-terminal state including
    /// `Cancelling`, so `!completedSnapshot()` — not `isActiveSnapshot()` —
    /// is the matching filter.
    func activeChildDescriptions() -> [String] {
        lock.lock()
        let snapshot = children
        lock.unlock()
        return snapshot.compactMap { handle in
            let childJob = runtimeJobHandle(from: handle)
                ?? runtimeAsyncTask(from: handle)?.completionJob
            guard let childJob, !childJob.completedSnapshot() else {
                return nil
            }
            return runtimeJobDebugString(childJob)
        }
    }

    func waitForChildren(releaseOriginalHandles: Bool = true) -> Int {
        var firstFailure = 0
        var cancelledRemainingChildren = false
        while true {
            lock.lock()
            let currentChildren = children
            let recordedFailure = firstChildFailure
            lock.unlock()
            if recordedFailure != 0 { firstFailure = recordedFailure }
            if currentChildren.isEmpty {
                return firstFailure
            }
            for (index, child) in currentChildren.enumerated() {
                let childResult = runtimeJoinChild(child)
                let observedFailure = childFailureSnapshot()
                if observedFailure != 0 { firstFailure = observedFailure }
                // Cancelling one child Job is not a failure of its parent
                // scope. Parent-scope cancellation is tracked separately by
                // `isCancelled`; either way, a child's terminal
                // CancellationException must not escape from the scope join.
                let shouldIgnoreChildCancellation = runtimeCoroutineIsCancellationResult(childResult)
                if !isSupervisor, firstFailure == 0,
                   runtimeCoroutineIsThrowableResult(childResult),
                   !shouldIgnoreChildCancellation
                {
                    recordChildFailure(childResult)
                    firstFailure = childFailureSnapshot()
                    if !isSupervisor, !cancelledRemainingChildren {
                        cancelledRemainingChildren = true
                        cancel()
                        for remainingChild in currentChildren.dropFirst(index + 1) {
                            runtimeCancelChild(remainingChild)
                        }
                    }
                }
            }
            lock.lock()
            children.removeFirst(currentChildren.count)
            lock.unlock()
            for child in currentChildren {
                if let ptr = UnsafeMutableRawPointer(bitPattern: child) {
                    let consumed: Bool
                    let obj = Unmanaged<AnyObject>.fromOpaque(ptr).takeUnretainedValue()
                    switch RuntimeJobOrTask(obj) {
                    case .job(let job):
                        consumed = job.consumedByUserCodeSnapshot()
                    case .task(let task):
                        consumed = task.consumedByUserCodeSnapshot()
                    case .other:
                        consumed = false
                    }
                    Unmanaged<AnyObject>.fromOpaque(ptr).release()
                    if !consumed, releaseOriginalHandles {
                        Unmanaged<AnyObject>.fromOpaque(ptr).release()
                        runtimeStorage.withGCLock { state in
                            let key = UInt(bitPattern: ptr)
                            state.objectPointers.remove(key)
                            state.retainedObjectHeapFields.removeValue(forKey: key)
                        }
                    }
                }
            }
        }
    }
}

private func runtimeCoroutineIsThrowableResult(_ result: Int) -> Bool {
    guard let pointer = UnsafeMutableRawPointer(bitPattern: result) else {
        return false
    }
    // Only attempt the dynamic cast if the pointer is a known runtime object.
    // Raw integer results (e.g. 3 from `async { 1 + 2 }`) are not valid
    // object pointers and would crash swift_retain inside tryCast.
    let isRegistered = runtimeStorage.withGCLock { state in
        state.objectPointers.contains(UInt(bitPattern: pointer))
    }
    guard isRegistered else {
        return false
    }
    return tryCast(pointer, to: RuntimeThrowableBox.self) != nil
}

func runtimeCoroutineIsCancellationResult(_ result: Int) -> Bool {
    kk_is_cancellation_exception(result) != 0
}

/// Keep a failure already observed in a child; otherwise prefer a child's
/// failure over the body's cancellation (or success).
func runtimeResolveScopeFailure(body: Int, priorChild: Int, child: Int) -> Int {
    if priorChild != 0 { return priorChild }
    if child != 0, body == 0 || runtimeCoroutineIsCancellationResult(body) { return child }
    return body
}


/// Enters `scope` as the ambient scope for the coroutine running right now.
///
/// Besides the task-scope map (`RuntimeCoroutineScope.current`), the scope is
/// stored on the running continuation. A `suspend` block invoked next runs on a
/// *fresh* child continuation whose scope is seeded from its caller's
/// continuation (see `kk_coroutine_call_direct_suspend`), so binding the scope
/// here is what lets children launched inside a Kotlin-level `coroutineScope { }`
/// block register with the freshly created scope rather than the outer one.
private func enterScopeOnCurrentContinuation(_ scope: RuntimeCoroutineScope?, job: RuntimeJobHandle?) {
    RuntimeCoroutineScope.current = scope
    if let state = RuntimeContinuationState.current {
        state.scope = scope
        state.jobHandle = job
        job?.continuationState = state
    }
    RuntimeJobHandle.current = job
}

private func runtimeCoroutineScopeNew(pushAmbient: Bool) -> Int {
    let context = RuntimeContinuationState.current?.makeContinuationContext()
        ?? RuntimeCoroutineScope.current?.context ?? RuntimeCoroutineContext()
    let scope = RuntimeCoroutineScope(context: context)
    let ptr = UnsafeMutableRawPointer(Unmanaged.passRetained(scope).toOpaque())
    runtimeStorage.withGCLock { state in
        state.objectPointers.insert(UInt(bitPattern: ptr))
    }

    scope.installJob(defaultCancellationMessage: "ScopeCoroutine was cancelled")

    scope.parent = RuntimeCoroutineScope.current
    scope.enclosingJob = RuntimeContinuationState.current?.jobHandle ?? RuntimeJobHandle.current
    if pushAmbient {
        enterScopeOnCurrentContinuation(scope, job: scope.job)
    }

    return Int(bitPattern: ptr)
}

@_cdecl("kk_coroutine_scope_new")
public func kk_coroutine_scope_new() -> Int {
    runtimeCoroutineScopeNew(pushAmbient: true)
}

/// KUU-4430: scopes that only group children for an internal driver (the
/// `withTimeout` block runs on its own continuation, not the caller's) must
/// not become the ambient scope of the calling continuation. Pushing it would
/// link the scope job to the caller's continuation state, so cancelling the
/// scope on timeout would signalResume the caller mid-burst and the pending
/// cancellation would be consumed at its next real suspend point.
@_cdecl("kk_coroutine_scope_new_detached")
public func kk_coroutine_scope_new_detached() -> Int {
    runtimeCoroutineScopeNew(pushAmbient: false)
}

@_cdecl("kk_supervisor_scope_new")
public func kk_supervisor_scope_new() -> Int {
    let context = RuntimeContinuationState.current?.makeContinuationContext()
        ?? RuntimeCoroutineScope.current?.context ?? RuntimeCoroutineContext()
    let scope = RuntimeCoroutineScope(isSupervisor: true, context: context)
    let ptr = UnsafeMutableRawPointer(Unmanaged.passRetained(scope).toOpaque())
    runtimeStorage.withGCLock { state in
        state.objectPointers.insert(UInt(bitPattern: ptr))
    }

    scope.installJob(defaultCancellationMessage: "SupervisorCoroutine was cancelled")

    scope.parent = RuntimeCoroutineScope.current
    scope.enclosingJob = RuntimeContinuationState.current?.jobHandle ?? RuntimeJobHandle.current
    enterScopeOnCurrentContinuation(scope, job: scope.job)

    return Int(bitPattern: ptr)
}

@_cdecl("kk_coroutine_scope_cancel")
public func kk_coroutine_scope_cancel(_ scopeHandle: Int) -> Int {
    guard let scope = runtimeCoroutineScope(from: scopeHandle) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: kk_coroutine_scope_cancel received invalid scope handle")
    }
    scope.cancel()
    return 0
}

@_cdecl("kk_coroutine_scope_fail")
public func kk_coroutine_scope_fail(_ scopeHandle: Int, _ exception: Int) -> Int {
    guard let scope = runtimeCoroutineScope(from: scopeHandle) else {
        runtimeStructuredPanic("kk_coroutine_scope_fail received an invalid scope handle")
    }
    scope.recordBodyFailure(exception)
    scope.cancel(message: "CancellationException", cause: exception)
    return 0
}

@_cdecl("kk_coroutine_scope_wait")
public func kk_coroutine_scope_wait(_ scopeHandle: Int) -> Int {
    guard let scope = runtimeCoroutineScope(from: scopeHandle) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: kk_coroutine_scope_wait received invalid scope handle")
    }
    let firstFailure = scope.waitForChildren()

    if let scopeJob = scope.job {
        let parentJob = scopeJob.parentSnapshot()
        if scope.isCancelled {
            _ = scopeJob.cancel(message: scope.cancellationMessage, cause: scope.cancellationCause)
        }
        if firstFailure != 0 {
            _ = scopeJob.completeExceptionally(with: firstFailure)
        } else {
            _ = scopeJob.complete(with: 0)
        }
        parentJob?.detachChild(scopeJob.identityHandle)
    }

    enterScopeOnCurrentContinuation(scope.parent, job: scope.enclosingJob)

    _ = runtimeReleaseObject(scopeHandle)
    // The Kotlin ABI models this as `Throwable?`; absence of a failure must use
    // the shared null sentinel (see runtimeResultExceptionOrNull) rather than raw
    // 0, so a `!= null` check in bundled Kotlin resolves correctly.
    if firstFailure != 0 {
        return firstFailure
    }
    if scope.isCancelled {
        // KUU-964: the scope's job was cancelled while its body finished
        // normally — kotlinx surfaces the scope coroutine's own
        // JobCancellationException here ("<ClassName> was cancelled"), not a
        // silent normal return. Childrens' cancellation results are already
        // excluded from firstFailure, so a cancellation reaching this point
        // is the scope's own.
        if let job = scope.job { return runtimeJobCancellationException(job) }
        return runtimeCancellationExceptionPreservingCause(
            message: scope.cancellationMessage, cause: scope.cancellationCause)
    }
    return runtimeNullSentinelInt
}

@_cdecl("__kk_coroutine_scope_is_runtime")
public func __kk_coroutine_scope_is_runtime(_ handle: Int) -> Int {
    runtimeCoroutineScope(from: handle) == nil ? 0 : 1
}

@_cdecl("__kk_coroutine_scope_context")
public func __kk_coroutine_scope_context(_ handle: Int) -> Int {
    guard let scope = runtimeCoroutineScope(from: handle) else {
        runtimeStructuredPanic("CoroutineScope.coroutineContext received an invalid scope")
    }
    let context = scope.context.plus(RuntimeCoroutineContext(jobHandleRaw: scope.job?.identityHandle ?? 0))
    return runtimeRegisterObject(runtimeCanonicalCoroutineContext(context))
}

@_cdecl("kk_coroutine_scope_is_active")
public func kk_coroutine_scope_is_active(_ scopeHandle: Int) -> Int {
    guard let scope = runtimeCoroutineScope(from: scopeHandle) else {
        return kk_coroutine_current_is_active()
    }
    return scope.isCancelled ? 0 : 1
}

public func kk_coroutine_scope_is_cancelled(_ scopeHandle: Int) -> Int {
    guard let scope = runtimeCoroutineScope(from: scopeHandle) else {
        return 1
    }
    return scope.isCancelled ? 1 : 0
}

public func kk_coroutine_scope_register_child(_ scopeHandle: Int, _ childHandle: Int) -> Int {
    guard let scope = runtimeCoroutineScope(from: scopeHandle) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: kk_coroutine_scope_register_child received invalid scope handle")
    }
    scope.registerChild(childHandle)
    return childHandle
}

//
// Unlike `kk_coroutine_scope_new`/`kk_supervisor_scope_new` (used by the lexically-scoped
// `coroutineScope { }`/`supervisorScope { }` block constructs, which push the new scope as
// the ambient "current" scope and tear it down via `kk_coroutine_scope_wait` when the block
// exits), a `CoroutineScope(context)` value is typically stored in a Kotlin property and
// used across many unrelated later calls (`scope.launch { }`, `scope.cancel()`). It must
// NOT be pushed as ambient/current at construction time, and -- per the same reasoning as
// the NOTE on `kk_job_join` -- must NOT be released here, since a live Kotlin reference can
// keep calling members on it indefinitely.

@_cdecl("kk_coroutine_scope_new_with_context")
public func kk_coroutine_scope_new_with_context(_ contextRaw: Int) -> Int {
    let ctx = resolveToCoroutineContext(contextRaw)
    let jobRaw = kk_context_get_job(contextRaw)
    let job = runtimeJobHandle(from: jobRaw) ?? runtimeAsyncTask(from: jobRaw)?.completionJob
    var isSupervisor = false
    if let job {
        isSupervisor = job.isSupervisorMarker
    }
    let scope = RuntimeCoroutineScope(isSupervisor: isSupervisor, context: ctx)
    if let job {
        scope.adoptJob(job)
    }
    return runtimeRegisterObject(scope)
}

/// `scopeSlotRaw` names the suspend-entry receiver launcher slot — 0 for
/// launcher-marked (receiver-first) literals, `params.count - 1` for
/// unmarked (captures-first) suspend values — and the receiver scope lands
/// there so `this` inside the block binds to a real RuntimeCoroutineScope,
/// the same convention `kk_test_run_blocking_with_cont` uses. A
/// launcher-marked literal with no receiver parameter (the bare
/// implicit-scope `launch {}`/`async {}` form, `this` bound through
/// `state.scope` below) passes `params.count` so this write lands in a
/// slot the launcher thunk never reads.
@_cdecl("kk_coroutine_scope_async_with_cont")
public func kk_coroutine_scope_async_with_cont(
    _ scopeHandle: Int, _ contextRaw: Int, _ start: Int,
    _ entryPointRaw: Int, _ continuation: Int, _ scopeSlotRaw: Int
) -> Int {
    guard let scope = runtimeCoroutineScope(from: scopeHandle),
          let state = runtimeContinuationState(from: continuation),
          scopeSlotRaw >= 0
    else { runtimeStructuredPanic("CoroutineScope.async received an invalid scope or continuation") }
    let plan = runtimeScopeChildContextPlan(scope: scope, contextRaw: contextRaw)
    let context = plan.context
    let childScope = RuntimeCoroutineScope(context: context)
    childScope.blockingScheduler = scope.blockingScheduler
    childScope.parent = scope
    let childHandle = runtimeRegisterObject(childScope)
    state.setLauncherArg(Int64(scopeSlotRaw), value: Int64(childHandle))
    state.scope = childScope
    state.builderContext = context
    if context.dispatcher == 0 {
        state.eventLoop = RuntimeEventLoop.current
    }
    return runtimeScopeAsync(
        scope: scope, context: context, start: start,
        yieldsDeferredResult: true,
        registerWithScope: plan.registerWithScope,
        prepare: { task, handle in
            context.installJobHandle(handle)
            childScope.adoptJob(task.completionJob)
            plan.parent?.registerChild(handle)
        }
    ) { task in
        state.jobHandle = task.completionJob
        task.completionJob.continuationState = state
        runtimeStartLaunchedBody(
            entryPointRaw: entryPointRaw, continuation: continuation,
            scope: childScope, job: task.completionJob,
            onFinished: { result, thrown in
                runtimeFinishScopedAsyncTask(
                    task, childScope: childScope, result: result, thrown: thrown
                )
            }
        )
    }
}

@_cdecl("kk_coroutine_scope_async")
public func kk_coroutine_scope_async(
    _ scopeHandle: Int, _ contextRaw: Int, _ start: Int,
    _ entryPointRaw: Int, _ closureRaw: Int
) -> Int {
    guard let scope = runtimeCoroutineScope(from: scopeHandle),
          entryPointRaw != 0
    else {
        runtimeStructuredPanic("CoroutineScope.async received an invalid scope or block")
    }
    let plan = runtimeScopeChildContextPlan(scope: scope, contextRaw: contextRaw)
    let context = plan.context

    let captures: [Int]
    let resolvedEntryPointRaw: Int
    if let functionValue = runtimeFunctionValueBox(from: entryPointRaw) {
        resolvedEntryPointRaw = functionValue.fnPtr
        captures = [functionValue.closureRaw]
    } else if let object = runtimeCallableObjectPair(from: entryPointRaw) {
        resolvedEntryPointRaw = object.fnPtr
        captures = [object.closureRaw]
    } else if closureRaw == 0 {
        resolvedEntryPointRaw = entryPointRaw
        captures = []
    } else if let envBox = resolveRuntimeHandle(closureRaw, as: RuntimeObjectBox.self),
              envBox.classID == 0,
              envBox.elements.count > 2
    {
        resolvedEntryPointRaw = entryPointRaw
        captures = Array(envBox.elements.dropFirst(2))
    } else {
        resolvedEntryPointRaw = entryPointRaw
        captures = [closureRaw]
    }
    let childScope = RuntimeCoroutineScope(context: context)
    childScope.blockingScheduler = scope.blockingScheduler
    childScope.parent = scope
    let childHandle = runtimeRegisterObject(childScope)
    return runtimeScopeAsync(
        scope: scope, context: context, start: start,
        yieldsDeferredResult: true,
        registerWithScope: plan.registerWithScope,
        prepare: { task, handle in
            context.installJobHandle(handle)
            childScope.adoptJob(task.completionJob)
            plan.parent?.registerChild(handle)
        }
    ) { task in
        RuntimeCoroutineScope.current = childScope
        var thrown = 0
        let result = runtimeInvokeSuspendLauncherThunk(
            entryPointRaw: resolvedEntryPointRaw,
            receiver: childHandle,
            captures: captures,
            outThrown: &thrown
        )
        runtimeFinishScopedAsyncTask(
            task, childScope: childScope, result: result, thrown: thrown
        )
    }
}

/// A DeferredCoroutine completes only after its own children finish. This is
/// separate from the parent scope's wait: nested builders belong to the async
/// task's child scope and must not outlive the deferred result.
private func runtimeFinishScopedAsyncTask(
    _ task: RuntimeAsyncTask,
    childScope: RuntimeCoroutineScope,
    result: Int,
    thrown: Int
) {
    let priorChildFailure = childScope.childFailureSnapshot()
    if thrown != 0 {
        childScope.cancel(message: "async failed", cause: thrown)
    }
    let childFailure = childScope.waitForChildren()
    let failure = runtimeResolveScopeFailure(body: thrown, priorChild: priorChildFailure, child: childFailure)
    runtimeAsyncTaskCompletion(task)(result, failure)
}

@_cdecl("__kk_coroutine_scope_launch_context")
public func __kk_coroutine_scope_launch_context(
    _ scopeHandle: Int, _ contextRaw: Int, _ start: Int,
    _ entryPointRaw: Int, _ closureRaw: Int
) -> Int {
    guard entryPointRaw != 0 else { runtimeStructuredPanic("launch received an invalid block") }
    let resolved = runtimeScopeReceiverBlock(entryPointRaw, closureRaw)
    return runtimeScopeLaunch(scopeHandle, contextRaw, start) { task, childScope, childHandle, finish in
        RuntimeCoroutineScope.current = childScope
        var thrown = 0
        let result = runtimeInvokeSuspendLauncherThunk(
            entryPointRaw: resolved.entry, receiver: childHandle,
            captures: resolved.captures, outThrown: &thrown
        )
        finish(result, thrown)
    }
}

@_cdecl("__kk_coroutine_scope_launch_context_with_cont")
public func __kk_coroutine_scope_launch_context_with_cont(
    _ scopeHandle: Int, _ contextRaw: Int, _ start: Int,
    _ entryPointRaw: Int, _ continuation: Int, _ scopeSlotRaw: Int
) -> Int {
    guard let state = runtimeContinuationState(from: continuation), scopeSlotRaw >= 0 else {
        runtimeStructuredPanic("launch received an invalid continuation")
    }
    return runtimeScopeLaunch(scopeHandle, contextRaw, start) { task, childScope, childHandle, finish in
    state.setLauncherArg(Int64(scopeSlotRaw), value: Int64(childHandle))
        state.scope = childScope
        state.builderContext = childScope.context
        state.jobHandle = task.completionJob
        task.completionJob.continuationState = state
        if childScope.context.dispatcher == 0 { state.eventLoop = RuntimeEventLoop.current }
        runtimeStartLaunchedBody(
            entryPointRaw: entryPointRaw, continuation: continuation,
            scope: childScope, job: task.completionJob, onFinished: finish
        )
    }
}

private func runtimeScopeReceiverBlock(_ entry: Int, _ closure: Int) -> (entry: Int, captures: [Int]) {
    if let box = runtimeFunctionValueBox(from: entry) {
        return (box.fnPtr, [box.closureRaw])
    }
    if let object = runtimeCallableObjectPair(from: entry) {
        return (object.fnPtr, [object.closureRaw])
    }
    if closure == 0 { return (entry, []) }
    if let env = resolveRuntimeHandle(closure, as: RuntimeObjectBox.self),
       env.classID == 0, env.elements.count > 2 {
        return (entry, Array(env.elements.dropFirst(2)))
    }
    return (entry, [closure])
}

private func runtimeScopeChildContextPlan(
    scope: RuntimeCoroutineScope, contextRaw: Int
) -> (context: RuntimeCoroutineContext, parent: RuntimeJobHandle?, registerWithScope: Bool) {
    let additionalContext = resolveToCoroutineContext(contextRaw)
    let receiverContext = scope.job.map {
        scope.context.plus(RuntimeCoroutineContext(jobHandleRaw: $0.identityHandle))
    } ?? scope.context
    let context = receiverContext.plus(additionalContext)
    let contextParent = runtimeJobHandle(from: context.jobHandleRaw)
        ?? runtimeAsyncTask(from: context.jobHandleRaw)?.completionJob ?? scope.job
    let parent = contextParent === runtimeNonCancellableJob ? nil : contextParent
    let registerWithScope = additionalContext.jobHandleRaw == 0 || (parent != nil && parent === scope.job)
    return (context, parent, registerWithScope)
}

private func runtimeScopeLaunch(
    _ scopeHandle: Int, _ contextRaw: Int, _ start: Int,
    body: @escaping @Sendable (RuntimeAsyncTask, RuntimeCoroutineScope, Int,
                              @escaping @Sendable (Int, Int) -> Void) -> Void
) -> Int {
    guard let scope = runtimeCoroutineScope(from: scopeHandle) else {
        runtimeStructuredPanic("launch received an invalid scope")
    }
    let plan = runtimeScopeChildContextPlan(scope: scope, contextRaw: contextRaw)
    let context = plan.context
    let parent = plan.parent
    let childScope = RuntimeCoroutineScope(context: context)
    childScope.blockingScheduler = scope.blockingScheduler
    childScope.parent = scope
    let childHandle = runtimeRegisterObject(childScope)
    let registerWithScope = plan.registerWithScope
    let finish: @Sendable (RuntimeAsyncTask, Int, Int) -> Void = { task, _, thrown in
        let priorChildFailure = childScope.childFailureSnapshot()
        if thrown != 0 { childScope.cancel(message: "launch failed", cause: thrown) }
        let childFailure = childScope.waitForChildren()
        // A descendant failure can cancel the body before its completion.
        // Report the original failure rather than the resulting cancellation.
        let failure = runtimeResolveScopeFailure(body: thrown, priorChild: priorChildFailure, child: childFailure)
        if failure != 0 && !runtimeCoroutineIsCancellationResult(failure) {
            if let parent, runtimeJobAbsorbsChildFailure(parent) {
                _ = parent.cancel(cause: failure)
            } else if !(registerWithScope && runtimeScopeAbsorbsChildFailure(scope)) {
                // KUU-1422: no parent absorbed the failure (unparented or
                // supervisor). kotlinx's handleCoroutineException: an explicit
                // context CoroutineExceptionHandler consumes it, otherwise the
                // failure gets the JVM-style uncaught report instead of the
                // quiet default-handler print that made it look handled.
                // Report before completing the task — completion wakes
                // joiners synchronously, and they must never resume past an
                // unflushed report.
                runtimeHandleUncaughtCoroutineException(context: context, exception: failure)
            }
            task.completeExceptionally(with: failure)
        } else if failure != 0 {
            task.cancel(cause: failure)
            task.complete(with: 0)
        } else {
            task.complete(with: 0)
        }
    }
    return runtimeScopeAsync(
        scope: scope, context: context, start: start,
        registerWithScope: registerWithScope,
        prepare: { task, handle in
            context.installJobHandle(handle)
            childScope.adoptJob(task.completionJob)
            parent?.registerChild(handle)
        }
    ) { task in
        body(task, childScope, childHandle) { result, thrown in finish(task, result, thrown) }
    }
}

private func runtimeScopeAsync(
    scope: RuntimeCoroutineScope,
    context: RuntimeCoroutineContext,
    start: Int,
    yieldsDeferredResult: Bool = false,
    registerWithScope: Bool = true,
    prepare: ((RuntimeAsyncTask, Int) -> Void)? = nil,
    body: @escaping @Sendable (RuntimeAsyncTask) -> Void
) -> Int {
    let task = RuntimeAsyncTask(
        atomicStart: start == 2,
        debugName: yieldsDeferredResult
            ? (start == 1 ? "LazyDeferredCoroutine" : "DeferredCoroutine")
            : (start == 1 ? "LazyStandaloneCoroutine" : "StandaloneCoroutine")
    )
    task.isDeferredResult = yieldsDeferredResult
    if start != 1 { task.markScheduledForLaunch() }
    let handle = Int(bitPattern: Unmanaged.passRetained(task).toOpaque())
    prepare?(task, handle)
    if registerWithScope { scope.registerChild(handle) }
    let blockingChildScheduler = scope.blockingScheduler.map { inherited in
        runtimeBlockingScheduler(
            context: context,
            fallbackLoop: inherited.eventLoop ?? RuntimeEventLoop.current ?? RuntimeEventLoop()
        )
    }
    let work: @Sendable () -> Void = {
        guard task.markStarted() else { return }
        let savedKey = RuntimeCoroutineScopeTaskKey.currentTaskKey
        let savedJob = RuntimeJobHandle.current
        let savedDispatcher = RuntimeDispatcher.current
        let savedEventLoop = RuntimeEventLoop.current
        let workKey = RuntimeCoroutineScopeTaskKey.installFreshKey()
        defer {
            RuntimeCoroutineScope.removeScope(forTask: workKey)
            RuntimeCoroutineScopeTaskKey.installKey(savedKey)
            RuntimeJobHandle.current = savedJob
            RuntimeDispatcher.current = savedDispatcher
            RuntimeEventLoop.current = savedEventLoop
        }
        if let scheduler = blockingChildScheduler {
            RuntimeDispatcher.current = scheduler.dispatcher
            RuntimeEventLoop.current = scheduler.eventLoop
        } else if context.dispatcher != 0 {
            RuntimeDispatcher.current = runtimeResolveDispatcher(from: context.dispatcher)
        }
        RuntimeJobHandle.current = task.completionJob
        body(task)
    }
    let schedule: @Sendable () -> Void = {
        if let scheduler = blockingChildScheduler {
            scheduler.scheduleChild(work)
        } else if context.dispatcher != 0 {
            runtimeResolveDispatcher(from: context.dispatcher).dispatchAsync(execute: work)
        } else if let scheduler = scope.testSchedulerIfPresent() {
            scheduler.schedule(after: 0, action: work)
        } else {
            KxMiniRuntime.launch(work)
        }
    }
    switch start {
    case 1: task.installLazyStartBody(schedule)
    case 3: work()
    default: schedule()
    }
    return handle
}

/// Backing for `CoroutineScope.launch { block }`. Unlike `kk_kxmini_launch` (which
/// registers the new job with whatever scope happens to be ambient/"current" at the
/// call site), this launches into the EXPLICIT receiver `scope` passed in by the
/// caller. That is the whole point of a property-stored, unstructured
/// `CoroutineScope(...)`: `scope.cancel()` must cascade to jobs started this way no
/// matter which scope (if any) is ambient wherever `.launch` happens to be called from.
@_cdecl("kk_coroutine_scope_launch")
public func kk_coroutine_scope_launch(_ scopeHandle: Int, _ entryPointRaw: Int, _ functionID: Int) -> Int {
    guard let scope = runtimeCoroutineScope(from: scopeHandle) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: kk_coroutine_scope_launch received invalid scope handle")
    }
    let job = RuntimeJobHandle()
    job.debugName = "StandaloneCoroutine"
    let jobPtr = UnsafeMutableRawPointer(Unmanaged.passRetained(job).toOpaque())
    runtimeStorage.withGCLock { state in
        state.objectPointers.insert(UInt(bitPattern: jobPtr))
    }
    job.markStarted()
    let continuation = kk_coroutine_continuation_new(functionID)
    if let state = runtimeContinuationState(from: continuation) {
        job.continuationState = state
        state.jobHandle = job
        state.scope = scope
    }
    scope.registerChild(Int(bitPattern: jobPtr))
    scope.job?.registerChild(Int(bitPattern: jobPtr))

    KxMiniRuntime.launch {
        if job.cancellationSnapshot() {
            _ = job.complete(with: 0)
            return
        }
        runtimeStartLaunchedBody(
            entryPointRaw: entryPointRaw,
            continuation: continuation,
            scope: scope,
            job: nil
        ) { result, thrown in
            if thrown != 0 {
                runtimeCompleteLaunchJobExceptionally(
                    job, with: thrown, parentJob: scope.job, parentScope: scope
                )
            } else {
                _ = job.complete(with: result)
            }
        }
    }
    return Int(bitPattern: jobPtr)
}

@_cdecl("kk_coroutine_scope_launch_with_cont")
public func kk_coroutine_scope_launch_with_cont(_ scopeHandle: Int, _ entryPointRaw: Int, _ continuation: Int) -> Int {
    guard let scope = runtimeCoroutineScope(from: scopeHandle) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: kk_coroutine_scope_launch_with_cont received invalid scope handle")
    }
    let job = RuntimeJobHandle()
    job.debugName = "StandaloneCoroutine"
    let jobPtr = UnsafeMutableRawPointer(Unmanaged.passRetained(job).toOpaque())
    runtimeStorage.withGCLock { state in
        state.objectPointers.insert(UInt(bitPattern: jobPtr))
    }
    job.markStarted()
    if let state = runtimeContinuationState(from: continuation) {
        job.continuationState = state
        state.jobHandle = job
        state.scope = scope
    }
    scope.registerChild(Int(bitPattern: jobPtr))
    scope.job?.registerChild(Int(bitPattern: jobPtr))

    KxMiniRuntime.launch {
        if job.cancellationSnapshot() {
            _ = job.complete(with: 0)
            return
        }
        runtimeStartLaunchedBody(
            entryPointRaw: entryPointRaw,
            continuation: continuation,
            scope: scope,
            job: nil
        ) { result, thrown in
            if thrown != 0 {
                runtimeCompleteLaunchJobExceptionally(
                    job, with: thrown, parentJob: scope.job, parentScope: scope
                )
            } else {
                _ = job.complete(with: result)
            }
        }
    }
    return Int(bitPattern: jobPtr)
}
