import Foundation
@testable import Runtime
import Testing

private func collectCallbackRoots() {
    let threadID = runtimeGCCurrentThreadID()
    runtimeStorage.withGCLock { state in
        clearTransientReturnHandoffsLocked(threadID: threadID, state: &state)
    }
    kk_gc_collect()
}

private func callbackCaptureIsLive(_ weak: Int) -> Bool {
    kk_weak_ref_get(weak) != runtimeNullSentinelInt
}

private let rootLivenessCallback: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { capture, cause, thrown in
    // Confirm the scheduled callback still owns its raw capture inside
    // invocation. If the witness is lost, never read the reclaimed handle.
    collectCallbackRoots()
    guard resolveRuntimeHandle(capture, as: RuntimeObjectBox.self) != nil else {
        thrown?.pointee = runtimeAllocateIllegalStateException(message: "Callback capture was collected")
        return 0
    }
    let events = kk_array_get(capture, 0, nil)
    _ = kk_array_set(events, 0, kk_array_get(events, 0, nil) + 1, nil)
    _ = kk_array_set(events, 1, cause, nil)
    thrown?.pointee = 0
    return 0
}

private let rootLivenessCallbackFn = unsafeBitCast(rootLivenessCallback, to: Int.self)

private func makeCallbackCapture(_ events: Int, callable: Bool) -> Int {
    let object = kk_object_new(1, 0)
    _ = kk_array_set(object, 0, events, nil)
    if callable {
        // Same ordinary Function1 object ABI used by object dispatch tests.
        let typeID = runtimeStableNominalTypeID(fqName: "kotlin.Function.Function1")
        _ = kk_object_register_itable_iface(object, Int(typeID), 3)
        _ = kk_object_register_itable_method(object, 3, 0, rootLivenessCallbackFn)
    }
    return object
}

@Suite(.runtimeIsolation(.gcOnly))
struct RuntimeDeferredCallbackOwnershipTests {
    @Test(arguments: ["complete", "dispose", "cancel"])
    func jobCompletionOwnsRawCaptureUntilRemoval(mode: String) {
        let job = RuntimeJobHandle()
        job.markStarted()
        let raw = runtimeRegisterObject(job)
        defer { _ = runtimeReleaseObject(raw) }
        let events = kk_object_new(2, 0)
        let cause = runtimeAllocateCancellationException(message: "stop")
        let roots = [events, cause].map(RuntimeGCRootedValue.init)
        defer { withExtendedLifetime(roots) {} }
        let capture = makeCallbackCapture(events, callable: false)
        var captureRoot: RuntimeGCRootedValue? = RuntimeGCRootedValue(capture)
        defer { withExtendedLifetime(captureRoot) {} }
        let weak = kk_weak_ref_create(capture)
        let weakRoot = RuntimeGCRootedValue(weak)
        defer { withExtendedLifetime(weakRoot) {} }
        let id = __kk_job_invoke_on_completion(raw, mode == "cancel" ? 1 : 0, 1, rootLivenessCallbackFn, capture)
        #expect(id != 0)
        captureRoot = nil
        collectCallbackRoots()
        let live = callbackCaptureIsLive(weak)
        #expect(live)
        if !live {
            // Dispose without invoking a stale capture in the old baseline.
            __kk_job_dispose_handle(raw, id)
            _ = job.complete(with: 0)
            return
        }
        if mode == "dispose" {
            __kk_job_dispose_handle(raw, id)
            __kk_job_dispose_handle(raw, id)
            collectCallbackRoots()
            #expect(!callbackCaptureIsLive(weak))
            #expect(job.complete(with: 0))
            #expect(kk_array_get(events, 0, nil) == 0)
            return
        }
        // Retire the weak-read handoff. Scheduled ownership, not the caller's
        // temporary weak result, must keep the capture alive during the call.
        collectCallbackRoots()
        let stillLive = callbackCaptureIsLive(weak)
        #expect(stillLive)
        guard stillLive else {
            __kk_job_dispose_handle(raw, id)
            _ = job.complete(with: 0)
            return
        }
        if mode == "cancel" {
            #expect(job.cancel(cause: cause))
            #expect(kk_array_get(events, 1, nil) == cause)
            collectCallbackRoots()
            #expect(!callbackCaptureIsLive(weak))
            #expect(job.complete(with: 0))
        } else {
            #expect(job.complete(with: 0))
            #expect(kk_array_get(events, 1, nil) == runtimeNullSentinelInt)
        }
        #expect(kk_array_get(events, 0, nil) == 1)
        collectCallbackRoots()
        #expect(!callbackCaptureIsLive(weak))
    }

    @Test(arguments: [false, true])
    func terminalJobRegistrationDoesNotRetainCapture(invokeImmediately: Bool) {
        let job = RuntimeJobHandle()
        let raw = runtimeRegisterObject(job)
        defer { _ = runtimeReleaseObject(raw) }
        #expect(job.complete(with: 0))
        let events = kk_object_new(2, 0)
        let eventsRoot = RuntimeGCRootedValue(events)
        defer { withExtendedLifetime(eventsRoot) {} }
        let capture = makeCallbackCapture(events, callable: false)
        var captureRoot: RuntimeGCRootedValue? = RuntimeGCRootedValue(capture)
        defer { withExtendedLifetime(captureRoot) {} }
        let weak = kk_weak_ref_create(capture)
        let weakRoot = RuntimeGCRootedValue(weak)
        defer { withExtendedLifetime(weakRoot) {} }
        let id = __kk_job_invoke_on_completion(raw, 0, invokeImmediately ? 1 : 0, rootLivenessCallbackFn, capture)
        #expect(id == 0)
        #expect(kk_array_get(events, 0, nil) == (invokeImmediately ? 1 : 0))
        captureRoot = nil
        collectCallbackRoots()
        #expect(!callbackCaptureIsLive(weak))
    }

    @Test(arguments: ["handler", "resumeDiscard", "boxedControl"])
    func cancellableContinuationOwnsOrdinaryCallableUntilRemoval(mode: String) {
        let parent = RuntimeJobHandle()
        parent.markStarted()
        let delegate = kk_coroutine_continuation_new(734500)
        runtimeContinuationState(from: delegate)?.jobHandle = parent
        let handle = __kk_cancellable_continuation_new(delegate)
        let events = kk_object_new(2, 0)
        let cause = runtimeAllocateCancellationException(message: "stop")
        let roots = [events, cause].map(RuntimeGCRootedValue.init)
        defer { withExtendedLifetime(roots) {} }
        let capture = makeCallbackCapture(events, callable: mode != "boxedControl")
        var captureRoot: RuntimeGCRootedValue? = RuntimeGCRootedValue(capture)
        defer { withExtendedLifetime(captureRoot) {} }
        let weak = kk_weak_ref_create(capture)
        let weakRoot = RuntimeGCRootedValue(weak)
        defer { withExtendedLifetime(weakRoot) {} }
        var thrown = 0
        let function = mode == "boxedControl" ? kk_function_create_1(rootLivenessCallbackFn, capture, &thrown) : capture
        var functionRoot: RuntimeGCRootedValue? = RuntimeGCRootedValue(function)
        defer { withExtendedLifetime(functionRoot) {} }
        #expect(thrown == 0)
        if mode == "resumeDiscard" {
            __kk_cancellable_continuation_resume(handle, runtimeResultSuccess(42), function, &thrown)
        } else {
            __kk_cancellable_continuation_invoke_on_cancellation(handle, function, &thrown)
        }
        #expect(thrown == 0)
        captureRoot = nil
        functionRoot = nil
        collectCallbackRoots()
        let live = callbackCaptureIsLive(weak)
        #expect(live)
        var invoke = false
        if live {
            collectCallbackRoots()
            invoke = callbackCaptureIsLive(weak)
            #expect(invoke)
        }
        if invoke {
            if mode == "resumeDiscard" {
                #expect(parent.cancel(cause: cause))
                _ = __kk_cancellable_continuation_get_result(handle, &thrown)
                #expect(thrown == cause)
                collectCallbackRoots()
                #expect(!callbackCaptureIsLive(weak))
            } else {
                #expect(__kk_cancellable_continuation_cancel(handle, cause) == 1)
                #expect(__kk_cancellable_continuation_cancel(handle, cause) == 0)
            }
            #expect(kk_array_get(events, 0, nil) == 1)
            #expect(kk_array_get(events, 1, nil) == cause)
        }
        // On the old dead-capture path, release the registered owner before
        // delegate/parent cleanup. Do not call the dead callback or its handle.
        let released = kk_object_release(handle)
        #expect(released == 1)
        guard released == 1 else { return }
        _ = kk_coroutine_state_exit(delegate, 0)
        _ = parent.complete(with: 0)
        // Existing boxed function owners retain their managed capture until
        // that independent registered owner is explicitly released as well.
        if mode == "boxedControl" { #expect(kk_object_release(function) == 1) }
        collectCallbackRoots()
        #expect(!callbackCaptureIsLive(weak))
    }
}
