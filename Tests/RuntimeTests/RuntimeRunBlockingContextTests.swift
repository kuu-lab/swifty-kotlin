// Scratch implementation proposal: not Swift type-checked or executed.
import Dispatch
import Foundation
@testable import Runtime
import Testing

private final class BlockingContextProbe: @unchecked Sendable {
    private let lock = NSLock()
    var parent = 0
    var failure = 0
    var mode = "observe"
    private var entries: [(thread: pthread_t, job: Int, name: String?, dispatcher: RuntimeDispatcher?)] = []
    private var finallySeen = false
    func reset(parent: Int = 0, failure: Int = 0, mode: String = "observe") {
        lock.lock()
        defer { lock.unlock() }
        self.parent = parent
        self.failure = failure
        self.mode = mode
        entries = []
        finallySeen = false
    }
    func record() {
        lock.lock()
        defer { lock.unlock() }
        entries.append((pthread_self(), RuntimeJobHandle.current?.identityHandle ?? 0,
                        RuntimeContinuationState.current?.makeContinuationContext().name,
                        RuntimeDispatcher.current))
    }
    func markFinally() { lock.lock(); finallySeen = true; lock.unlock() }
    func snapshot() -> (entries: [(pthread_t, Int, String?, RuntimeDispatcher?)], finallySeen: Bool) {
        lock.lock()
        defer { lock.unlock() }
        return (entries, finallySeen)
    }
}
private let blockingContextProbe = BlockingContextProbe()
private typealias BlockingValueEntry = @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int
private typealias BlockingSuspendEntry = @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int

private let blockingContextValue: BlockingValueEntry = { _, _, thrown in
    blockingContextProbe.record()
    if blockingContextProbe.mode == "finalCancel" {
        _ = RuntimeJobHandle.current?.cancel()
    } else if blockingContextProbe.mode == "bodyFailure" {
        thrown?.pointee = blockingContextProbe.failure
        return 0
    } else if blockingContextProbe.mode == "childFailure" || blockingContextProbe.mode == "childObserve" {
        let scope = RuntimeCoroutineScope.current!
        let scopeRaw = Int(bitPattern: Unmanaged.passUnretained(scope).toOpaque())
        let child = unsafeBitCast(blockingContextProbe.mode == "childFailure"
            ? blockingContextFailedChild : blockingContextObservedChild, to: Int.self)
        _ = __kk_coroutine_scope_launch_context(scopeRaw, 0, 0, child, 0)
    }
    thrown?.pointee = 0
    return 17
}
private let blockingContextFailedChild: BlockingSuspendEntry = { _, thrown in
    thrown?.pointee = blockingContextProbe.failure
    return 0
}
private let blockingContextObservedChild: BlockingSuspendEntry = { _, thrown in
    blockingContextProbe.record()
    thrown?.pointee = 0
    return 0
}
private let blockingContextSuspending: BlockingSuspendEntry = { continuation, thrown in
    let state = runtimeContinuationState(from: continuation)!
    blockingContextProbe.record()
    switch state.label {
    case 0:
        state.label = 1
        if blockingContextProbe.mode == "midCancel" { _ = kk_job_cancel(blockingContextProbe.parent) }
        return kk_coroutine_yield(continuation)
    case 1:
        if blockingContextProbe.mode == "midCancel" {
            blockingContextProbe.markFinally()
            _ = kk_coroutine_check_cancellation(continuation, thrown)
            return 0
        }
        state.label = 2
        state.scheduleDelay(milliseconds: 1)
        return Int(bitPattern: kk_coroutine_suspended())
    default:
        thrown?.pointee = 0
        return kk_coroutine_state_exit(continuation, 17)
    }
}

@Suite(.serialized)
struct RuntimeRunBlockingContextTests {
    private func valueBox() -> Int {
        kk_function_create_1(unsafeBitCast(blockingContextValue, to: Int.self), 0, nil)
    }
    private func suspendBox() -> Int {
        kk_suspend_function_create(
            unsafeBitCast(blockingContextValue, to: Int.self), 0, 1,
            unsafeBitCast(blockingContextSuspending, to: Int.self)
        )
    }

    @Test func ownsFreshJobPreservesInputAndDetachesWithoutCompletingParent() throws {
        let parent = kk_job_new()
        let input = RuntimeCoroutineContext(name: "parent", jobHandleRaw: parent)
        let context = runtimeRegisterObject(input)
        blockingContextProbe.reset(parent: parent)
        let oldKey = RuntimeCoroutineScopeTaskKey.installedKey
        let oldJob = RuntimeJobHandle.current
        let oldLoop = RuntimeEventLoop.current
        let oldDispatcher = RuntimeDispatcher.current
        var thrown = 0
        #expect(__kk_run_blocking_context(context, valueBox(), 0, &thrown) == 17)
        #expect(thrown == 0)
        let row = try #require(blockingContextProbe.snapshot().entries.first)
        #expect(row.1 != 0 && row.1 != parent && row.2 == "parent")
        #expect(runtimeJobHandle(from: row.1)?.completedSnapshot() == true)
        #expect(runtimeJobHandle(from: parent)?.isActiveSnapshot() == true)
        #expect(runtimeJobHandle(from: parent)?.childrenSnapshot().isEmpty == true)
        #expect(input.jobHandleRaw == parent && input.dispatcherElementHandle == 0 && input.name == "parent")
        #expect(RuntimeCoroutineScopeTaskKey.installedKey == oldKey)
        #expect(RuntimeJobHandle.current === oldJob)
        #expect(RuntimeEventLoop.current === oldLoop)
        #expect(RuntimeDispatcher.current === oldDispatcher)
    }

    @Test(arguments: [0, 1, 2])
    func initialPendingYieldAndInstalledDelayFollowSpecifiedScheduler(kind: Int) throws {
        let caller = pthread_self()
        let dispatcherRaw = kk_dispatcher_named(kind)
        let dispatcher = runtimeResolveDispatcher(from: dispatcherRaw)
        blockingContextProbe.reset()
        var thrown = 0
        #expect(__kk_run_blocking_context(dispatcherRaw, suspendBox(), 0, &thrown) == 17)
        #expect(thrown == 0)
        let rows = blockingContextProbe.snapshot().entries
        #expect(rows.count == 3, "initial + pending yield + installed delay must all execute")
        for row in rows { #expect(row.3 === dispatcher) }
        if kind == 2 { #expect(pthread_equal(try #require(rows.first).0, caller) != 0) }
        else {
            for row in rows { #expect(pthread_equal(row.0, caller) == 0) }
        }
    }

    @Test func preMidAndFinalCancellationRetainFailureAndFinallyPath() {
        let parent = kk_job_new()
        _ = kk_job_cancel(parent)
        blockingContextProbe.reset(parent: parent)
        var thrown = 0
        #expect(__kk_run_blocking_context(parent, valueBox(), 0, &thrown) == 0)
        #expect(kk_is_cancellation_exception(thrown) != 0)
        #expect(blockingContextProbe.snapshot().entries.isEmpty)
        let active = kk_job_new()
        blockingContextProbe.reset(parent: active, mode: "midCancel")
        thrown = 0
        #expect(__kk_run_blocking_context(active, suspendBox(), 0, &thrown) == 0)
        #expect(kk_is_cancellation_exception(thrown) != 0)
        #expect(blockingContextProbe.snapshot().finallySeen)
        #expect(runtimeJobHandle(from: active)?.childrenSnapshot().isEmpty == true)
        blockingContextProbe.reset(mode: "finalCancel")
        thrown = 0
        #expect(__kk_run_blocking_context(0, valueBox(), 0, &thrown) == 0)
        #expect(kk_is_cancellation_exception(thrown) != 0)
    }

    @Test(arguments: [0, 1, 2])
    func specifiedSchedulerAlsoOwnsChildInitialWorkAndJoinsItBeforeReturn(kind: Int) throws {
        let caller = pthread_self()
        let dispatcherRaw = kk_dispatcher_named(kind)
        let dispatcher = runtimeResolveDispatcher(from: dispatcherRaw)
        blockingContextProbe.reset(mode: "childObserve")
        var thrown = 0
        #expect(__kk_run_blocking_context(dispatcherRaw, valueBox(), 0, &thrown) == 17)
        #expect(thrown == 0)
        let rows = blockingContextProbe.snapshot().entries
        #expect(rows.count == 2, "body and attached child must execute before return")
        for row in rows {
            #expect(row.3 === dispatcher)
            #expect((pthread_equal(row.0, caller) != 0) == (kind == 2))
        }
    }

    @Test(arguments: ["bodyFailure", "childFailure"])
    func failuresRethrowOriginalAndLeaveSuppliedParentActive(mode: String) {
        let parent = kk_job_new()
        let failure = runtimeAllocateIllegalStateException(message: mode)
        blockingContextProbe.reset(parent: parent, failure: failure, mode: mode)
        var thrown = 0
        #expect(__kk_run_blocking_context(parent, valueBox(), 0, &thrown) == 0)
        #expect(thrown == failure)
        #expect(runtimeJobHandle(from: parent)?.isActiveSnapshot() == true)
        #expect(runtimeJobHandle(from: parent)?.childrenSnapshot().isEmpty == true)
    }

    @Test func legacyBorrowedInvocationKeepsExistingScopeJobAndNilPolicy() throws {
        let scope = RuntimeCoroutineScope()
        let job = scope.installJob()
        let continuation = kk_coroutine_continuation_new(0)
        let state = try #require(runtimeContinuationState(from: continuation))
        state.scope = scope
        state.jobHandle = job
        blockingContextProbe.reset()
        var thrown = 0
        #expect(kk_kxmini_run_blocking_with_cont(
            unsafeBitCast(blockingContextSuspending, to: Int.self), continuation, &thrown
        ) == 17)
        #expect(thrown == 0 && state.blockingScheduler == nil)
        #expect(job.isActiveSnapshot(), "borrowed invoke must not complete the enclosing Job")
        for row in blockingContextProbe.snapshot().entries { #expect(row.1 == job.identityHandle) }
    }
}

/// Regression coverage for the coroutine task-key aliasing race: task keys used
/// to be `ObjectIdentifier`s of a per-invocation token object, so the allocator
/// reusing a freed token's address aliased two unrelated suspend-entry-loop
/// invocations and made `RuntimeContinuationState.current` /
/// `RuntimeCoroutineScope.current` resolve to another coroutine's state.
@Suite("Runtime coroutine task keys")
struct RuntimeCoroutineTaskKeyTests {
    @Test("installFreshKey never reuses a key across install/remove cycles")
    func freshKeysAreUnique() {
        var seen = Set<RuntimeTaskKey>()
        for _ in 0..<1000 {
            let key = RuntimeCoroutineScopeTaskKey.installFreshKey()
            #expect(seen.insert(key).inserted)
            RuntimeCoroutineScopeTaskKey.removeKey()
        }
    }

    @Test("state installed for a retired task key is not visible to a later task")
    func retiredKeyDoesNotAliasLaterTask() {
        let state = RuntimeContinuationState(functionID: 1)
        let retiredKey = RuntimeCoroutineScopeTaskKey.installFreshKey()
        RuntimeContinuationState.installState(state, forTask: retiredKey)
        // Mirrors the async path of `runSuspendEntryLoopWithContinuation`: the
        // thread drops its key while the map entry stays alive for the
        // resume-continuation chain.
        RuntimeCoroutineScopeTaskKey.removeKey()

        for _ in 0..<1000 {
            _ = RuntimeCoroutineScopeTaskKey.installFreshKey()
            #expect(RuntimeContinuationState.current == nil)
            RuntimeCoroutineScopeTaskKey.removeKey()
        }

        RuntimeContinuationState.removeState(forTask: retiredKey)
    }

    @Test("keys are unique across threads")
    func keysAreUniqueAcrossThreads() {
        let lock = NSLock()
        nonisolated(unsafe) var seen = Set<RuntimeTaskKey>()
        nonisolated(unsafe) var duplicates = 0
        DispatchQueue.concurrentPerform(iterations: 64) { _ in
            for _ in 0..<50 {
                let key = RuntimeCoroutineScopeTaskKey.installFreshKey()
                lock.lock()
                if !seen.insert(key).inserted { duplicates += 1 }
                lock.unlock()
                RuntimeCoroutineScopeTaskKey.removeKey()
            }
        }
        #expect(duplicates == 0)
    }
}

/// Regression coverage for stale coroutine handle resolution: continuation /
/// scope / job / task handles used to be resolved with an unchecked cast, so a
/// handle whose object had already been released either read dangling memory or
/// resolved to whatever object later reused the address.
@Suite("Runtime live coroutine handles")
struct RuntimeLiveHandleRegistryTests {
    @Test("continuation type checks use live handle identity")
    func continuationTypeCheck() {
        let continuationType = runtimeStableNominalTypeID(fqName: "kotlin.coroutines.Continuation")
        let otherType = runtimeStableNominalTypeID(fqName: "kotlin.collections.Iterator")
        func token(_ type: Int64) -> Int {
            Int(truncatingIfNeeded: RuntimeTypeTokenEncoding.nominalBase
                | (type << RuntimeTypeTokenEncoding.payloadShift))
        }
        let continuation = kk_coroutine_continuation_new(7)
        #expect(kk_op_is(continuation, token(continuationType)) == 1)
        #expect(kk_op_is(continuation, token(otherType)) == 0)
        #expect(kk_op_is(42, token(continuationType)) == 0)
        _ = kk_coroutine_state_exit(continuation, 0)
        #expect(kk_op_is(continuation, token(continuationType)) == 0)
    }

    @Test("a released continuation handle no longer resolves")
    func releasedContinuationDoesNotResolve() {
        let continuation = kk_coroutine_continuation_new(7)
        #expect(runtimeContinuationState(from: continuation) != nil)

        _ = kk_coroutine_state_exit(continuation, 0)

        #expect(runtimeContinuationState(from: continuation) == nil)
    }

    @Test("released continuation handles never resolve to a freed state")
    func releasedContinuationsNeverResolveAfterFree() {
        // Repeated allocate/release cycles reuse addresses aggressively; a stale
        // handle must never resolve while its object is gone.
        var stale: [Int] = []
        for _ in 0..<256 {
            let continuation = kk_coroutine_continuation_new(1)
            _ = kk_coroutine_launcher_arg_set(continuation, 0, 111)
            _ = kk_coroutine_state_exit(continuation, 0)
            for handle in stale {
                // Either freed (nil) or recycled into a live state, but never a
                // resolution of deallocated memory.
                if let state = runtimeContinuationState(from: handle) {
                    state.withRetainedLauncherArgs { args in
                        #expect(args[0] == nil || args[0] == 111)
                    }
                }
            }
            stale.append(continuation)
        }
    }

    @Test("a continuation kept alive after state exit still resolves")
    func continuationAliveAfterExitStillResolves() {
        let raw = kk_coroutine_continuation_new(3)
        // Mirrors the suspend-entry loop, which keeps using its `contState`
        // after `kk_coroutine_state_exit` dropped the runtime's own reference.
        let state = runtimeContinuationState(from: raw)
        #expect(state != nil)
        _ = kk_coroutine_state_exit(raw, 0)
        #expect(runtimeContinuationState(from: raw) === state)
    }

    @Test("scope, job and task handles resolve only while live")
    func coroutineHandlesResolveOnlyWhileLive() {
        var scopeRaw = 0
        var jobRaw = 0
        var taskRaw = 0
        do {
            let scope = RuntimeCoroutineScope()
            let job = RuntimeJobHandle()
            let task = RuntimeAsyncTask()
            scopeRaw = Int(bitPattern: Unmanaged.passUnretained(scope).toOpaque())
            jobRaw = Int(bitPattern: Unmanaged.passUnretained(job).toOpaque())
            taskRaw = Int(bitPattern: Unmanaged.passUnretained(task).toOpaque())
            #expect(runtimeCoroutineScope(from: scopeRaw) === scope)
            #expect(runtimeJobHandle(from: jobRaw) === job)
            #expect(runtimeAsyncTask(from: taskRaw) === task)
        }
        #expect(runtimeCoroutineScope(from: scopeRaw) == nil)
        #expect(runtimeJobHandle(from: jobRaw) == nil)
        #expect(runtimeAsyncTask(from: taskRaw) == nil)
    }

    @Test("handles of a different live type do not resolve")
    func mismatchedTypeDoesNotResolve() {
        let scope = RuntimeCoroutineScope()
        let raw = Int(bitPattern: Unmanaged.passUnretained(scope).toOpaque())
        #expect(runtimeContinuationState(from: raw) == nil)
        #expect(runtimeJobHandle(from: raw) == nil)
        #expect(runtimeAsyncTask(from: raw) == nil)
        #expect(runtimeCoroutineScope(from: raw) === scope)
    }

    @Test("zero and unmapped handles resolve to nil")
    func invalidHandlesResolveToNil() {
        #expect(runtimeContinuationState(from: 0) == nil)
        #expect(runtimeCoroutineScope(from: 0) == nil)
        #expect(runtimeJobHandle(from: 0) == nil)
        #expect(runtimeAsyncTask(from: 0) == nil)
    }

    @Test("a resolved strong reference keeps the object alive past the runtime release")
    func resolvedHandleKeepsObjectAliveAfterRelease() {
        let raw = kk_coroutine_continuation_new(5)
        let resolved = runtimeContinuationState(from: raw)
        #expect(resolved != nil)

        // The runtime drops its own retain while the resolver holds a strong
        // reference: the object must remain live — and keep resolving — for as
        // long as `resolved` is held.
        _ = kk_coroutine_state_exit(raw, 0)
        #expect(resolved?.functionID == 5)
        #expect(runtimeContinuationState(from: raw) === resolved)
    }

    @Test("resolve racing a release never dereferences a freed object")
    func resolveRacingReleaseNeverReadsFreedMemory() {
        // KUU-814: the resolver used to check liveness under the registry lock
        // and only take an unretained value after dropping it, so a concurrent
        // release could free the object mid-resolution. Resolution is now an
        // atomic strong-retain, so this loop is a crash regression test.
        for _ in 0..<128 {
            let raw = kk_coroutine_continuation_new(1)
            let group = DispatchGroup()
            for _ in 0..<4 {
                DispatchQueue.global().async(group: group) {
                    for _ in 0..<250 {
                        _ = runtimeContinuationState(from: raw)
                    }
                }
            }
            DispatchQueue.global().async(group: group) {
                _ = kk_coroutine_state_exit(raw, 0)
            }
            group.wait()
        }
    }
}

@Suite
struct RuntimeCoroutineContextKeyTypeTests {
    @Test
    func interceptorAndDispatcherKeysPreserveNominalTypes() {
        let interceptorKey = kk_continuation_interceptor_key()
        let dispatcherKey = kk_coroutine_dispatcher_key()
        let keyToken = nominalTypeToken(for: "kotlin.coroutines.CoroutineContext.Key")
        let interceptorToken = nominalTypeToken(for: "kotlin.coroutines.ContinuationInterceptor.Key")
        let dispatcherToken = nominalTypeToken(for: "kotlinx.coroutines.CoroutineDispatcher.Key")

        #expect(kk_continuation_interceptor_key() == interceptorKey)
        #expect(kk_coroutine_dispatcher_key() == dispatcherKey)
        #expect(interceptorKey != dispatcherKey)
        #expect(kk_op_is(interceptorKey, keyToken) == 1)
        #expect(kk_op_is(dispatcherKey, keyToken) == 1)
        #expect(kk_op_is(interceptorKey, interceptorToken) == 1)
        #expect(kk_op_is(dispatcherKey, dispatcherToken) == 1)
        #expect(kk_op_is(interceptorKey, dispatcherToken) == 0)
        #expect(kk_op_is(dispatcherKey, interceptorToken) == 0)
        for key in [interceptorKey, dispatcherKey] {
            #expect(kk_op_safe_cast(key, keyToken) == key)
            #expect(kk_op_is(key, nominalTypeToken(for: "kotlin.coroutines.CoroutineContext.Element")) == 0)
            #expect(kk_op_is(key, nominalTypeToken(for: "kotlin.coroutines.ContinuationInterceptor")) == 0)
        }
    }

    @Test
    func exceptionHandlerKeyPreservesNominalType() {
        let handlerKey = kk_exception_handler_key()
        let interceptorKey = kk_continuation_interceptor_key()
        let dispatcherKey = kk_coroutine_dispatcher_key()
        let keyToken = nominalTypeToken(for: "kotlin.coroutines.CoroutineContext.Key")
        let handlerToken = nominalTypeToken(for: "kotlinx.coroutines.CoroutineExceptionHandler.Key")
        let elementToken = nominalTypeToken(for: "kotlin.coroutines.CoroutineContext.Element")
        let dispatcherToken = nominalTypeToken(for: "kotlinx.coroutines.CoroutineDispatcher.Key")
        let interceptorToken = nominalTypeToken(for: "kotlin.coroutines.ContinuationInterceptor.Key")

        #expect(kk_exception_handler_key() == handlerKey)
        #expect(handlerKey != interceptorKey)
        #expect(handlerKey != dispatcherKey)
        #expect(kk_op_is(handlerKey, keyToken) == 1)
        #expect(kk_op_is(handlerKey, handlerToken) == 1)
        #expect(kk_op_safe_cast(handlerKey, keyToken) == handlerKey)
        #expect(kk_op_safe_cast(handlerKey, handlerToken) == handlerKey)
        #expect(kk_op_is(handlerKey, elementToken) == 0)
        #expect(kk_op_is(handlerKey, dispatcherToken) == 0)
        #expect(kk_op_is(handlerKey, interceptorToken) == 0)
        #expect(kk_op_is(interceptorKey, handlerToken) == 0)
        #expect(kk_op_is(dispatcherKey, handlerToken) == 0)
    }
}

@Suite(.runtimeIsolation(.all))
struct RuntimeCoroutineNameTypeTests {
    @Test
    func coroutineNameCreationRetainsNominalAndContextTypes() {
        let direct = kk_coroutine_name_create(runtimeRegisterObject(RuntimeStringBox("first")))
        let generated = RuntimeCoroutineContext(name: "fallback").nameHandleRaw
        let nameType = nominalTypeToken(for: "kotlinx.coroutines.CoroutineName")
        let elementType = nominalTypeToken(for: "kotlin.coroutines.CoroutineContext.Element")
        let contextType = nominalTypeToken(for: "kotlin.coroutines.CoroutineContext")
        let otherType = nominalTypeToken(for: "kotlinx.coroutines.Job")
        let key = kk_coroutine_name_key()
        for value in [direct, generated] {
            #expect(kk_op_is(value, nameType) == 1)
            #expect(kk_op_is(value, elementType) == 1)
            #expect(kk_op_is(value, contextType) == 1)
            #expect(kk_op_is(value, otherType) == 0)
            var thrown = 0
            #expect(kk_op_cast(value, nameType, &thrown) == value)
            #expect(thrown == 0)
            #expect(kk_context_get(value, key) == value)
        }
        let combined = kk_context_plus(kk_dispatcher_default(), direct)
        #expect(kk_context_get(combined, key) == direct)
        #expect(kk_context_get(0, key) == runtimeNullSentinelInt)
    }
}
