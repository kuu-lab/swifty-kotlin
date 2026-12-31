import Dispatch
import Foundation


final class RuntimeTestScheduler: @unchecked Sendable {
    private struct ScheduledTask {
        let timeMillis: Int64
        let order: UInt64
        let isBackground: Bool
        let action: @Sendable () -> Void
    }

    private let lock = NSLock()
    private var _currentTimeMillis: Int64 = 0
    private var nextTaskOrder: UInt64 = 0
    private var scheduledTasks: [ScheduledTask] = []
    private weak var boundEventLoop: RuntimeEventLoop?
    private var autoPumpArmed = false
    private var backgroundHandle = 0
    private var backgroundFailures: [Int] = []
    private var finished = false

    init() {
        RuntimeLiveHandles.register(self)
    }

    deinit {
        RuntimeLiveHandles.unregister(self)
    }

    var currentTimeMillis: Int64 {
        lock.lock()
        defer { lock.unlock() }
        return _currentTimeMillis
    }

    func advanceTimeBy(_ millis: Int64) {
        guard millis > 0 else { return }
        drainReadyCoroutines()
        lock.lock()
        let target = _currentTimeMillis.addingReportingOverflow(millis)
        let targetTime = target.overflow ? Int64.max : target.partialValue
        lock.unlock()

        runScheduledTasks(before: targetTime, includingEndpoint: false)
        lock.lock()
        _currentTimeMillis = max(_currentTimeMillis, targetTime)
        lock.unlock()
    }

    func backgroundScope(for owner: RuntimeCoroutineScope, scheduler: Int) -> Int {
        lock.lock()
        defer { lock.unlock() }
        if backgroundHandle == 0 {
            let supervisor = RuntimeJobHandle()
            supervisor.isSupervisorMarker = true
            // The supervisor has no executing body to finish a cancelling job.
            supervisor.markScheduled()
            let handler = RuntimeExceptionHandlerBox { [weak self] _, exception in
                guard let self else { return }
                self.lock.lock()
                self.backgroundFailures.append(exception)
                self.lock.unlock()
            }
            let context = owner.context.plus(RuntimeCoroutineContext(
                exceptionHandler: handler, jobHandleRaw: supervisor.identityHandle
            ))
            let background = RuntimeCoroutineScope(
                testBackgroundContext: context, scheduler: scheduler, supervisor: supervisor
            )
            if finished { background.cancel() }
            backgroundHandle = runtimeRegisterObject(background)
        }
        return backgroundHandle
    }

    func finishBackground() -> [Int] {
        lock.lock()
        finished = true
        let handle = backgroundHandle
        lock.unlock()
        guard let background = runtimeCoroutineScope(from: handle) else { return [] }

        background.cancel()
        _ = background.waitForChildren(releaseOriginalHandles: false)
        lock.lock()
        defer { lock.unlock() }
        scheduledTasks.removeAll { $0.isBackground }
        return backgroundFailures
    }

    func schedule(after millis: Int64, scope: RuntimeCoroutineScope? = nil, action: @escaping @Sendable () -> Void) {
        lock.lock()
        let delay = max(0, millis)
        let dueTime = _currentTimeMillis.addingReportingOverflow(delay)
        scheduledTasks.append(ScheduledTask(
            timeMillis: dueTime.overflow ? Int64.max : dueTime.partialValue,
            order: nextTaskOrder,
            isBackground: scope?.isTestBackgroundWork == true,
            action: action
        ))
        nextTaskOrder &+= 1
        let loop = boundEventLoop
        let armed = autoPumpArmed
        lock.unlock()
        // The bound loop's idle wait never wakes on scheduler work alone:
        // nudge it so the idle hook gets a chance to run the new task.
        if armed { loop?.wake() }
    }

    func setAutoPump(_ armed: Bool) {
        lock.lock()
        autoPumpArmed = armed
        let loop = boundEventLoop
        lock.unlock()
        if armed {
            loop?.installIdleAction { [weak self] in self?.autoPumpStep() ?? false }
        } else {
            loop?.installIdleAction(nil)
        }
    }

    private func autoPumpStep() -> Bool {
        lock.lock()
        let armed = autoPumpArmed
        lock.unlock()
        guard armed,
              let task = takeNextTask(through: Int64.max, includingEndpoint: true)
        else { return false }
        run(task.action)
        drainReadyCoroutines()
        return true
    }

    func bind(eventLoop: RuntimeEventLoop) {
        lock.lock()
        boundEventLoop = eventLoop
        lock.unlock()
    }

    func advanceUntilIdle() {
        drainReadyCoroutines()
        // Run due background work in order, but stop once only background
        // events remain. runCurrent and advanceTimeBy still process both.
        while let task = takeNextTask(through: Int64.max, includingEndpoint: true, requireForeground: true) {
            run(task.action)
            drainReadyCoroutines()
        }
    }

    func runCurrent() {
        drainReadyCoroutines()
        runScheduledTasks(before: currentTimeMillis, includingEndpoint: true)
    }

    private func runScheduledTasks(before limit: Int64, includingEndpoint: Bool) {
        while let task = takeNextTask(through: limit, includingEndpoint: includingEndpoint) {
            run(task.action)
            drainReadyCoroutines()
        }
    }

    private func run(_ action: @Sendable () -> Void) {
        let previous = RuntimeEventLoop.current
        let loop: RuntimeEventLoop?
        if let previous {
            loop = previous
        } else {
            lock.lock()
            loop = boundEventLoop
            lock.unlock()
        }
        if previous == nil, let loop {
            RuntimeEventLoop.current = loop
        }
        defer {
            if previous == nil, loop != nil {
                RuntimeEventLoop.current = nil
            }
        }
        action()
    }

    private func takeNextTask(
        through limit: Int64, includingEndpoint: Bool, requireForeground: Bool = false
    ) -> ScheduledTask? {
        lock.lock()
        defer { lock.unlock() }
        if requireForeground, !scheduledTasks.contains(where: { !$0.isBackground }) { return nil }
        guard let nextIndex = scheduledTasks.indices.min(by: { lhs, rhs in
            let left = scheduledTasks[lhs]
            let right = scheduledTasks[rhs]
            if left.timeMillis != right.timeMillis {
                return left.timeMillis < right.timeMillis
            }
            return left.order < right.order
        }) else {
            return nil
        }
        let next = scheduledTasks[nextIndex]
        guard includingEndpoint ? next.timeMillis <= limit : next.timeMillis < limit else {
            return nil
        }
        scheduledTasks.remove(at: nextIndex)
        _currentTimeMillis = max(_currentTimeMillis, next.timeMillis)
        return next
    }

    private func drainReadyCoroutines() {
        RuntimePendingLaunchQueue.flush()
        let loop: RuntimeEventLoop?
        if let current = RuntimeEventLoop.current {
            loop = current
        } else {
            lock.lock()
            loop = boundEventLoop
            lock.unlock()
        }
        loop?.runReadyTasks()
    }
}

@_cdecl("kk_test_scheduler_new")
public func kk_test_scheduler_new() -> Int {
    return runtimeRegisterObject(RuntimeTestScheduler())
}

@_cdecl("kk_test_scope_scheduler")
public func kk_test_scope_scheduler(_ scopeHandle: Int) -> Int {
    guard let scope = runtimeCoroutineScope(from: scopeHandle) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: kk_test_scope_scheduler received invalid scope handle")
    }
    return scope.schedulerForTest()
}

@_cdecl("kk_test_scope_background_scope")
public func kk_test_scope_background_scope(_ scopeHandle: Int) -> Int {
    guard let scope = runtimeCoroutineScope(from: scopeHandle) else {
        runtimeStructuredPanic("TestScope.backgroundScope received an invalid scope")
    }
    let handle = scope.schedulerForTest()
    guard let scheduler = resolveLiveRuntimeHandle(handle, as: RuntimeTestScheduler.self) else {
        runtimeStructuredPanic("TestScope.backgroundScope received an invalid scheduler")
    }
    return scheduler.backgroundScope(for: scope, scheduler: handle)
}

@_cdecl("kk_test_scope_current_time")
public func kk_test_scope_current_time(_ scopeHandle: Int) -> Int {
    guard let scope = runtimeCoroutineScope(from: scopeHandle) else {
        return 0
    }
    guard let scheduler = resolveLiveRuntimeHandle(scope.schedulerForTest(), as: RuntimeTestScheduler.self) else {
        return 0
    }
    return Int(scheduler.currentTimeMillis)
}

@_cdecl("kk_test_scheduler_current_time")
public func kk_test_scheduler_current_time(_ schedulerHandle: Int) -> Int {
    guard let scheduler = resolveLiveRuntimeHandle(schedulerHandle, as: RuntimeTestScheduler.self) else {
        return 0
    }
    return Int(scheduler.currentTimeMillis)
}

@_cdecl("kk_test_scheduler_advance_time_by")
public func kk_test_scheduler_advance_time_by(_ schedulerHandle: Int, _ delayTimeMillis: Int) -> Int {
    guard let scheduler = resolveLiveRuntimeHandle(schedulerHandle, as: RuntimeTestScheduler.self) else {
        return 0
    }
    scheduler.advanceTimeBy(Int64(delayTimeMillis))
    return 0
}

@_cdecl("kk_test_scheduler_advance_until_idle")
public func kk_test_scheduler_advance_until_idle(_ schedulerHandle: Int) -> Int {
    resolveLiveRuntimeHandle(schedulerHandle, as: RuntimeTestScheduler.self)?.advanceUntilIdle()
    return 0
}

@_cdecl("kk_test_scheduler_run_current")
public func kk_test_scheduler_run_current(_ schedulerHandle: Int) -> Int {
    resolveLiveRuntimeHandle(schedulerHandle, as: RuntimeTestScheduler.self)?.runCurrent()
    return 0
}

final class RuntimeUncompletedCoroutinesErrorBox: RuntimeThrowableBox {
    override var exceptionFQName: String {
        "kotlinx.coroutines.test.UncompletedCoroutinesError"
    }

    override var exceptionHierarchyFQNames: [String] {
        [
            "kotlinx.coroutines.test.UncompletedCoroutinesError",
            "UncompletedCoroutinesError",
            "kotlin.AssertionError",
            "kotlin.Error",
            "kotlin.Throwable",
        ]
    }

    override var renderedMessage: String {
        runtimeRenderedExceptionMessage("UncompletedCoroutinesError", message)
    }
}

func runtimeAllocateUncompletedCoroutinesError(message: String, suppressed: [Int] = []) -> Int {
    let box = RuntimeUncompletedCoroutinesErrorBox(message: message)
    box.suppressed.append(contentsOf: suppressed)
    return runtimeRegisterThrowable(box)
}

final class RuntimeTestRunTimeout {
    private let lock = NSLock()
    private var workItem: DispatchWorkItem?
    private var disarmed = false
    private var bodyFinished = false
    private(set) var fired = false
    private(set) var bodyFinishedAtFire = false
    private(set) var activeChildrenAtFire: [String] = []

    /// Millisecond budgets above this bound never fire upstream
    /// (`Duration.INFINITE` clamps `inWholeMilliseconds` to `Long.MAX`);
    /// arming a real timer would overflow `DispatchTime` math.
    static let maxArmableMillis: Int64 = Int64.max / 1_000_000

    func arm(millis: Int64, scope: RuntimeCoroutineScope) {
        let item = DispatchWorkItem { [weak self, weak scope] in
            self?.fire(scope: scope)
        }
        workItem = item
        DispatchQueue.global().asyncAfter(
            deadline: .now() + .milliseconds(Int(millis)),
            execute: item
        )
    }

    private func fire(scope: RuntimeCoroutineScope?) {
        lock.lock()
        if disarmed || fired {
            lock.unlock()
            return
        }
        fired = true
        bodyFinishedAtFire = bodyFinished
        lock.unlock()
        // Snapshot the active children before the cancel below unwinds them:
        // the error message lists what was still running at fire time.
        let activeChildren = scope?.activeChildDescriptions() ?? []
        lock.lock()
        activeChildrenAtFire = activeChildren
        lock.unlock()
        scope?.cancel(
            message: "The test timed out",
            cause: runtimeAllocateCancellationException(message: "The test timed out")
        )
    }

    func markBodyFinished() {
        lock.lock()
        bodyFinished = true
        lock.unlock()
    }

    func disarm() {
        lock.lock()
        disarmed = true
        let item = workItem
        workItem = nil
        lock.unlock()
        item?.cancel()
    }
}

func runtimeRunTestTimeoutBudget(_ timeoutRaw: Int) -> (millis: Int64?, text: String) {
    let text = extractString(from: UnsafeMutableRawPointer(bitPattern: kk_duration_toString(timeoutRaw)))
        ?? "\(kk_duration_inWholeMilliseconds(timeoutRaw))ms"
    let nanos = runtimeDurationNanosecondsValue(from: timeoutRaw) ?? 0
    guard nanos > 0 else {
        return (nil, text)
    }
    let millis = max(1, Int64(kk_duration_inWholeMilliseconds(timeoutRaw)))
    guard millis < RuntimeTestRunTimeout.maxArmableMillis else {
        return (nil, text)
    }
    return (millis, text)
}

func runtimeRunTestTimeoutError(
    watchdog: RuntimeTestRunTimeout,
    timeoutText: String,
    suppressed: [Int]
) -> Int {
    let detail: String
    if watchdog.bodyFinishedAtFire, !watchdog.activeChildrenAtFire.isEmpty {
        detail = "there were active child jobs: \(watchdog.activeChildrenAtFire). "
            + "Use `TestScope.backgroundScope` to launch the coroutines that need "
            + "to be cancelled when the test body finishes"
    } else if watchdog.bodyFinishedAtFire {
        detail = "the test completed, but only after the timeout"
    } else {
        detail = "the test body did not run to completion"
    }
    return runtimeAllocateUncompletedCoroutinesError(
        message: "After waiting for \(timeoutText), \(detail)",
        suppressed: suppressed
    )
}

private let runtimeTestScopeTypeID = runtimeStableNominalTypeID(
    fqName: "kotlinx.coroutines.test.TestScope"
)

private let runtimeTestScopeCoroutineScopeTypeID = runtimeStableNominalTypeID(
    fqName: "kotlinx.coroutines.CoroutineScope"
)

private func runtimeMintTestScope(contextRaw: Int) -> Int {
    let handle = kk_coroutine_scope_new_with_context(contextRaw)
    runtimeRegisterObjectType(rawValue: handle, classID: runtimeTestScopeTypeID)
    runtimeRegisterTypeEdge(
        childTypeID: runtimeTestScopeTypeID,
        parentTypeID: runtimeTestScopeCoroutineScopeTypeID
    )
    return handle
}

private func runtimeJoinTestChildren(
    _ scope: RuntimeCoroutineScope, bodyFailure: Int, suppressed: inout [Int]
) -> Int {
    let scheduler = scope.testSchedulerIfPresent()
    if bodyFailure == 0 {
        scheduler?.advanceUntilIdle()
    } else {
        scope.cancel()
    }
    var childFailure = scope.waitForChildren(releaseOriginalHandles: false)
    if childFailure != 0 { suppressed.append(childFailure) }
    for failure in scheduler?.finishBackground() ?? [] {
        suppressed.append(failure)
        let primary = bodyFailure == 0 ? childFailure : bodyFailure
        if primary == 0 {
            childFailure = failure
        } else if failure != primary {
            _ = __kk_throwable_appendSuppressed(primary, failure)
        }
    }
    return childFailure
}

@_cdecl("kk_test_scope_new_with_context")
public func kk_test_scope_new_with_context(_ contextRaw: Int) -> Int {
    return runtimeMintTestScope(contextRaw: contextRaw)
}

/// `this` bound to it. Two block shapes reach this boundary, mirroring
/// `__kk_produce_launch`:
///  - A suspend *literal* the call-site rewrite resolves routes to
///    `kk_test_run_blocking_with_cont` instead (launcher-continuation
///    convention; the scope lands in launcherArgs[0]).
///  - A suspend function *value* that does not resolve to a known suspend
///    symbol (e.g. an opaque boxed `Function` object) crosses as the
///    (entryPointRaw, closureRaw) pair suspend function values use at the
///    ABI boundary, invoked under `__kk_produce_launch`'s convention: env
///    expands to the leading slots and the scope handle passes as the
///    trailing receiver (`(cap0..capN, receiver, outThrown)`). Blocks
///    that DO resolve — literals and variable-held lambdas alike — route
///    to `kk_test_run_blocking_with_cont` instead, which seeds the scope
@_cdecl("kk_test_run_blocking")
public func kk_test_run_blocking(
    _ contextRaw: Int,
    _ timeoutRaw: Int,
    _ entryPointRaw: Int,
    _ closureRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        guard entryPointRaw != 0 else {
            return 0
        }
        let scopeHandle = runtimeMintTestScope(contextRaw: contextRaw)
        guard let scope = runtimeCoroutineScope(from: scopeHandle) else {
            fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: kk_test_run_blocking failed to create test scope")
        }
        _ = scope.schedulerForTest()
        let contextJob = scope.job
        let scopeJob = scope.installJob(defaultCancellationMessage: "TestScope was cancelled")
        contextJob?.registerChild(runtimeRegisterObject(scopeJob))

        let (timeoutMillis, timeoutText) = runtimeRunTestTimeoutBudget(timeoutRaw)
        let watchdog = RuntimeTestRunTimeout()
        if let timeoutMillis {
            watchdog.arm(millis: timeoutMillis, scope: scope)
        }
        defer { watchdog.disarm() }

        let previousScope = RuntimeCoroutineScope.current
        RuntimeCoroutineScope.current = scope
        defer { RuntimeCoroutineScope.current = previousScope }
        let previousLoop = RuntimeEventLoop.current
        let loop = previousLoop ?? RuntimeEventLoop()
        RuntimeEventLoop.current = loop
        scope.testSchedulerIfPresent()?.bind(eventLoop: loop)
        scope.testSchedulerIfPresent()?.setAutoPump(true)
        defer {
            scope.testSchedulerIfPresent()?.setAutoPump(false)
            RuntimeEventLoop.current = previousLoop
        }

        var thrown = 0
        let result: Int
        if let box = runtimeFunctionValueBox(from: entryPointRaw), box.suspendEntryPoint != 0 {
            // A boxed suspend function value (`kk_suspend_function_create`)
            // carries its own suspend entry point and env: invoke it through the
            // suspend-value ABI so the env reaches the adapter's leading closure
            // parameter and the minted TestScope lands as the trailing receiver.
            // The positional launcher-thunk convention below only fits raw
            // (fnPtr, closure) pairs.
            result = runtimeInvokeSuspendFunction(
                entryPointRaw,
                arguments: [scopeHandle],
                continuation: 0,
                outThrown: &thrown
            )
        } else {
            // Expand the env slot into the thunk's positional captures, the same
            // packed-shape expansion `__kk_produce_launch` performs: 0 → none, a
            // packed env object (kk_object_new(2+N, classID: 0), captures at
            // slots 2..) → N captures, anything else → a single raw capture.
            let captures = runtimeExpandPackedCaptures(closureRaw)
            result = runtimeInvokeSuspendLauncherThunk(
                entryPointRaw: entryPointRaw,
                receiver: scopeHandle,
                captures: captures,
                outThrown: &thrown
            )
        }
        watchdog.markBodyFinished()
        var suppressed: [Int] = []
        if thrown != 0, thrown != scope.cancellationCause {
            suppressed.append(thrown)
        }
        let childThrown = runtimeJoinTestChildren(scope, bodyFailure: thrown, suppressed: &suppressed)
        if watchdog.fired {
            outThrown?.pointee = runtimeRunTestTimeoutError(
                watchdog: watchdog, timeoutText: timeoutText, suppressed: suppressed
            )
            _ = scopeJob.complete(with: 0)
            return 0
        }
        if thrown != 0 {
            outThrown?.pointee = thrown
            _ = scopeJob.completeExceptionally(with: thrown)
            return 0
        }
        if childThrown != 0 {
            outThrown?.pointee = childThrown
            _ = scopeJob.completeExceptionally(with: childThrown)
            return 0
        }
        _ = scopeJob.complete(with: result)
        return result
    }
}

@_cdecl("kk_test_run_blocking_with_cont")
public func kk_test_run_blocking_with_cont(
    _ contextRaw: Int,
    _ timeoutRaw: Int,
    _ entryPointRaw: Int,
    _ continuation: Int,
    _ scopeSlotRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        let scopeHandle = runtimeMintTestScope(contextRaw: contextRaw)
        guard let scope = runtimeCoroutineScope(from: scopeHandle),
              let contState = runtimeContinuationState(from: continuation),
              scopeSlotRaw >= 0
        else {
            return 0
        }
        _ = scope.schedulerForTest()
        contState.setLauncherArg(Int64(scopeSlotRaw), value: Int64(scopeHandle))
        contState.scope = scope
        // Binding the body to the test scope's Job is what lets the watchdog's
        // cancel wake a suspended body: the suspend-entry loop registers its
        // cancellation handler on `jobHandle`, so `scope.cancel()` signalling
        // the job resumes the body with a CancellationException. A context Job
        // element becomes the scope job's parent, matching upstream TestScope.
        let contextJob = scope.job
        let scopeJob = scope.installJob(defaultCancellationMessage: "TestScope was cancelled")
        contextJob?.registerChild(runtimeRegisterObject(scopeJob))
        contState.jobHandle = scopeJob

        let (timeoutMillis, timeoutText) = runtimeRunTestTimeoutBudget(timeoutRaw)
        let watchdog = RuntimeTestRunTimeout()
        if let timeoutMillis {
            watchdog.arm(millis: timeoutMillis, scope: scope)
        }
        defer { watchdog.disarm() }

        let previousScope = RuntimeCoroutineScope.current
        RuntimeCoroutineScope.current = scope
        defer { RuntimeCoroutineScope.current = previousScope }
        let previousLoop = RuntimeEventLoop.current
        let loop = previousLoop ?? RuntimeEventLoop()
        RuntimeEventLoop.current = loop
        scope.testSchedulerIfPresent()?.bind(eventLoop: loop)
        scope.testSchedulerIfPresent()?.setAutoPump(true)
        defer {
            scope.testSchedulerIfPresent()?.setAutoPump(false)
            RuntimeEventLoop.current = previousLoop
        }

        let result = runtimeRunBlockingOnEventLoop(
            entryPointRaw: entryPointRaw,
            continuation: continuation,
            outThrown: outThrown
        )
        watchdog.markBodyFinished()
        // `contState.scope` being preset means the event-loop run treats the
        // scope as borrowed and skips its own waitForChildren — so join the
        // test scope's children here instead. runTest semantics: a body
        // failure cancels the children; a child failure surfaces to the caller.
        let bodyThrown = outThrown?.pointee ?? 0
        var suppressed: [Int] = []
        if bodyThrown != 0, bodyThrown != scope.cancellationCause {
            suppressed.append(bodyThrown)
        }
        let childThrown = runtimeJoinTestChildren(scope, bodyFailure: bodyThrown, suppressed: &suppressed)
        if watchdog.fired {
            outThrown?.pointee = runtimeRunTestTimeoutError(
                watchdog: watchdog, timeoutText: timeoutText, suppressed: suppressed
            )
            _ = scopeJob.complete(with: 0)
            return 0
        }
        if bodyThrown == 0, childThrown != 0 {
            outThrown?.pointee = childThrown
            _ = scopeJob.completeExceptionally(with: childThrown)
            return 0
        }
        if bodyThrown != 0 {
            _ = scopeJob.completeExceptionally(with: bodyThrown)
        } else {
            _ = scopeJob.complete(with: result)
        }
        return result
    }
}
