import Dispatch
import Foundation
@testable import Runtime
import Testing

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

import Dispatch
import Foundation
@testable import Runtime
import Testing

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
