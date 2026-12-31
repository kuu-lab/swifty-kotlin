import Dispatch
import Foundation
@testable import Runtime
import Testing

private typealias RuntimeTestSuspendEntry = @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int

private let runtimeKxMiniDelayFunctionID = 9101
private let runtimeKxMiniLaunchFunctionID = 9102
private let runtimeKxMiniAsyncFunctionID = 9103
private let runtimeKxMiniCancelFunctionID = 9104
private let runtimeWithContextFunctionID = 9105
private let runtimeWithContextSlowFunctionID = 9106
private let runtimeOuterWithContextFunctionID = 9107
private let runtimeCoroutineTestState = RuntimeCoroutineTestState()

/// CORO-004: thread-safe probe to observe whether a completion/join resumer fired
/// and with what value, without sharing mutable state unsafely across threads.
private final class ResumerProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var firedFlag = false
    private var resultValue = 0
    private var thrownValue = 0
    func record(result: Int, thrown: Int) {
        lock.lock()
        firedFlag = true
        resultValue = result
        thrownValue = thrown
        lock.unlock()
    }
    var fired: Bool { lock.lock(); defer { lock.unlock() }; return firedFlag }
    var result: Int { lock.lock(); defer { lock.unlock() }; return resultValue }
    var thrown: Int { lock.lock(); defer { lock.unlock() }; return thrownValue }
}

// Shared by the serialized lazy and eager launch matrices below.
private let launchFailureProbe = ResumerProbe()

private func makeRuntimeString(_ value: String) -> Int {
    let box = RuntimeStringBox(value)
    let ptr = UnsafeMutableRawPointer(Unmanaged.passRetained(box).toOpaque())
    runtimeStorage.withGCLock { state in
        state.objectPointers.insert(UInt(bitPattern: ptr))
    }
    return Int(bitPattern: ptr)
}

private func runtimeStringValue(_ raw: Int) -> String {
    guard let ptr = UnsafeMutableRawPointer(bitPattern: raw),
          let box = tryCast(ptr, to: RuntimeStringBox.self) else {
        return ""
    }
    return box.value
}

@_cdecl("runtime_test_suspend_with_delay")
func runtime_test_suspend_with_delay(_ continuation: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    let label = kk_coroutine_state_enter(continuation, runtimeKxMiniDelayFunctionID)
    if label == 0 {
        _ = kk_coroutine_state_set_label(continuation, 1)
        return kk_kxmini_delay(1, continuation)
    }
    outThrown?.pointee = 0
    return kk_coroutine_state_exit(continuation, 42)
}

@_cdecl("runtime_test_suspend_launch")
func runtime_test_suspend_launch(_ continuation: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    outThrown?.pointee = 0
    runtimeCoroutineTestState.recordLaunchEvent()
    return kk_coroutine_state_exit(continuation, 7)
}

@_cdecl("runtime_test_suspend_async")
func runtime_test_suspend_async(_ continuation: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    outThrown?.pointee = 0
    return kk_coroutine_state_exit(continuation, 73)
}

/// Direct suspend-call test entry that completes without reaching a suspend point.
@_cdecl("runtime_test_direct_suspend_immediate")
func runtime_test_direct_suspend_immediate(_ continuation: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    outThrown?.pointee = 0
    return kk_coroutine_state_exit(continuation, 123)
}

@_cdecl("runtime_test_suspend_with_arg")
func runtime_test_suspend_with_arg(_ continuation: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    let arg = kk_coroutine_launcher_arg_get(continuation, 0)
    outThrown?.pointee = 0
    return kk_coroutine_state_exit(continuation, Int(arg) + 10)
}

@_cdecl("runtime_test_suspend_cancel_loop")
func runtime_test_suspend_cancel_loop(_ continuation: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    let label = kk_coroutine_state_enter(continuation, runtimeKxMiniCancelFunctionID)
    if label == 0 {
        runtimeCoroutineTestState.recordCancelLoopIteration()
        _ = kk_coroutine_state_set_label(continuation, 1)
        let cancelled = kk_coroutine_check_cancellation(continuation, outThrown)
        if cancelled != 0 {
            return 0
        }
        return kk_kxmini_delay(5, continuation)
    }
    let cancelled = kk_coroutine_check_cancellation(continuation, outThrown)
    if cancelled != 0 {
        return 0
    }
    runtimeCoroutineTestState.recordCancelLoopIteration()
    _ = kk_coroutine_state_set_label(continuation, 1)
    return kk_kxmini_delay(5, continuation)
}

/// withContext test entry: returns a value immediately (no suspension).
@_cdecl("runtime_test_with_context_simple")
func runtime_test_with_context_simple(_ continuation: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    outThrown?.pointee = 0
    return kk_coroutine_state_exit(continuation, 99)
}

/// withContext test entry: suspends via delay, then returns.
/// This verifies that the full suspend-resume loop runs on the target queue.
@_cdecl("runtime_test_with_context_delay")
func runtime_test_with_context_delay(_ continuation: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    let label = kk_coroutine_state_enter(continuation, runtimeWithContextFunctionID)
    if label == 0 {
        _ = kk_coroutine_state_set_label(continuation, 1)
        return kk_kxmini_delay(1, continuation)
    }
    outThrown?.pointee = 0
    return kk_coroutine_state_exit(continuation, 55)
}

/// withContext test entry: uses a longer delay so the caller-resumer path can be observed.
@_cdecl("runtime_test_with_context_slow_delay")
func runtime_test_with_context_slow_delay(_ continuation: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    let label = kk_coroutine_state_enter(continuation, runtimeWithContextSlowFunctionID)
    if label == 0 {
        _ = kk_coroutine_state_set_label(continuation, 1)
        return kk_kxmini_delay(75, continuation)
    }
    outThrown?.pointee = 0
    return kk_coroutine_state_exit(continuation, 56)
}

/// Outer withContext test entry: proves kk_with_context suspends and later resumes the caller.
@_cdecl("runtime_test_outer_with_context_delay")
func runtime_test_outer_with_context_delay(_ continuation: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    let label = kk_coroutine_state_enter(continuation, runtimeOuterWithContextFunctionID)
    if label == 0 {
        _ = kk_coroutine_state_set_label(continuation, 1)
        let blockContinuation = kk_coroutine_continuation_new(runtimeWithContextSlowFunctionID)
        let entryRaw = unsafeBitCast(
            runtime_test_with_context_slow_delay as RuntimeTestSuspendEntry,
            to: Int.self
        )
        let result = kk_with_context(kk_dispatcher_default(), entryRaw, blockContinuation)
        if result == Int(bitPattern: kk_coroutine_suspended()) {
            return result
        }
        _ = kk_coroutine_state_set_completion(continuation, result)
    }
    let completedValue = kk_coroutine_state_get_completion(continuation)
    outThrown?.pointee = 0
    return kk_coroutine_state_exit(continuation, completedValue)
}

// A user symbol sharing the helper name prefix must remain visible.
@inline(never)
private func runtimeLaunchLazyUserBody(_ entryRaw: Int, _ functionID: Int, withContinuation: Bool) -> Int {
    withContinuation
        ? kk_kxmini_launch_lazy_with_cont(entryRaw, kk_coroutine_continuation_new(functionID))
        : kk_kxmini_launch_lazy(entryRaw, functionID)
}

private func resetRuntimeCoroutineStateTestState() {
    runtimeCoroutineTestState.reset()
}

// Serialized: these cases block libdispatch worker threads while waiting on
// coroutine resumers, so running them concurrently starves the global pool.
@Suite(.serialized, .runtimeIsolation(.gcOnly, resetAdditionalState: resetRuntimeCoroutineStateTestState))
struct RuntimeCoroutineStateTests {
    @Test func testContinuationStoresAndLoadsSpillSlotsAndCompletion() {
        let continuation = kk_coroutine_continuation_new(42)
        defer { _ = kk_coroutine_state_exit(continuation, 0) }

        #expect(kk_coroutine_state_enter(continuation, 42) == 0)

        #expect(kk_coroutine_state_set_spill(continuation, 0, 111) == 111)
        #expect(kk_coroutine_state_set_spill(continuation, 2, 333) == 333)
        #expect(kk_coroutine_state_get_spill(continuation, 0) == 111)
        #expect(kk_coroutine_state_get_spill(continuation, 1) == 0)
        #expect(kk_coroutine_state_get_spill(continuation, 2) == 333)

        #expect(kk_coroutine_state_set_completion(continuation, 777) == 777)
        #expect(kk_coroutine_state_get_completion(continuation) == 777)
    }

    @Test func testStateEnterResetsCompletionAndSpillsWhenFunctionChanges() {
        let continuation = kk_coroutine_continuation_new(7)
        defer { _ = kk_coroutine_state_exit(continuation, 0) }

        _ = kk_coroutine_state_set_label(continuation, 5)
        _ = kk_coroutine_state_set_spill(continuation, 0, 91)
        _ = kk_coroutine_state_set_completion(continuation, 123)

        #expect(kk_coroutine_state_enter(continuation, 7) == 5)
        #expect(kk_coroutine_state_enter(continuation, 8) == 0)
        #expect(kk_coroutine_state_get_spill(continuation, 0) == 0)
        #expect(kk_coroutine_state_get_completion(continuation) == 0)
    }

    @Test func testKxMiniRunBlockingResumesDelayedSuspendEntry() {
        let entryRaw = unsafeBitCast(
            runtime_test_suspend_with_delay as RuntimeTestSuspendEntry,
            to: Int.self
        )
        let result = kk_kxmini_run_blocking(entryRaw, runtimeKxMiniDelayFunctionID, nil)
        #expect(result == 42)
    }

    @Test func testKxMiniLaunchRunsSuspendEntryAsynchronously() {
        let launchBaseline = runtimeCoroutineTestState.launchEventCountSnapshot()
        let entryRaw = unsafeBitCast(
            runtime_test_suspend_launch as RuntimeTestSuspendEntry,
            to: Int.self
        )
        // launch now returns a job handle (non-zero) for structured concurrency
        let jobHandle = kk_kxmini_launch(entryRaw, runtimeKxMiniLaunchFunctionID)
        #expect(jobHandle != 0)
        #expect(runtimeCoroutineTestState.waitForLaunchEvent(after: launchBaseline, timeout: 1.0),
            "Expected launched coroutine to record a launch event."
        )
        #expect(kk_job_join(jobHandle, 0) == 7)
    }

    @Test(arguments: [false, true], ["success", "failure", "cancel"])
    func lazyLaunchEntriesPreserveDeferredStartAndParentAttachment(
        withContinuation: Bool, outcome: String
    ) throws {
        let savedState = RuntimeContinuationState.current
        let savedScope = RuntimeCoroutineScope.current
        let savedJob = RuntimeJobHandle.current
        RuntimeContinuationState.current = nil
        RuntimeCoroutineScope.current = nil
        RuntimeJobHandle.current = nil
        let scope = RuntimeCoroutineScope()
        let parent = scope.installJob()
        RuntimeCoroutineScope.current = scope
        RuntimeJobHandle.current = parent
        defer {
            RuntimeContinuationState.current = savedState
            RuntimeCoroutineScope.current = savedScope
            RuntimeJobHandle.current = savedJob
        }

        let baseline = runtimeCoroutineTestState.launchEventCountSnapshot()
        launchFailureProbe.record(result: 0, thrown: 0)
        let successEntry: RuntimeTestSuspendEntry = { continuation, outThrown in
            let captured = kk_coroutine_launcher_arg_get(continuation, 0)
            runtimeCoroutineTestState.recordLaunchEvent()
            outThrown?.pointee = 0
            return kk_coroutine_state_exit(continuation, Int(captured) + 7)
        }
        let failureEntry: RuntimeTestSuspendEntry = { _, outThrown in
            runtimeCoroutineTestState.recordLaunchEvent()
            let thrown = runtimeAllocateThrowable(message: "lazy launch fixture")
            launchFailureProbe.record(result: 0, thrown: thrown)
            outThrown?.pointee = thrown
            return 0
        }
        let entryRaw = unsafeBitCast(outcome == "failure" ? failureEntry : successEntry, to: Int.self)
        let functionID = 9130
        let providedContinuation = withContinuation ? kk_coroutine_continuation_new(functionID) : 0
        let providedState = runtimeContinuationState(from: providedContinuation)
        if withContinuation {
            _ = kk_coroutine_launcher_arg_set(providedContinuation, 0, 63)
        }
        let handle = withContinuation
            ? kk_kxmini_launch_lazy_with_cont(entryRaw, providedContinuation)
            : kk_kxmini_launch_lazy(entryRaw, functionID)
        let job = try #require(runtimeJobHandle(from: handle))
        defer {
            if !job.completedSnapshot() { _ = kk_job_cancel(handle) }
            if job.completedSnapshot() { _ = scope.waitForChildren(releaseOriginalHandles: false) }
        }
        let state = try #require(job.continuationState)
        #expect(state.functionID == Int64(functionID))
        if withContinuation { #expect(state === providedState) }
        #expect(state.scope === scope)
        #expect(state.jobHandle === job)
        #expect(job.parentSnapshot() === parent)
        #expect(parent.registeredChildrenSnapshot() == [handle])
        #expect(kk_job_is_active(handle) == 0)
        #expect(runtimeCoroutineTestState.launchEventCountSnapshot() == baseline)

        let completed = DispatchSemaphore(value: 0)
        job.addJoinResumer { _ in completed.signal() }
        if outcome == "cancel" {
            _ = kk_job_cancel(handle)
            #expect(kk_job_start(handle) == 0)
            try #require(completed.wait(timeout: .now() + 2) == .success)
            #expect(kk_job_is_cancelled(handle) == 1)
            #expect(runtimeCoroutineTestState.launchEventCountSnapshot() == baseline)
            _ = kk_job_join(handle, 0)
            #expect(scope.childFailureSnapshot() == 0)
        } else {
            #expect(kk_job_start(handle) == 1)
            #expect(kk_job_start(handle) == 0)
            try #require(completed.wait(timeout: .now() + 2) == .success)
            let result = kk_job_join(handle, 0)
            if outcome == "failure" {
                let thrown = launchFailureProbe.thrown
                try #require(thrown != 0)
                #expect(result == thrown)
                #expect(kk_job_is_failed(handle) == 1)
                #expect(scope.childFailureSnapshot() == thrown)
            } else {
                #expect(result == (withContinuation ? 70 : 7))
                #expect(scope.childFailureSnapshot() == 0)
            }
            #expect(runtimeCoroutineTestState.launchEventCountSnapshot() == baseline + 1)
        }
        #expect(kk_job_is_completed(handle) == 1)
    }

    @Test(arguments: [false, true])
    func lazyLaunchCreationTraceHidesInternalHelper(withContinuation: Bool) throws {
        let previousCreation = kk_debug_probes_get_creation_stack_traces()
        let previousSanitize = kk_debug_probes_get_sanitize_stack_traces()
        _ = kk_debug_probes_install()
        defer {
            _ = kk_debug_probes_uninstall()
            _ = kk_debug_probes_set_creation_stack_traces(previousCreation)
            _ = kk_debug_probes_set_sanitize_stack_traces(previousSanitize)
        }
        _ = kk_debug_probes_set_creation_stack_traces(1)
        let entry: RuntimeTestSuspendEntry = { continuation, outThrown in
            outThrown?.pointee = 0
            return kk_coroutine_state_exit(continuation, 7)
        }
        let entryRaw = unsafeBitCast(entry, to: Int.self)
        let functionID = 9131
        let handle = runtimeLaunchLazyUserBody(entryRaw, functionID, withContinuation: withContinuation)
        defer { _ = kk_job_cancel(handle) }

        func frames(sanitize: Int) throws -> [String] {
            _ = kk_debug_probes_set_sanitize_stack_traces(sanitize)
            let snapshot = kk_debug_probes_snapshot_create()
            defer { _ = kk_debug_probes_snapshot_release(snapshot) }
            try #require(kk_debug_probes_snapshot_count(snapshot) == 1)
            return try (0..<kk_debug_probes_snapshot_creation_trace_count(snapshot, 0)).map {
                try #require(runtimeStringFromRaw(kk_debug_probes_snapshot_creation_trace_at(snapshot, 0, $0)))
            }
        }
        let raw = try frames(sanitize: 0)
        let sanitized = try frames(sanitize: 1)
        #expect(!raw.isEmpty)
        #expect(!sanitized.isEmpty)
        #expect(!raw.contains { $0.contains("runtimeEnqueueEagerLaunch") })
        let helperFrames = raw.filter {
            $0.contains("runtimeLaunchLazy") && !$0.contains("runtimeLaunchLazyUserBody")
        }
        let userFrames = raw.filter { $0.contains("runtimeLaunchLazyUserBody") }
        #if os(macOS)
        // The debug test executable resolves local Swift symbols on Darwin.
        #expect(!helperFrames.isEmpty)
        #expect(!userFrames.isEmpty)
        #endif
        #expect(helperFrames.allSatisfy { !sanitized.contains($0) })
        #expect(userFrames.allSatisfy { sanitized.contains($0) })
        #expect(sanitized.allSatisfy { raw.contains($0) })
    }

    @Test func testKxMiniAsyncReturnsAwaitableHandle() {
        let entryRaw = unsafeBitCast(
            runtime_test_suspend_async as RuntimeTestSuspendEntry,
            to: Int.self
        )
        let handle = kk_kxmini_async(entryRaw, runtimeKxMiniAsyncFunctionID)
        #expect(handle != 0)
        #expect(kk_kxmini_async_await(handle, 0) == 73)
    }

    @Test func testAwaitPropagatesExceptionFromAlreadyCompletedTask() {
        let task = RuntimeAsyncTask()
        let taskPtr = UnsafeMutableRawPointer(Unmanaged.passRetained(task).toOpaque())
        defer { Unmanaged<RuntimeAsyncTask>.fromOpaque(taskPtr).release() }
        let handle = Int(bitPattern: taskPtr)

        let throwable = runtimeAllocateThrowable(message: "child-fail")
        task.completeExceptionally(with: throwable)

        let callerContinuation = kk_coroutine_continuation_new(9110)
        defer { _ = kk_coroutine_state_exit(callerContinuation, 0) }

        let awaited = kk_kxmini_async_await(handle, callerContinuation)

        #expect(awaited == Int(bitPattern: kk_coroutine_suspended()),
            "Awaiting an already-failed task must hand control back to the resume label."
        )
        #expect(kk_coroutine_state_get_thrown_exception(callerContinuation) == throwable,
            "The child failure must be published on the caller state instead of being swallowed."
        )
    }

    @Test func testAwaitReturnsResultDirectlyForAlreadyCompletedTask() {
        let task = RuntimeAsyncTask()
        let taskPtr = UnsafeMutableRawPointer(Unmanaged.passRetained(task).toOpaque())
        defer { Unmanaged<RuntimeAsyncTask>.fromOpaque(taskPtr).release() }
        let handle = Int(bitPattern: taskPtr)
        task.complete(with: 55)

        let callerContinuation = kk_coroutine_continuation_new(9111)
        defer { _ = kk_coroutine_state_exit(callerContinuation, 0) }

        #expect(kk_kxmini_async_await(handle, callerContinuation) == 55)
        #expect(kk_coroutine_state_get_thrown_exception(callerContinuation) == 0)
    }

    @Test
    func testSourceCancellationSubclassIsRecognizedAsCancellationException() {
        let base = runtimeStableNominalTypeID(fqName: "kotlin.coroutines.cancellation.CancellationException")
        let middle = runtimeStableNominalTypeID(fqName: "runtime.tests.SourceCancellation")
        let leaf = runtimeStableNominalTypeID(fqName: "runtime.tests.SourceCancellationChild")
        runtimeRegisterTypeEdge(childTypeID: middle, parentTypeID: base)
        runtimeRegisterTypeEdge(childTypeID: leaf, parentTypeID: middle)
        let instance = kk_object_new(0, Int(leaf))
        #expect(kk_is_cancellation_exception(instance) == 1)
        _ = runtimeReleaseObject(instance)
    }

    @Test
    func testSourceFailureSubclassIsNotRecognizedAsCancellationException() {
        let base = runtimeStableNominalTypeID(fqName: "kotlin.Throwable")
        let middle = runtimeStableNominalTypeID(fqName: "runtime.tests.SourceFailure")
        let leaf = runtimeStableNominalTypeID(fqName: "runtime.tests.SourceFailureChild")
        runtimeRegisterTypeEdge(childTypeID: middle, parentTypeID: base)
        runtimeRegisterTypeEdge(childTypeID: leaf, parentTypeID: middle)
        let instance = kk_object_new(0, Int(leaf))
        #expect(kk_is_cancellation_exception(instance) == 0)
        _ = runtimeReleaseObject(instance)
    }

    @Test func testCaughtSuspendFailureDoesNotEscapeNextDelay() {
        let entry: RuntimeTestSuspendEntry = { continuation, outThrown in
            guard let state = runtimeContinuationState(from: continuation) else { return 0 }
            switch state.label {
            case 0:
                let child: RuntimeTestSuspendEntry = { _, thrown in
                    thrown?.pointee = runtimeAllocateThrowable(message: "caught child")
                    return 0
                }
                state.label = 1
                return kk_coroutine_call_direct_suspend(
                    unsafeBitCast(child, to: Int.self),
                    kk_coroutine_continuation_new(9121), continuation
                )
            case 1:
                guard kk_coroutine_state_get_thrown_exception(continuation) != 0 else {
                    outThrown?.pointee = runtimeAllocateThrowable(message: "missing child failure")
                    return 0
                }
                state.label = 2
                return kk_kxmini_delay(1, continuation)
            default:
                outThrown?.pointee = kk_coroutine_state_get_thrown_exception(continuation)
                return 42
            }
        }
        var thrown = 0
        let result = runSuspendEntryLoop(
            entryPointRaw: unsafeBitCast(entry, to: Int.self), functionID: 9120, outThrown: &thrown
        )
        #expect(result == 42)
        #expect(thrown == 0)
    }

    @Test func testSchedulerWordABITracksLongClockValues() {
        let scope = kk_coroutine_scope_new()
        // Pop the entered scope as well as releasing its handle. Leaving its
        // test scheduler ambient strands later launches in the virtual queue.
        defer { _ = kk_coroutine_scope_wait(scope) }
        let scheduler = kk_test_scope_scheduler(scope)
        let currentTime: (Int) -> Int = kk_test_scheduler_current_time
        let scopeTime: (Int) -> Int = kk_test_scope_current_time
        let advance: (Int, Int) -> Int = kk_test_scheduler_advance_time_by
        #expect(currentTime(scheduler) == 0)
        let delta = 4_294_967_296
        _ = advance(scheduler, delta)
        #expect(currentTime(scheduler) == delta)
        #expect(scopeTime(scope) == delta)
    }

    @Test func testDirectSuspendCallReturnsImmediateChildResult() throws {
        let callerContinuation = kk_coroutine_continuation_new(9108)
        defer { _ = kk_coroutine_state_exit(callerContinuation, 0) }
        let callerState = try #require(runtimeContinuationState(from: callerContinuation))
        let taskKey = RuntimeCoroutineScopeTaskKey.currentTaskKey
        let previousState = RuntimeContinuationState.current
        let previousJob = RuntimeJobHandle.current
        defer {
            RuntimeContinuationState.installState(previousState, forTask: taskKey)
            RuntimeJobHandle.current = previousJob
        }
        let job = RuntimeJobHandle()
        RuntimeContinuationState.current = callerState
        RuntimeJobHandle.current = job
        let childContinuation = kk_coroutine_continuation_new(9109)
        let entryRaw = unsafeBitCast(
            runtime_test_direct_suspend_immediate as RuntimeTestSuspendEntry,
            to: Int.self
        )

        let result = kk_coroutine_call_direct_suspend(
            entryRaw,
            childContinuation,
            callerContinuation
        )

        #expect(result == 123)
        #expect(result != Int(bitPattern: kk_coroutine_suspended()))
        #expect(kk_coroutine_state_get_completion(callerContinuation) == 123)
        #expect(RuntimeCoroutineScopeTaskKey.currentTaskKey == taskKey)
        #expect(RuntimeContinuationState.current === callerState)
        #expect(RuntimeJobHandle.current === job)
    }

    @Test func testLauncherArgSetAndGetRoundTrips() {
        let continuation = kk_coroutine_continuation_new(5000)
        defer { _ = kk_coroutine_state_exit(continuation, 0) }

        #expect(kk_coroutine_launcher_arg_set(continuation, 0, 42) == 42)
        #expect(kk_coroutine_launcher_arg_set(continuation, 1, 99) == 99)
        #expect(kk_coroutine_launcher_arg_get(continuation, 0) == 42)
        #expect(kk_coroutine_launcher_arg_get(continuation, 1) == 99)
        #expect(kk_coroutine_launcher_arg_get(continuation, 2) == 0)
    }

    @Test func testLauncherArgsSurviveStateEnterReset() {
        let continuation = kk_coroutine_continuation_new(5001)
        defer { _ = kk_coroutine_state_exit(continuation, 0) }

        _ = kk_coroutine_launcher_arg_set(continuation, 0, 77)
        #expect(kk_coroutine_state_enter(continuation, 5001) == 0)
        _ = kk_coroutine_state_enter(continuation, 9999)
        #expect(kk_coroutine_launcher_arg_get(continuation, 0) == 77)
    }

    @Test func testRunBlockingWithContPassesArgsThroughLauncherArgs() {
        let functionID = 5002
        let continuation = kk_coroutine_continuation_new(functionID)
        _ = kk_coroutine_launcher_arg_set(continuation, 0, 32)

        let entryRaw = unsafeBitCast(
            runtime_test_suspend_with_arg as RuntimeTestSuspendEntry,
            to: Int.self
        )
        let result = kk_kxmini_run_blocking_with_cont(entryRaw, continuation, nil)
        #expect(result == 42)
    }

    @Test func testBorrowedJobCancellationWakesAsyncDelayLoop() throws {
        let taskKey = RuntimeCoroutineScopeTaskKey.currentTaskKey
        let previousJob = RuntimeJobHandle.current
        let previousState = RuntimeContinuationState.current
        let previousScope = RuntimeCoroutineScope.current
        let previousLoop = RuntimeEventLoop.current
        RuntimeEventLoop.current = nil
        defer {
            RuntimeCoroutineScopeTaskKey.installKey(taskKey)
            RuntimeJobHandle.current = previousJob
            RuntimeContinuationState.current = previousState
            RuntimeCoroutineScope.current = previousScope
            RuntimeEventLoop.current = previousLoop
        }
        let continuation = kk_coroutine_continuation_new(9240)
        let state = try #require(runtimeContinuationState(from: continuation))
        let job = RuntimeJobHandle()
        job.markStarted()
        state.jobHandle = job
        // Boxed launcher thunks borrow the Job without replacing its primary
        // continuation. Their event-loop driver uses an asynchronous callback.
        #expect(job.continuationState == nil)
        let entry: RuntimeTestSuspendEntry = { continuation, outThrown in
            if kk_coroutine_state_enter(continuation, 9240) == 0 {
                _ = kk_coroutine_state_set_label(continuation, 1)
                return kk_kxmini_delay(60_000, continuation)
            }
            if kk_coroutine_check_cancellation(continuation, outThrown) != 0 {
                return 0
            }
            return kk_coroutine_state_exit(continuation, 42)
        }
        let completed = DispatchSemaphore(value: 0)
        let probe = ResumerProbe()
        _ = runSuspendEntryLoopWithContinuation(
            entryPointRaw: unsafeBitCast(entry, to: Int.self),
            continuation: continuation,
            onCompletion: { result, thrown, _ in
                probe.record(result: result, thrown: thrown)
                completed.signal()
            }
        )
        #expect(!probe.fired)
        _ = job.cancel()
        let woke = completed.wait(timeout: .now() + 2.0) == .success
        #expect(woke, "the borrowed continuation must wake before its delay expires")
        if !woke {
            // Release the suspended test body even when the regression fails.
            state.signalResume(isCancellation: true)
            #expect(completed.wait(timeout: .now() + 2.0) == .success)
        }
        #expect(probe.result == 0)
        #expect(kk_is_cancellation_exception(probe.thrown) == 1)
        #expect(job.continuationState == nil)
        _ = job.complete(with: 0)
    }

    @Test(arguments: [false, true])
    func testPrimaryChildCancellationDoesNotResumeFollowingNonCancellableSuspend(inlineResume: Bool) throws {
        let taskKey = RuntimeCoroutineScopeTaskKey.currentTaskKey
        let previousJob = RuntimeJobHandle.current
        let previousState = RuntimeContinuationState.current
        let previousScope = RuntimeCoroutineScope.current
        let previousLoop = RuntimeEventLoop.current
        RuntimeEventLoop.current = nil
        defer {
            RuntimeCoroutineScopeTaskKey.installKey(taskKey)
            RuntimeJobHandle.current = previousJob
            RuntimeContinuationState.current = previousState
            RuntimeCoroutineScope.current = previousScope
            RuntimeEventLoop.current = previousLoop
        }
        let continuation = kk_coroutine_continuation_new(9242)
        let child = try #require(runtimeContinuationState(from: continuation))
        child.resumesInline = inlineResume
        let primary = RuntimeContinuationState(functionID: 9243)
        let job = RuntimeJobHandle()
        job.markStarted()
        job.continuationState = primary
        child.jobHandle = job
        primary.bindSuspendedCallChild(child)
        defer { primary.unbindSuspendedCallChild(child) }
        let parked = DispatchSemaphore(value: 0)
        let parkedRaw = runtimeRegisterObject(parked)
        defer { _ = runtimeReleaseObject(parkedRaw) }
        _ = kk_coroutine_launcher_arg_set(continuation, 0, Int64(parkedRaw))
        // Delay the supplemental handler until the primary wake has already
        // reached the child's next, deliberately non-cancellable suspension.
        _ = job.addCompletionHandler(onCancelling: true) { _ in
            #expect(parked.wait(timeout: .now() + 2.0) == .success)
        }
        let entry: RuntimeTestSuspendEntry = { continuation, _ in
            let label = kk_coroutine_state_enter(continuation, 9242)
            if label == 0 {
                _ = kk_coroutine_state_set_label(continuation, 1)
                return kk_kxmini_delay(60_000, continuation)
            }
            if label == 1 {
                _ = kk_coroutine_state_set_label(continuation, 2)
                let raw = kk_coroutine_launcher_arg_get(continuation, 0)
                Unmanaged<DispatchSemaphore>.fromOpaque(UnsafeRawPointer(bitPattern: Int(raw))!)
                    .takeUnretainedValue().signal()
                return Int(bitPattern: kk_coroutine_suspended())
            }
            return kk_coroutine_state_exit(continuation, 42)
        }
        let completed = DispatchSemaphore(value: 0)
        let probe = ResumerProbe()
        _ = runSuspendEntryLoopWithContinuation(
            entryPointRaw: unsafeBitCast(entry, to: Int.self), continuation: continuation,
            onCompletion: { result, thrown, _ in
                probe.record(result: result, thrown: thrown)
                completed.signal()
            }
        )
        _ = job.cancel()
        #expect(RuntimeCoroutineScopeTaskKey.currentTaskKey == taskKey)
        #expect(RuntimeJobHandle.current === previousJob)
        #expect(RuntimeContinuationState.current === previousState)
        #expect(RuntimeCoroutineScope.current === previousScope)
        #expect(completed.wait(timeout: .now() + 0.1) == .timedOut,
            "one cancellation must not resume the child's next suspension")
        child.signalResume()
        #expect(completed.wait(timeout: .now() + 2.0) == .success)
        #expect(probe.result == 42)
        #expect(probe.thrown == 0)
        _ = job.complete(with: 0)
    }

    @Test func testSuspendFunctionValuePreservesClosureReceiverAndArgument() throws {
        let entry: RuntimeTestSuspendEntry = { continuation, outThrown in
            outThrown?.pointee = 0
            let closure = kk_coroutine_launcher_arg_get(continuation, 0)
            let receiver = kk_coroutine_launcher_arg_get(continuation, 1)
            let argument = kk_coroutine_launcher_arg_get(continuation, 2)
            return kk_coroutine_state_exit(continuation, Int(closure + receiver + argument))
        }
        let entryRaw = unsafeBitCast(entry, to: Int.self)
        let function = kk_suspend_function_create(0, 10, 2, entryRaw)
        let caller = kk_coroutine_continuation_new(9210)
        defer { _ = kk_coroutine_state_exit(caller, 0) }
        let state = try #require(runtimeContinuationState(from: caller))
        state.thrownException = runtimeAllocateThrowable(message: "stale")
        var thrown = 0

        #expect(kk_suspend_function_invoke_2(function, 20, 12, caller, &thrown) == 42)
        #expect(thrown == 0)
        #expect(state.thrownException == 0)
        #expect(state.completion == 42)
        #expect(kk_suspend_function_invoke_2(function, 20, 12, 0, &thrown) == 42)
        #expect(thrown == 0)
    }

    @Test func testSuspendFunctionValueRelaysAsynchronousCompletion() throws {
        let entry: RuntimeTestSuspendEntry = { continuation, outThrown in
            if kk_coroutine_state_enter(continuation, 9211) == 0 {
                _ = kk_coroutine_state_set_label(continuation, 1)
                return kk_kxmini_delay(100, continuation)
            }
            outThrown?.pointee = 0
            return kk_coroutine_state_exit(continuation, 42)
        }
        let entryRaw = unsafeBitCast(entry, to: Int.self)
        let function = kk_suspend_function_create(0, 0, 0, entryRaw)
        let caller = kk_coroutine_continuation_new(9211)
        defer { _ = kk_coroutine_state_exit(caller, 0) }
        let state = try #require(runtimeContinuationState(from: caller))
        let resumed = DispatchSemaphore(value: 0)
        let probe = ResumerProbe()
        state.installResumeContinuation {
            probe.record(result: Int(state.completion), thrown: state.thrownException)
            resumed.signal()
        }
        var thrown = 0

        #expect(kk_suspend_function_invoke_0(function, caller, &thrown) == Int(bitPattern: kk_coroutine_suspended()))
        #expect(thrown == 0)
        #expect(resumed.wait(timeout: .now() + 2) == .success)
        #expect(probe.result == 42)
        #expect(probe.thrown == 0)
    }

    @Test func testSuspendFunctionValueRejectsInvalidArityAndNull() {
        let entryRaw = unsafeBitCast(runtime_test_direct_suspend_immediate as RuntimeTestSuspendEntry, to: Int.self)
        let function = kk_suspend_function_create(0, 0, 2, entryRaw)
        var thrown = 0
        #expect(kk_suspend_function_invoke_0(function, 0, &thrown) == 0)
        #expect(thrown != 0)
        #expect(kk_suspend_function_invoke_0(0, 0, &thrown) == 0)
        #expect(thrown != 0)
    }

    @Test func testSuspendFunctionValueSupportsLegacySynchronousBoxes() {
        let body: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { closure, value, thrown in
            thrown?.pointee = 0
            return closure + value
        }
        var thrown = 0
        let function = kk_function_create_1(unsafeBitCast(body, to: Int.self), 10, &thrown)
        #expect(kk_suspend_function_invoke(function, 32, 0, &thrown) == 42)
        #expect(thrown == 0)
    }

    // A suspend function value reached through the plain `FunctionN.invoke` ABI
    // (e.g. `deferreds.map { it.await() }`, where `await` arrives as a suspend
    // box behind a non-suspend `(T) -> R` parameter) cannot hand
    // COROUTINE_SUSPENDED to its caller — `map` would collect the sentinel as a
    // list element. The invoke must drain the body and return its final value.
    @Test func testPlainFunctionInvokeDrivesSuspendingBoxToCompletion() {
        let entry: RuntimeTestSuspendEntry = { continuation, outThrown in
            if kk_coroutine_state_enter(continuation, 9220) == 0 {
                _ = kk_coroutine_state_set_label(continuation, 1)
                return kk_kxmini_delay(1, continuation)
            }
            outThrown?.pointee = 0
            let argument = kk_coroutine_launcher_arg_get(continuation, 1)
            return kk_coroutine_state_exit(continuation, Int(argument) + 1)
        }
        let entryRaw = unsafeBitCast(entry, to: Int.self)
        let function = kk_suspend_function_create(0, 0, 1, entryRaw)
        var thrown = 0

        let result = kk_function_invoke(function, 8, &thrown)

        #expect(thrown == 0)
        #expect(result == 9)
        #expect(result != Int(bitPattern: kk_coroutine_suspended()))
    }

    // KUU-3808 / KT-66098: through the erased non-suspend `FunctionN` view of a
    // suspend function value, the completion continuation occupies the last
    // argument slot. A synchronously completing body returns its bare result;
    // a body that really suspends returns COROUTINE_SUSPENDED and the
    // completion receives the eventual result through its resume channel.
    @Test func testFunctionInvokeWithExplicitContinuationRunsSuspendBody() {
        let entry: RuntimeTestSuspendEntry = { continuation, outThrown in
            outThrown?.pointee = 0
            let closure = kk_coroutine_launcher_arg_get(continuation, 0)
            let argument = kk_coroutine_launcher_arg_get(continuation, 1)
            return kk_coroutine_state_exit(continuation, Int(closure + argument))
        }
        let entryRaw = unsafeBitCast(entry, to: Int.self)
        let function = kk_suspend_function_create(0, 10, 1, entryRaw)
        let completion = kk_coroutine_continuation_new(9221)
        defer { _ = kk_coroutine_state_exit(completion, 0) }
        var thrown = 0

        // Function2 view: `invoke(arg, continuation)` on a `suspend (Int) -> Int` box.
        #expect(kk_function_invoke_2(function, 32, completion, &thrown) == 42)
        #expect(thrown == 0)

        // A non-continuation last argument is a cast failure, not an invoke.
        #expect(kk_function_invoke_2(function, 32, 5, &thrown) == 0)
        #expect(thrown != 0)
    }

    @Test func testFunctionInvokeWithExplicitContinuationDeliversAfterSuspension() throws {
        let entry: RuntimeTestSuspendEntry = { continuation, outThrown in
            if kk_coroutine_state_enter(continuation, 9222) == 0 {
                _ = kk_coroutine_state_set_label(continuation, 1)
                return kk_kxmini_delay(1, continuation)
            }
            outThrown?.pointee = 0
            let argument = kk_coroutine_launcher_arg_get(continuation, 1)
            return kk_coroutine_state_exit(continuation, Int(argument) + 1)
        }
        let entryRaw = unsafeBitCast(entry, to: Int.self)
        let function = kk_suspend_function_create(0, 0, 1, entryRaw)
        let completion = kk_coroutine_continuation_new(9222)
        defer { _ = kk_coroutine_state_exit(completion, 0) }
        let completionState = try #require(runtimeContinuationState(from: completion))
        let resumed = DispatchSemaphore(value: 0)
        let probe = ResumerProbe()
        completionState.installResumeContinuation {
            probe.record(
                result: Int(completionState.completion), thrown: completionState.thrownException
            )
            resumed.signal()
        }
        var thrown = 0

        #expect(kk_function_invoke_2(function, 41, completion, &thrown)
            == Int(bitPattern: kk_coroutine_suspended()))
        #expect(thrown == 0)
        #expect(resumed.wait(timeout: .now() + 2) == .success)
        #expect(probe.result == 42)
        #expect(probe.thrown == 0)
    }

    @Test func testCoroutineScopeIgnoresIndependentlyCancelledChild() {
        let scope = kk_coroutine_scope_new()
        let job = RuntimeJobHandle()
        job.markStarted()
        let handle = runtimeRegisterObject(job)
        _ = kk_coroutine_scope_register_child(scope, handle)
        #expect(job.cancel())
        #expect(job.completeExceptionally(with: runtimeAllocateCancellationException(message: "child cancelled")))
        #expect(kk_coroutine_scope_wait(scope) == runtimeNullSentinelInt)
    }

    @Test func testDirectSuspendCallPreservesFlowCollectionContext() throws {
        let caller = kk_coroutine_continuation_new(9212)
        let child = kk_coroutine_continuation_new(9213)
        defer { _ = kk_coroutine_state_exit(caller, 0) }
        let callerState = try #require(runtimeContinuationState(from: caller))
        let childState = try #require(runtimeContinuationState(from: child))
        callerState.flowCollectContext = RuntimeFlowCollectContext()
        let entryRaw = unsafeBitCast(runtime_test_direct_suspend_immediate as RuntimeTestSuspendEntry, to: Int.self)
        #expect(kk_coroutine_call_direct_suspend(entryRaw, child, caller) == 123)
        #expect(childState.flowCollectContext === callerState.flowCollectContext)
    }

    @Test func testNestedSuspendCallForwardsPendingAndCancellationWakeups() throws {
        let caller = kk_coroutine_continuation_new(9214)
        let child = kk_coroutine_continuation_new(9215)
        defer {
            _ = kk_coroutine_state_exit(caller, 0)
            _ = kk_coroutine_state_exit(child, 0)
        }
        let callerState = try #require(runtimeContinuationState(from: caller))
        let childState = try #require(runtimeContinuationState(from: child))
        let childResumed = DispatchSemaphore(value: 0)
        let callerResumed = DispatchSemaphore(value: 0)

        callerState.signalResume()
        callerState.bindSuspendedCallChild(childState)
        callerState.installResumeContinuation { callerResumed.signal() }
        childState.installResumeContinuation { childResumed.signal() }
        #expect(childResumed.wait(timeout: .now() + 1) == .success)
        #expect(callerResumed.wait(timeout: .now()) == .timedOut)

        childState.installResumeContinuation { childResumed.signal() }
        callerState.signalResume()
        #expect(childResumed.wait(timeout: .now() + 1) == .success)
        #expect(callerResumed.wait(timeout: .now()) == .timedOut)

        callerState.unbindSuspendedCallChild(childState)
        callerState.signalResume()
        #expect(callerResumed.wait(timeout: .now() + 1) == .success)
    }

    @Test func testLaunchWithContRunsAsynchronously() {
        let launchBaseline = runtimeCoroutineTestState.launchEventCountSnapshot()
        let functionID = 5003
        let continuation = kk_coroutine_continuation_new(functionID)
        _ = kk_coroutine_launcher_arg_set(continuation, 0, 0)

        let entryRaw = unsafeBitCast(
            runtime_test_suspend_launch as RuntimeTestSuspendEntry,
            to: Int.self
        )
        // launch_with_cont now returns a job handle (non-zero) for structured concurrency
        let jobHandle = kk_kxmini_launch_with_cont(entryRaw, continuation)
        #expect(jobHandle != 0)
        #expect(runtimeCoroutineTestState.waitForLaunchEvent(after: launchBaseline, timeout: 1.0),
            "Expected launched continuation to record a launch event."
        )
        #expect(kk_job_join(jobHandle, 0) == 7)
    }

    @Test func testCoroutineScopeLaunchWithContForwardsCaptureArgs() {
        // BUG-049: a capturing suspend lambda launched via CoroutineScope.launch must
        // thread its captured outer variables through the launcher continuation.
        let scopeHandle = kk_coroutine_scope_new()
        #expect(scopeHandle != 0)

        let functionID = 5008
        let continuation = kk_coroutine_continuation_new(functionID)
        _ = kk_coroutine_launcher_arg_set(continuation, 0, 63)

        let entryRaw = unsafeBitCast(
            runtime_test_suspend_with_arg as RuntimeTestSuspendEntry,
            to: Int.self
        )
        let jobHandle = kk_coroutine_scope_launch_with_cont(scopeHandle, entryRaw, continuation)
        #expect(jobHandle != 0)
        // runtime_test_suspend_with_arg returns launcherArg(0) + 10 == 73.
        #expect(kk_job_join(jobHandle, 0) == 73)
        #expect(kk_coroutine_scope_wait(scopeHandle) == runtimeNullSentinelInt)
    }

    @Test func testAsyncWithContReturnsAwaitableResult() {
        let functionID = 5004
        let continuation = kk_coroutine_continuation_new(functionID)
        _ = kk_coroutine_launcher_arg_set(continuation, 0, 63)

        let entryRaw = unsafeBitCast(
            runtime_test_suspend_with_arg as RuntimeTestSuspendEntry,
            to: Int.self
        )
        let handle = kk_kxmini_async_with_cont(entryRaw, continuation)
        #expect(handle != 0)
        #expect(kk_kxmini_async_await(handle, 0) == 73)
    }

    @Test func testRunBlockingWithContInvalidEntryDoesNotCrash() {
        let continuation = kk_coroutine_continuation_new(5005)
        _ = kk_coroutine_launcher_arg_set(continuation, 0, 123)
        _ = kk_kxmini_run_blocking_with_cont(0, continuation, nil)
    }

    @Test func testLaunchWithContInvalidEntryDoesNotCrash() {
        let continuation = kk_coroutine_continuation_new(5006)
        _ = kk_coroutine_launcher_arg_set(continuation, 0, 0)
        _ = kk_kxmini_launch_with_cont(0, continuation)
    }

    @Test func testAsyncWithContInvalidEntryDoesNotCrash() {
        let continuation = kk_coroutine_continuation_new(5007)
        _ = kk_coroutine_launcher_arg_set(continuation, 0, 1)
        _ = kk_kxmini_async_with_cont(0, continuation)
    }

    // MARK: - Structured Concurrency (P5-89)

    @Test func testCoroutineScopeNewAndWaitLifecycle() {
        let scopeHandle = kk_coroutine_scope_new()
        #expect(scopeHandle != 0)
        // Scope with no children should complete immediately; wait returns the
        // nullable-Throwable null sentinel (not raw 0) when there is no failure.
        #expect(kk_coroutine_scope_wait(scopeHandle) == runtimeNullSentinelInt)
    }

    @Test func testCoroutineScopeWaitsForLaunchedChild() {
        let scopeHandle = kk_coroutine_scope_new()
        let launchBaseline = runtimeCoroutineTestState.launchEventCountSnapshot()

        // Launch a child that delays and completes with value 7
        let entryRaw = unsafeBitCast(
            runtime_test_suspend_launch as RuntimeTestSuspendEntry,
            to: Int.self
        )
        let jobHandle = kk_kxmini_launch(entryRaw, runtimeKxMiniLaunchFunctionID)
        #expect(jobHandle != 0)

        // Wait for the launched signal to confirm the child ran
        #expect(runtimeCoroutineTestState.waitForLaunchEvent(after: launchBaseline, timeout: 2.0),
            "Expected scope child to record a launch event."
        )

        // scope_wait should return after all children complete
        #expect(kk_coroutine_scope_wait(scopeHandle) == runtimeNullSentinelInt)
    }

    @Test func testJobJoinWaitsForCompletion() {
        let entryRaw = unsafeBitCast(
            runtime_test_suspend_async as RuntimeTestSuspendEntry,
            to: Int.self
        )
        // Launch outside a scope to get a job handle directly
        let jobHandle = kk_kxmini_launch(entryRaw, runtimeKxMiniAsyncFunctionID)
        #expect(jobHandle != 0)
        let result = kk_job_join(jobHandle, 0)
        #expect(result == 73)
    }

    @Test func testCoroutineScopeCancelPropagatesToChildren() {
        let scopeHandle = kk_coroutine_scope_new()

        // Launch a child that delays (will be cancelled before completing normally)
        let entryRaw = unsafeBitCast(
            runtime_test_suspend_with_delay as RuntimeTestSuspendEntry,
            to: Int.self
        )
        _ = kk_kxmini_launch(entryRaw, runtimeKxMiniDelayFunctionID)

        // Measure how long cancel + wait take to complete.
        // The child uses kk_kxmini_delay(1, ...), so a correct cancellation
        // should cause wait to complete significantly earlier than 1 second.
        let start = DispatchTime.now()

        // Cancel the scope — should propagate to children
        #expect(kk_coroutine_scope_cancel(scopeHandle) == 0)

        // Wait should complete (children are cancelled so they exit early).
        // KUU-964: a cancelled scope's wait returns its own JobCancellationException
        // (kotlinx semantics) rather than a null sentinel.
        let waitResult = kk_coroutine_scope_wait(scopeHandle)
        #expect(kk_is_cancellation_exception(waitResult) == 1)

        let end = DispatchTime.now()
        let elapsedSeconds = Double(end.uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000_000

        // Ensure we didn't just wait for the full 1-second delay, which would
        // indicate that the child was not actually cancelled.
        #expect(elapsedSeconds < 0.9)
    }

    @Test func testCoroutineScopeRegisterChildManualRegistration() {
        let parentScope = RuntimeCoroutineScope.current
        let scopeHandle = kk_coroutine_scope_new()

        // Create an async task and manually register it
        let entryRaw = unsafeBitCast(
            runtime_test_suspend_async as RuntimeTestSuspendEntry,
            to: Int.self
        )
        // Restore the temporary pop before scope_wait completes and removes this scope.
        let asyncHandle: Int = {
            let savedScope = RuntimeCoroutineScope.current
            RuntimeCoroutineScope.current = nil
            defer { RuntimeCoroutineScope.current = savedScope }
            return kk_kxmini_async(entryRaw, runtimeKxMiniAsyncFunctionID)
        }()
        _ = kk_coroutine_scope_register_child(scopeHandle, asyncHandle)

        // Await the async result BEFORE scope_wait, since scope_wait releases the handle.
        // This matches real usage: user code awaits within the scope block, then scope cleans up.
        let result = kk_kxmini_async_await(asyncHandle, 0)
        #expect(result == 73)

        // Wait for children — scope releases remaining retains for the child
        #expect(kk_coroutine_scope_wait(scopeHandle) == runtimeNullSentinelInt)
        #expect(RuntimeCoroutineScope.current === parentScope)
    }

    @Test func testJobJoinWithinScopeAndScopeWaitsForChild() {
        let scopeHandle = kk_coroutine_scope_new()
        #expect(scopeHandle != 0)

        let entryRaw = unsafeBitCast(
            runtime_test_suspend_async as RuntimeTestSuspendEntry,
            to: Int.self
        )

        // Launch within an active scope so the job is registered with it
        let jobHandle = kk_kxmini_launch(entryRaw, runtimeKxMiniAsyncFunctionID)
        #expect(jobHandle != 0)

        let result = kk_job_join(jobHandle, 0)
        #expect(result == 73)

        // Scope wait should also complete successfully after the child has finished
        #expect(kk_coroutine_scope_wait(scopeHandle) == runtimeNullSentinelInt)
    }

    @Test func testNestedCoroutineScopesRestoreParent() {
        let outerScope = kk_coroutine_scope_new()
        #expect(outerScope != 0)

        let innerScope = kk_coroutine_scope_new()
        #expect(innerScope != 0)

        // Inner scope wait should pop inner and restore outer as current
        #expect(kk_coroutine_scope_wait(innerScope) == runtimeNullSentinelInt)

        // Outer scope wait should pop outer
        #expect(kk_coroutine_scope_wait(outerScope) == runtimeNullSentinelInt)
    }

    // MARK: - CORO-002: Cancellation Tests

    @Test func testCheckCancellationReturnsZeroWhenNotCancelled() {
        let continuation = kk_coroutine_continuation_new(42)
        defer { _ = kk_coroutine_state_exit(continuation, 0) }
        var outThrown = 0
        let result = kk_coroutine_check_cancellation(continuation, &outThrown)
        #expect(result == 0, "Should return 0 when not cancelled")
        #expect(outThrown == 0, "outThrown should be 0 when not cancelled")
    }

    @Test func testCheckCancellationReturnsCancellationExceptionWhenCancelled() {
        let continuation = kk_coroutine_continuation_new(42)
        defer { _ = kk_coroutine_state_exit(continuation, 0) }
        // Link a job handle so kk_coroutine_cancel and kk_coroutine_check_cancellation work
        let job = RuntimeJobHandle()
        if let state = runtimeContinuationState(from: continuation) {
            state.jobHandle = job
            job.continuationState = state
        }
        kk_coroutine_cancel(continuation)
        var outThrown = 0
        let result = kk_coroutine_check_cancellation(continuation, &outThrown)
        #expect(result == 1, "Should return 1 when cancelled")
        #expect(outThrown != 0, "outThrown should be set to CancellationException")
        #expect(kk_is_cancellation_exception(outThrown) == 1, "Should be a CancellationException")
    }

    @Test func testCancelCurrentCoroutinePreservesMessageAndCause() {
        let continuation = kk_coroutine_continuation_new(42)
        defer { _ = kk_coroutine_state_exit(continuation, 0) }

        let job = RuntimeJobHandle()
        if let state = runtimeContinuationState(from: continuation) {
            state.jobHandle = job
            job.continuationState = state
        }

        let taskKey = RuntimeCoroutineScopeTaskKey.installFreshKey()
        defer { RuntimeCoroutineScopeTaskKey.removeKey() }
        if let state = runtimeContinuationState(from: continuation) {
            RuntimeContinuationState.installState(state, forTask: taskKey)
        }
        defer { RuntimeContinuationState.removeState(forTask: taskKey) }

        let messageRaw = makeRuntimeString("custom stop")
        let causeRaw = __kk_throwable_new(UnsafeMutableRawPointer(bitPattern: makeRuntimeString("root cause")))

        _ = kk_coroutine_cancel_current(messageRaw, Int(bitPattern: causeRaw))
        #expect(job.cancellationSnapshot(), "Current job should be cancelled")

        var outThrown = 0
        let thrownRaw = kk_coroutine_check_cancellation(continuation, &outThrown)
        #expect(thrownRaw == 1, "Cancellation check should report cancellation")
        #expect(outThrown != 0, "Cancellation should materialize a throwable")
        #expect(runtimeStringValue(__kk_throwable_message(outThrown)) == "custom stop")
        #expect(runtimeStringValue(__kk_throwable_message(__kk_throwable_cause(outThrown))) == "root cause")
    }

    @Test func testIsCancellationExceptionReturnsFalseForRegularThrowable() {
        let throwablePtr = __kk_throwable_new(nil)
        let throwableInt = Int(bitPattern: throwablePtr)
        let result = kk_is_cancellation_exception(throwableInt)
        #expect(result == 0, "Regular throwable should not be CancellationException")
    }

    @Test func testIsCancellationExceptionReturnsFalseForTaggedPrimitiveBox() {
        let primitive = kk_box_int(20_000)
        defer { _ = kk_object_release(primitive) }

        #expect(runtimePrimitiveBoxBasePointer(from: primitive) != nil)
        #expect(kk_is_cancellation_exception(primitive) == 0)
    }

    @Test func testJobCancelStopsLaunchedCoroutine() {
        let entryRaw = unsafeBitCast(
            runtime_test_suspend_cancel_loop as RuntimeTestSuspendEntry,
            to: Int.self
        )
        let jobHandle = kk_kxmini_launch(entryRaw, runtimeKxMiniCancelFunctionID)
        #expect(jobHandle != 0, "Launch should return a job handle")

        // Wait until the coroutine has started (bounded polling)
        #expect(runtimeCoroutineTestState.waitForCancelLoopIterations(atLeast: 1, timeout: 2.0),
            "Coroutine should have started"
        )
        #expect(runtimeCoroutineTestState.cancelLoopIterationsSnapshot() > 0,
            "Coroutine should have started"
        )

        _ = kk_job_cancel(jobHandle)

        // Join the job — should complete promptly after cancellation
        let startTime = DispatchTime.now()
        _ = kk_job_join(jobHandle, 0)
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - startTime.uptimeNanoseconds) / 1_000_000_000
        #expect(elapsed < 2.0, "Coroutine should stop promptly after cancel")
    }

    @Test func testContextCancelStopsLaunchedCoroutine() {
        let entryRaw = unsafeBitCast(
            runtime_test_suspend_cancel_loop as RuntimeTestSuspendEntry,
            to: Int.self
        )
        let jobHandle = kk_kxmini_launch(entryRaw, runtimeKxMiniCancelFunctionID)
        #expect(jobHandle != 0, "Launch should return a job handle")

        let contextHandle = kk_context_plus(jobHandle, kk_dispatcher_default())
        defer { kk_context_release(contextHandle) }

        #expect(runtimeCoroutineTestState.waitForCancelLoopIterations(atLeast: 1, timeout: 2.0),
            "Coroutine should have started"
        )

        _ = kk_context_cancel(contextHandle, 0)
        #expect(kk_job_is_cancelled(jobHandle) == 1)

        let startTime = DispatchTime.now()
        _ = kk_job_join(jobHandle, 0)
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - startTime.uptimeNanoseconds) / 1_000_000_000
        #expect(elapsed < 2.0, "Coroutine should stop promptly after context cancel")
    }

    @Test(arguments: ["functionID", "continuation", "handler", "nilHandler"],
                    ["success", "failure", "cancel"])
    func eagerLaunchEntriesPreserveQueuedBodyAndHandler(
        route: String, outcome: String
    ) throws {
        let savedState = RuntimeContinuationState.current
        let savedScope = RuntimeCoroutineScope.current
        let savedJob = RuntimeJobHandle.current
        let savedLoop = RuntimeEventLoop.current
        RuntimeContinuationState.current = nil
        RuntimeCoroutineScope.current = nil
        RuntimeJobHandle.current = nil
        RuntimeEventLoop.current = nil
        let scope = RuntimeCoroutineScope()
        let parent = scope.installJob()
        RuntimeCoroutineScope.current = scope
        RuntimeJobHandle.current = parent
        defer {
            RuntimeContinuationState.current = savedState
            RuntimeCoroutineScope.current = savedScope
            RuntimeJobHandle.current = savedJob
            RuntimeEventLoop.current = savedLoop
        }

        let previousCreation = kk_debug_probes_get_creation_stack_traces()
        let previousSanitize = kk_debug_probes_get_sanitize_stack_traces()
        _ = kk_debug_probes_install()
        _ = kk_debug_probes_set_creation_stack_traces(1)
        _ = kk_debug_probes_set_sanitize_stack_traces(0)
        defer {
            _ = kk_debug_probes_uninstall()
            _ = kk_debug_probes_set_creation_stack_traces(previousCreation)
            _ = kk_debug_probes_set_sanitize_stack_traces(previousSanitize)
        }

        let baseline = runtimeCoroutineTestState.launchEventCountSnapshot()
        launchFailureProbe.record(result: 0, thrown: 0)
        let successEntry: RuntimeTestSuspendEntry = { continuation, outThrown in
            runtimeCoroutineTestState.recordLaunchEvent()
            outThrown?.pointee = 0
            return kk_coroutine_state_exit(continuation, Int(kk_coroutine_launcher_arg_get(continuation, 0)) + 7)
        }
        let failureEntry: RuntimeTestSuspendEntry = { _, outThrown in
            runtimeCoroutineTestState.recordLaunchEvent()
            let thrown = runtimeAllocateThrowable(message: "eager launch fixture")
            launchFailureProbe.record(result: 0, thrown: thrown)
            outThrown?.pointee = thrown
            return 0
        }
        let entryRaw = unsafeBitCast(outcome == "failure" ? failureEntry : successEntry, to: Int.self)
        let functionID = 9133
        let continuation = route == "continuation" ? kk_coroutine_continuation_new(functionID) : 0
        let providedState = runtimeContinuationState(from: continuation)
        if route == "continuation" { _ = kk_coroutine_launcher_arg_set(continuation, 0, 63) }
        let handlerProbe = ResumerProbe()
        let handler = route == "handler"
            ? runtimeRegisterExceptionHandler(RuntimeExceptionHandlerBox { context, thrown in
                handlerProbe.record(result: context, thrown: thrown)
            })
            : 0

        RuntimeCoroutineBurstDepth.enter()
        defer {
            RuntimePendingLaunchQueue.flush()
            RuntimeCoroutineBurstDepth.exit()
        }
        let handle: Int
        switch route {
        case "functionID":
            handle = kk_kxmini_launch(entryRaw, functionID)
        case "continuation":
            handle = kk_kxmini_launch_with_cont(entryRaw, continuation)
        default:
            handle = kk_kxmini_launch_with_exception_handler(entryRaw, functionID, handler)
        }
        let job = try #require(runtimeJobHandle(from: handle))
        defer {
            if !job.completedSnapshot() { _ = kk_job_cancel(handle) }
            if job.completedSnapshot() { _ = scope.waitForChildren(releaseOriginalHandles: false) }
        }
        let state = try #require(job.continuationState)
        #expect(state.functionID == Int64(functionID))
        if route == "continuation" { #expect(state === providedState) }
        #expect(state.jobHandle === job)
        #expect(state.scope === scope)
        #expect(job.parentSnapshot() === parent)
        #expect(parent.registeredChildrenSnapshot() == [handle])
        #expect(kk_job_is_active(handle) == 1)
        #expect(runtimeCoroutineTestState.launchEventCountSnapshot() == baseline)

        // The internal shared enqueue helper must never enter the creation
        // trace, because registration (which captures it) precedes scheduling.
        let snapshot = kk_debug_probes_snapshot_create()
        defer { _ = kk_debug_probes_snapshot_release(snapshot) }
        try #require(kk_debug_probes_snapshot_count(snapshot) == 1)
        let frames = try (0..<kk_debug_probes_snapshot_creation_trace_count(snapshot, 0)).map {
            try #require(runtimeStringFromRaw(kk_debug_probes_snapshot_creation_trace_at(snapshot, 0, $0)))
        }
        #expect(!frames.isEmpty)
        #expect(!frames.contains { $0.contains("runtimeEnqueueEagerLaunch") })
        #if os(macOS)
        #expect(frames.contains { $0.contains("kk_kxmini_launch") })
        #endif

        let completed = DispatchSemaphore(value: 0)
        job.addJoinResumer { _ in completed.signal() }
        if outcome == "cancel" { _ = kk_job_cancel(handle) }
        RuntimePendingLaunchQueue.flush()
        try #require(completed.wait(timeout: .now() + 2) == .success)
        let result = kk_job_join(handle, 0)
        #expect(kk_job_is_completed(handle) == 1)
        #expect(runtimeCoroutineTestState.launchEventCountSnapshot() == baseline + (outcome == "cancel" ? 0 : 1))
        if outcome == "cancel" {
            #expect(kk_job_is_cancelled(handle) == 1)
            #expect(!handlerProbe.fired)
            #expect(scope.childFailureSnapshot() == 0)
        } else if outcome == "failure" {
            let thrown = launchFailureProbe.thrown
            try #require(thrown != 0)
            if route == "handler" {
                #expect(handlerProbe.fired)
                #expect(handlerProbe.result == 0)
                #expect(handlerProbe.thrown == thrown)
                #expect(result == 0)
                #expect(kk_job_is_failed(handle) == 0)
                #expect(scope.childFailureSnapshot() == 0)
            } else {
                #expect(!handlerProbe.fired)
                #expect(result == thrown)
                #expect(kk_job_is_failed(handle) == 1)
                #expect(scope.childFailureSnapshot() == thrown)
            }
        } else {
            #expect(result == (route == "continuation" ? 70 : 7))
            #expect(!handlerProbe.fired)
            #expect(scope.childFailureSnapshot() == 0)
        }
    }

    @Test func testJobStateMachineTransitionsAndAwaitCompletion() {
        let job = RuntimeJobHandle()
        #expect(!job.isActiveSnapshot())
        #expect(!job.completedSnapshot())
        #expect(!job.cancellationSnapshot())

        job.markStarted()
        #expect(job.isActiveSnapshot())

        #expect(job.complete(with: 41))
        #expect(job.completedSnapshot())
        #expect(!job.cancellationSnapshot())
        #expect(job.awaitCompletion() == 41)
        #expect(job.join() == 41)
    }

    @Test func testJobCompleteExceptionallyStoresFailureCause() {
        let job = RuntimeJobHandle()
        job.markStarted()
        let throwable = runtimeAllocateThrowable(message: "boom")

        #expect(job.completeExceptionally(with: throwable))
        #expect(job.completedSnapshot())
        #expect(job.isFailedSnapshot())
        #expect(!job.cancellationSnapshot())
        #expect(job.join() == throwable)
    }

    @Test func testJobCancelPropagatesToRegisteredChildren() {
        let parent = RuntimeJobHandle()
        let child = RuntimeJobHandle()
        parent.markStarted()
        child.markStarted()

        let childHandle = Int(bitPattern: Unmanaged.passUnretained(child).toOpaque())
        parent.registerChild(childHandle)

        #expect(parent.cancel())
        #expect(parent.cancellationSnapshot())
        #expect(child.cancellationSnapshot())
        #expect(parent.complete(with: 0))
        #expect(child.complete(with: 0))
        #expect(parent.completedSnapshot())
        #expect(child.completedSnapshot())
    }

    // MARK: - STDLIB-250: withContext async context switching

    @Test func testWithContextDefaultDispatcherReturnsBlockResult() {
        let continuation = kk_coroutine_continuation_new(runtimeWithContextFunctionID)
        let entryRaw = unsafeBitCast(
            runtime_test_with_context_simple as RuntimeTestSuspendEntry,
            to: Int.self
        )
        let dispatcher = kk_dispatcher_default()
        let result = kk_with_context(dispatcher, entryRaw, continuation)
        #expect(result == 99, "withContext should return the block's result")
    }

    @Test func testWithContextIODispatcherReturnsBlockResult() {
        let continuation = kk_coroutine_continuation_new(runtimeWithContextFunctionID)
        let entryRaw = unsafeBitCast(
            runtime_test_with_context_simple as RuntimeTestSuspendEntry,
            to: Int.self
        )
        let dispatcher = kk_dispatcher_io()
        let result = kk_with_context(dispatcher, entryRaw, continuation)
        #expect(result == 99, "withContext(IO) should return the block's result")
    }

    @Test func testWithContextHandlesSuspensionInsideBlock() {
        let continuation = kk_coroutine_continuation_new(runtimeWithContextFunctionID)
        let entryRaw = unsafeBitCast(
            runtime_test_with_context_delay as RuntimeTestSuspendEntry,
            to: Int.self
        )
        let dispatcher = kk_dispatcher_default()
        let result = kk_with_context(dispatcher, entryRaw, continuation)
        #expect(result == 55, "withContext should handle suspension inside the block")
    }

    @Test func testWithContextUnknownDispatcherFallsBackToDefault() {
        let continuation = kk_coroutine_continuation_new(runtimeWithContextFunctionID)
        let entryRaw = unsafeBitCast(
            runtime_test_with_context_simple as RuntimeTestSuspendEntry,
            to: Int.self
        )
        // Unknown dispatcher tag — should fall back to Default
        let result = kk_with_context(0xDEAD, entryRaw, continuation)
        #expect(result == 99, "Unknown dispatcher should fall back to Default and still work")
    }

    @Test func testWithContextInvalidEntryPointReturnsZero() {
        let continuation = kk_coroutine_continuation_new(runtimeWithContextFunctionID)
        // kk_with_context now cleans up the continuation internally on
        // invalid entry, so no manual defer cleanup is needed.
        let dispatcher = kk_dispatcher_default()
        let result = kk_with_context(dispatcher, 0, continuation)
        #expect(result == 0, "Invalid entry point should return 0")
    }

    @Test func testWithContextMainDispatcherFromMainThread() {
        // Dispatchers.Main should execute inline when already on the main
        // thread, avoiding the deadlock that would occur with async+semaphore.
        let continuation = kk_coroutine_continuation_new(runtimeWithContextFunctionID)
        let entryRaw = unsafeBitCast(
            runtime_test_with_context_simple as RuntimeTestSuspendEntry,
            to: Int.self
        )
        let dispatcher = kk_dispatcher_main()
        let result = kk_with_context(dispatcher, entryRaw, continuation)
        #expect(result == 99, "Main dispatcher should execute inline on main thread")
    }

    @Test func testWithContextMainDispatcherFromBackgroundThread() {
        // When called from a background thread, kk_with_context dispatches
        // async to DispatchQueue.main and waits on a semaphore. The test body
        // runs off the main thread, so the main queue stays free to service
        // the enqueued block.
        let finished = DispatchSemaphore(value: 0)
        // Perform the assertion inside the async block so there is no shared
        // mutable state across threads — only the semaphore is used to
        // synchronize completion with the test thread.
        DispatchQueue.global().async {
            let continuation = kk_coroutine_continuation_new(runtimeWithContextFunctionID)
            let entryRaw = unsafeBitCast(
                runtime_test_with_context_simple as RuntimeTestSuspendEntry,
                to: Int.self
            )
            let dispatcher = kk_dispatcher_main()
            let result = kk_with_context(dispatcher, entryRaw, continuation)
            #expect(result == 99, "Main dispatcher from background thread should return block result")
            finished.signal()
        }
        #expect(finished.wait(timeout: .now() + 5.0) == .success)
    }

    @Test func testWithContextWithDelayOnIODispatcher() {
        let continuation = kk_coroutine_continuation_new(runtimeWithContextFunctionID)
        let entryRaw = unsafeBitCast(
            runtime_test_with_context_delay as RuntimeTestSuspendEntry,
            to: Int.self
        )
        let dispatcher = kk_dispatcher_io()
        let result = kk_with_context(dispatcher, entryRaw, continuation)
        #expect(result == 55, "withContext(IO) should handle suspension correctly")
    }

    @Test func testWithContextCoroutineCallerUsesContinuationCompletionPath() {
        let continuation = kk_coroutine_continuation_new(runtimeOuterWithContextFunctionID)
        let entryRaw = unsafeBitCast(
            runtime_test_outer_with_context_delay as RuntimeTestSuspendEntry,
            to: Int.self
        )
        let completed = DispatchSemaphore(value: 0)
        let probe = ResumerProbe()

        let immediate = runSuspendEntryLoopWithContinuation(
            entryPointRaw: entryRaw,
            continuation: continuation,
            onCompletion: { result, thrown, _ in
                probe.record(result: result, thrown: thrown)
                completed.signal()
            }
        )

        #expect(immediate == 0)
        #expect(!probe.fired, "withContext should suspend the caller instead of blocking until the block completes")
        #expect(completed.wait(timeout: .now() + 2.0) == .success)
        #expect(probe.result == 56)
        #expect(probe.thrown == 0)
    }

    // MARK: - CORO-004: suspend-aware await / join resumers

    @Test func testAsyncTaskCompletionResumerFiresWithResultOnComplete() {
        let task = RuntimeAsyncTask()
        let probe = ResumerProbe()
        task.addCompletionResumer { result, thrown in
            probe.record(result: result, thrown: thrown)
        }
        #expect(!probe.fired, "resumer must not fire before completion")
        task.complete(with: 42)
        #expect(probe.fired, "resumer should fire when the task completes")
        #expect(probe.result == 42)
        #expect(probe.thrown == 0)
    }

    @Test func testAsyncTaskCompletionResumerFiresWithExceptionOnCompleteExceptionally() {
        let task = RuntimeAsyncTask()
        let probe = ResumerProbe()
        task.addCompletionResumer { result, thrown in
            probe.record(result: result, thrown: thrown)
        }
        task.completeExceptionally(with: 0xBEEF)
        #expect(probe.fired)
        #expect(probe.thrown == 0xBEEF, "the thrown exception pointer should be propagated")
    }

    @Test func testAsyncTaskCompletionResumerFiresImmediatelyWhenAlreadyComplete() {
        let task = RuntimeAsyncTask()
        task.complete(with: 7)
        let probe = ResumerProbe()
        task.addCompletionResumer { result, thrown in
            probe.record(result: result, thrown: thrown)
        }
        #expect(probe.fired, "resumer must fire immediately for an already-completed task")
        #expect(probe.result == 7)
    }

    @Test func testJobHandleJoinResumerFiresOnComplete() {
        let job = RuntimeJobHandle()
        job.markStarted()
        let probe = ResumerProbe()
        job.addJoinResumer { value in
            probe.record(result: value, thrown: 0)
        }
        #expect(!probe.fired, "join resumer must not fire before completion")
        _ = job.complete(with: 11)
        #expect(probe.fired, "join resumer should fire when the job completes")
        #expect(probe.result == 11)
    }

    // MARK: - CORO-004: RuntimeCoroutineSyncGate (sequence/iterator builder migration)

    @Test func testCoroutineSyncGateContinuationResumeDoesNotBlockWaiterThread() {
        let gate = RuntimeCoroutineSyncGate()
        let resumed = DispatchSemaphore(value: 0)
        let waiterFinished = DispatchSemaphore(value: 0)

        DispatchQueue.global().async {
            let suspended = gate.wait(resumeContinuation: {
                resumed.signal()
            })
            #expect(suspended, "continuation install should suspend without blocking")
            waiterFinished.signal()
        }

        Thread.sleep(forTimeInterval: 0.05)
        gate.signal()
        #expect(resumed.wait(timeout: .now() + 2.0) == .success)
        #expect(waiterFinished.wait(timeout: .now() + 2.0) == .success)
    }

    @Test func testCoroutineSyncGateSemaphoreFallbackWakesBlockedWaiter() {
        let gate = RuntimeCoroutineSyncGate()
        let done = DispatchSemaphore(value: 0)

        DispatchQueue.global().async {
            gate.wait()
            done.signal()
        }

        Thread.sleep(forTimeInterval: 0.05)
        gate.signal()
        #expect(done.wait(timeout: .now() + 2.0) == .success)
    }

    @Test func testSequenceCoroutineNextElementAsyncResumesCallerWithoutBlockingWaiter() {
        let thunk: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, builderRaw, _ in
            Thread.sleep(forTimeInterval: 0.05)
            _ = __kk_sequence_builder_yield(builderRaw, 41)
            return 0
        }
        let coroutine = RuntimeSequenceCoroutine(fnPtr: unsafeBitCast(thunk, to: Int.self), closureRaw: 0)
        let callerState = RuntimeContinuationState(functionID: 9202)
        let resumed = DispatchSemaphore(value: 0)
        let probe = ResumerProbe()
        callerState.installResumeContinuation {
            probe.record(result: Int(callerState.completion), thrown: callerState.thrownException)
            resumed.signal()
        }

        let next = coroutine.nextElementAsync(callerState: callerState)

        #expect(next == nil, "nextElementAsync should return suspended instead of blocking for the producer")
        #expect(!probe.fired)
        #expect(resumed.wait(timeout: .now() + 2.0) == .success)
        #expect(probe.result == 41)
        #expect(probe.thrown == 0)
        switch coroutine.nextElement() {
        case .done:
            break
        case .value(let value):
            Issue.record("expected coroutine to drain after the async element, got \(value)")
        }
    }

    @Test func testIteratorBuilderHasNextAsyncResumesCallerWithoutBlockingWaiter() {
        let thunk: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { builderRaw, _ in
            Thread.sleep(forTimeInterval: 0.05)
            _ = __kk_iterator_builder_yield(builderRaw, 17)
            return 0
        }
        let builder = RuntimeIteratorBuilderBox(fnPtr: unsafeBitCast(thunk, to: Int.self))
        let builderHandle = registerRuntimeObject(builder)
        builder.bindRegisteredHandle(builderHandle)
        let callerState = RuntimeContinuationState(functionID: 9203)
        let resumed = DispatchSemaphore(value: 0)
        let probe = ResumerProbe()
        callerState.installResumeContinuation {
            probe.record(result: Int(callerState.completion), thrown: callerState.thrownException)
            resumed.signal()
        }

        let hasNext = builder.probeHasNextAsync(callerState: callerState)

        #expect(hasNext == Int(bitPattern: kk_coroutine_suspended()))
        #expect(!probe.fired)
        #expect(resumed.wait(timeout: .now() + 2.0) == .success)
        #expect(probe.result == 1)
        #expect(probe.thrown == 0)
        #expect(builder.consumeNext() == 17)
        #expect(!builder.probeHasNext())
    }

    @Test func testAsyncTaskAwaitResultReturnsCompletedWhenAlreadyDone() {
        let task = RuntimeAsyncTask()
        task.complete(with: 19)
        let state = RuntimeContinuationState(functionID: 9201)
        switch task.awaitResult(callerState: state) {
        case .completed(let result, let thrown):
            #expect(result == 19)
            #expect(thrown == 0)
        case .suspended:
            Issue.record("already-completed task must not suspend")
        }
    }

    @Test func testAsyncTaskAwaitResultSuspendsAndResumesCallerState() {
        let task = RuntimeAsyncTask()
        let state = RuntimeContinuationState(functionID: 9202)
        let registered = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            switch task.awaitResult(callerState: state) {
            case .suspended:
                registered.signal()
            case .completed:
                Issue.record("incomplete task with callerState must suspend")
            }
        }
        #expect(registered.wait(timeout: .now() + 2.0) == .success)
        task.complete(with: 31)
        #expect(state.completion == 31, "completion resumer should resume callerState")
    }

    @Test func testAsyncTaskBlockingAwaitResultStillWaits() {
        let task = RuntimeAsyncTask()
        let completed = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            #expect(task.awaitResult() == 44)
            completed.signal()
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.05) {
            task.complete(with: 44)
        }
        #expect(completed.wait(timeout: .now() + 2.0) == .success)
    }
}
