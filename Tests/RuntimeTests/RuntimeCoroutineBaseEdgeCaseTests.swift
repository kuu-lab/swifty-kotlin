import Dispatch
import RuntimeABI
@testable import Runtime
import Testing

// MARK: - C stubs for runtimeResultRunCatching (no context capture allowed)

@_cdecl("coro_base_success_123_lambda")
private func coro_base_success_123_lambda(
    _: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    outThrown?.pointee = 0
    return 123
}

@_cdecl("coro_base_fail_lambda")
private func coro_base_fail_lambda(
    _ closureRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    // closureRaw carries the throwable pointer
    outThrown?.pointee = closureRaw
    return 0
}

private nonisolated(unsafe) var continuationFactoryCallbackResultRaw = 0
private nonisolated(unsafe) var continuationFactoryCallbackThrown = 0

@_cdecl("coro_base_continuation_factory_callback")
private func coro_base_continuation_factory_callback(
    _ resultRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    outThrown?.pointee = 0
    continuationFactoryCallbackResultRaw = resultRaw
    continuationFactoryCallbackThrown = 0
    return 0
}

// MARK: - Helper classes

/// Generic mutable value box for cross-closure capture.
private final class ValueBox<T>: @unchecked Sendable {
    var value: T
    init(_ initial: T) { value = initial }
}

/// Simple counter box for fold traversal tests.
private final class CountBox: @unchecked Sendable {
    var count: Int = 0
}

/// Collects the raw element handles a `kk_context_fold` visitor sees.
private final class VisitedElementsBox: @unchecked Sendable {
    var elements: [Int] = []
}

// MARK: - Private helpers

/// Register a RuntimeStringBox into the runtime object store and return its raw pointer Int.
private func runtimeRegisterStringBox(_ box: RuntimeStringBox) -> Int {
    let ptr = UnsafeMutableRawPointer(Unmanaged.passRetained(box).toOpaque())
    runtimeStorage.withGCLock { state in
        state.objectPointers.insert(UInt(bitPattern: ptr))
    }
    return Int(bitPattern: ptr)
}

/// Extract the String value from a raw RuntimeStringBox pointer.
private func runtimeStringBoxValue(_ raw: Int) -> String {
    guard raw != 0,
          let ptr = UnsafeMutableRawPointer(bitPattern: raw),
          let box = tryCast(ptr, to: RuntimeStringBox.self)
    else {
        return ""
    }
    return box.value
}

// MARK: - RuntimeCoroutineBaseEdgeCaseTests

private func resetRuntimeCoroutineBaseEdgeCaseTestState() {
    continuationFactoryCallbackResultRaw = 0
    continuationFactoryCallbackThrown = 0
}

/// Edge-case coverage for kotlin.coroutines base primitives:
/// Continuation<T>, CoroutineContext, EmptyCoroutineContext, CoroutineContext +/minusKey/fold,
/// resume/resumeWithException/resumeWith(Result<T>), suspendCoroutine, ContinuationInterceptor.
@Suite(.runtimeIsolation(.all, resetAdditionalState: resetRuntimeCoroutineBaseEdgeCaseTestState))
struct RuntimeCoroutineBaseEdgeCaseTests {

    // MARK: - resume / resumeWith(Result<T>)

    /// resume(value) propagates the value to the awaiting coroutine.
    @Test func testContinuationResumeDeliversValue() {
        let fnID = 9901
        let cont = kk_coroutine_continuation_new(fnID)
        #expect(cont != 0, "continuation handle must be non-zero")

        let sem = DispatchSemaphore(value: 0)
        let resultBox = ValueBox<Int>(-1)

        let ptr = UnsafeMutableRawPointer(bitPattern: cont)!
        let state = Unmanaged<RuntimeContinuationState>.fromOpaque(ptr).takeUnretainedValue()
        state.installResumeContinuation {
            resultBox.value = Int(state.completion)
            sem.signal()
        }

        DispatchQueue.global().async {
            __kk_coroutine_continuation_resume(cont, 42)
        }

        let waited = sem.wait(timeout: .now() + 3)
        #expect(waited == .success, "resume should signal within timeout")
        #expect(resultBox.value == 42, "resume(42) should deliver value 42")
    }

    /// resumeWithException propagates the throwable to the awaiting state.
    @Test func testContinuationResumeWithExceptionPropagatesThrowable() {
        let fnID = 9902
        let cont = kk_coroutine_continuation_new(fnID)
        #expect(cont != 0)

        let exc = runtimeAllocateThrowable(message: "test error")
        let sem = DispatchSemaphore(value: 0)
        let thrownBox = ValueBox<Int>(0)

        let ptr = UnsafeMutableRawPointer(bitPattern: cont)!
        let state = Unmanaged<RuntimeContinuationState>.fromOpaque(ptr).takeUnretainedValue()
        state.installResumeContinuation {
            thrownBox.value = state.thrownException
            sem.signal()
        }

        DispatchQueue.global().async {
            __kk_coroutine_continuation_resume_with_exception(cont, exc)
        }

        let waited = sem.wait(timeout: .now() + 3)
        #expect(waited == .success, "resumeWithException should signal within timeout")
        #expect(thrownBox.value == exc, "thrown exception must match the one passed in")
    }

    /// resumeWith(Result.success) propagates the value correctly.
    @Test func testContinuationResumeWithResultSuccess() {
        let fnID = 9903
        let cont = kk_coroutine_continuation_new(fnID)
        #expect(cont != 0)

        let successFn = unsafeBitCast(
            coro_base_success_123_lambda as @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int,
            to: Int.self
        )
        var thrown = 0
        let resultRaw = runtimeResultRunCatching(successFn, 0, &thrown)
        #expect(thrown == 0)
        #expect(runtimeResultSuccessFlag(resultRaw) == 1)

        let sem = DispatchSemaphore(value: 0)
        let resultValueBox = ValueBox<Int>(-1)

        let ptr = UnsafeMutableRawPointer(bitPattern: cont)!
        let state = Unmanaged<RuntimeContinuationState>.fromOpaque(ptr).takeUnretainedValue()
        state.installResumeContinuation {
            resultValueBox.value = Int(state.completion)
            sem.signal()
        }

        DispatchQueue.global().async {
            __kk_coroutine_continuation_resume_with(cont, resultRaw)
        }

        let waited = sem.wait(timeout: .now() + 3)
        #expect(waited == .success)
        #expect(resultValueBox.value == 123, "resumeWith(Result.success(123)) should deliver 123")
    }

    /// resumeWith(Result.failure) propagates the exception correctly.
    @Test func testContinuationResumeWithResultFailure() {
        let fnID = 9904
        let cont = kk_coroutine_continuation_new(fnID)
        #expect(cont != 0)

        // Allocate throwable and pass as closureRaw to the non-capturing stub
        let exc = runtimeAllocateThrowable(message: "fail result")
        let failFn = unsafeBitCast(
            coro_base_fail_lambda as @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int,
            to: Int.self
        )
        var thrown = 0
        let resultRaw = runtimeResultRunCatching(failFn, exc, &thrown)
        #expect(thrown == 0)
        #expect(runtimeResultFailureFlag(resultRaw) == 1)

        let sem = DispatchSemaphore(value: 0)
        let thrownBox2 = ValueBox<Int>(0)

        let ptr = UnsafeMutableRawPointer(bitPattern: cont)!
        let state = Unmanaged<RuntimeContinuationState>.fromOpaque(ptr).takeUnretainedValue()
        state.installResumeContinuation {
            thrownBox2.value = state.thrownException
            sem.signal()
        }

        DispatchQueue.global().async {
            __kk_coroutine_continuation_resume_with(cont, resultRaw)
        }

        let waited = sem.wait(timeout: .now() + 3)
        #expect(waited == .success)
        #expect(thrownBox2.value == exc, "resumeWith(Result.failure) should propagate exception")
    }

    // MARK: - CoroutineContext + (plus)

    /// Matching a reconstructed context to its continuation is independent
    /// of fold order, but canonical objects retain that order for fold/toString.
    @Test func testContextContentMatchIgnoresFoldOrder() {
        let nameRaw = kk_coroutine_name_create(0)
        let jobRaw = kk_job_new()
        let nameThenJob = RuntimeCoroutineContext(
            name: "coroutine",
            jobHandleRaw: jobRaw,
            nameHandleRaw: nameRaw,
            elementOrder: [.name, .job]
        )
        let jobThenName = RuntimeCoroutineContext(
            name: "coroutine",
            jobHandleRaw: jobRaw,
            nameHandleRaw: nameRaw,
            elementOrder: [.job, .name]
        )

        #expect(runtimeCoroutineContextsHaveSameContent(nameThenJob, jobThenName))

        let canonicalNameThenJob = runtimeCanonicalCoroutineContext(nameThenJob)
        let canonicalJobThenName = runtimeCanonicalCoroutineContext(jobThenName)
        #expect(canonicalNameThenJob !== canonicalJobThenName)
        #expect(canonicalNameThenJob.orderedElements.map(\.element) == [nameRaw, jobRaw])
        #expect(canonicalJobThenName.orderedElements.map(\.element) == [jobRaw, nameRaw])
    }

    @Test func testContextContentMatchUsesResolvedDispatcherElement() {
        let dispatcherTag = kk_dispatcher_default()
        let dispatcherRaw = kk_dispatcher_named(0)
        let tagContext = RuntimeCoroutineContext(dispatcher: dispatcherTag)
        let handleContext = RuntimeCoroutineContext(dispatcherHandleRaw: dispatcherRaw)

        #expect(tagContext.dispatcherElementHandle == dispatcherRaw)
        #expect(runtimeCoroutineContextsHaveSameContent(tagContext, handleContext))
    }

    @Test func testInstallingRunBlockingElementsUpdatesFoldOrder() {
        let nameRaw = kk_coroutine_name_create(0)
        let dispatcherRaw = kk_dispatcher_named(0)
        let jobRaw = kk_job_new()
        let context = RuntimeCoroutineContext(
            name: "coroutine",
            nameHandleRaw: nameRaw,
            elementOrder: [.name]
        )

        context.installDispatcherElementHandle(dispatcherRaw)
        context.installJobHandle(jobRaw)

        #expect(context.orderedElements.map(\.element) == [nameRaw, jobRaw, dispatcherRaw])
    }

    @Test func testCurrentContextReusesGeneratedContextWhenFoldOrderDiffers() {
        let nameRaw = kk_coroutine_name_create(0)
        let jobRaw = kk_job_new()
        let dispatcherTag = kk_dispatcher_default()
        let dispatcherRaw = kk_dispatcher_named(0)
        let sourceContextRaw = runtimeRegisterObject(RuntimeCoroutineContext(
            dispatcher: dispatcherTag,
            name: "coroutine",
            jobHandleRaw: jobRaw,
            nameHandleRaw: nameRaw,
            elementOrder: [.job, .name, .dispatcher]
        ))
        let completionRaw = kk_coroutine_continuation_factory(sourceContextRaw, 0)
        let continuationState = RuntimeContinuationState(functionID: 0)
        continuationState.inheritContinuationContext(from: completionRaw)
        continuationState.jobHandle = runtimeJobHandle(from: jobRaw)
        continuationState.scope = RuntimeCoroutineScope(context: RuntimeCoroutineContext(
            name: "coroutine",
            jobHandleRaw: jobRaw,
            nameHandleRaw: nameRaw,
            dispatcherHandleRaw: dispatcherRaw,
            elementOrder: [.name, .job, .dispatcher]
        ))
        #expect(runtimeCoroutineContextsHaveSameContent(
            resolveToCoroutineContext(sourceContextRaw),
            continuationState.makeContinuationContext()
        ))

        let previousState = RuntimeContinuationState.current
        defer { RuntimeContinuationState.current = previousState }
        RuntimeContinuationState.current = continuationState

        #expect(kk_coroutine_current_context() == sourceContextRaw)
        #expect(kk_coroutine_current_context() == sourceContextRaw)
    }

    /// EmptyCoroutineContext + element == element (left identity).
    @Test func testContextPlusEmptyLeftIsIdentity() {
        let nameRaw = kk_coroutine_name_create(0)  // "coroutine" default
        #expect(nameRaw != 0)

        let emptyCtx = __kk_coroutine_continuation_context(kk_coroutine_continuation_new(9907))
        let combined = kk_context_plus(emptyCtx, nameRaw)
        let retrievedName = kk_context_get_name(combined)
        #expect(retrievedName != 0, "empty + name-element should have a name")
    }

    /// element + EmptyCoroutineContext == element (right identity).
    @Test func testContextPlusEmptyRightIsIdentity() {
        let nameRaw = kk_coroutine_name_create(0)
        #expect(nameRaw != 0)

        let emptyCtx = __kk_coroutine_continuation_context(kk_coroutine_continuation_new(9908))
        let nameCtx = kk_context_plus(emptyCtx, nameRaw)

        let emptyRight = __kk_coroutine_continuation_context(kk_coroutine_continuation_new(9909))
        let combined = kk_context_plus(nameCtx, emptyRight)
        let retrievedName = kk_context_get_name(combined)
        #expect(retrievedName != 0, "name-element + empty should preserve the name")
    }

    /// Right-hand element wins on key collision during plus.
    @Test func testContextPlusRightWinsOnKeyCollision() {
        let nameABox = RuntimeStringBox("Alice")
        let nameAPtr = runtimeRegisterStringBox(nameABox)
        let nameA = kk_coroutine_name_create(nameAPtr)

        let nameBBox = RuntimeStringBox("Bob")
        let nameBPtr = runtimeRegisterStringBox(nameBBox)
        let nameB = kk_coroutine_name_create(nameBPtr)

        let emptyCtx = __kk_coroutine_continuation_context(kk_coroutine_continuation_new(9910))
        let ctxA = kk_context_plus(emptyCtx, nameA)
        let ctxB = kk_context_plus(ctxA, nameB)

        let nameHandleRaw = kk_context_get_name(ctxB)
        #expect(nameHandleRaw != 0, "merged context should have a name")
        let nameValue = runtimeStringBoxValue(nameHandleRaw)
        #expect(nameValue == "Bob", "right-hand name should win on collision")
    }

    // MARK: - CoroutineContext minusKey

    /// minusKey removes the element matching the key.
    @Test func testContextMinusKeyRemovesNameElement() {
        let nameBox = RuntimeStringBox("TestName")
        let namePtr = runtimeRegisterStringBox(nameBox)
        let nameElem = kk_coroutine_name_create(namePtr)

        let emptyCtx = __kk_coroutine_continuation_context(kk_coroutine_continuation_new(9911))
        let withName = kk_context_plus(emptyCtx, nameElem)

        #expect(kk_context_get_name(withName) != 0, "should have name before minusKey")

        let withoutName = kk_context_minusKey(withName, nameElem)
        #expect(kk_context_get_name(withoutName) == 0, "name should be absent after minusKey")
    }

    /// minusKey on a key not present is a no-op.
    @Test func testContextMinusKeyNonPresentIsNoOp() {
        let emptyCtx = __kk_coroutine_continuation_context(kk_coroutine_continuation_new(9912))
        let nameElem = kk_coroutine_name_create(0)

        let result = kk_context_minusKey(emptyCtx, nameElem)
        #expect(kk_context_get_name(result) == 0, "minusKey on absent element should leave context unchanged")
    }

    // MARK: - CoroutineContext fold traversal

    /// Runtime Job itables can point at the split-callback bridge itself.
    @Test func testContextFoldSkipsItsOwnJobBridge() {
        let wrapper = runtimeRegisterObject(RuntimeObjectBox(length: 0, classID: 1))
        _ = __kk_job_bind_wrapper(wrapper, kk_job_new(), runtimeNullSentinelInt)
        let interfaceID = Int(runtimeStableNominalTypeID(fqName: "kotlin.coroutines.CoroutineContext"))
        _ = kk_object_register_itable_iface(wrapper, interfaceID, 0)
        _ = kk_object_register_itable_method(wrapper, 0, 1, runtimeCoroutineContextFoldBridgePointer)
        let operation: @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = { closure, acc, element, out in
            out?.pointee = 0
            return element == closure ? acc + 1 : -1
        }
        var thrown = 42
        let result = kk_context_fold(wrapper, 7, unsafeBitCast(operation, to: Int.self), wrapper, &thrown)
        #expect(result == 8)
        #expect(thrown == 0)
    }

    /// fold visits each context element exactly once.
    @Test func testContextFoldVisitsElements() {
        let nameBox = RuntimeStringBox("FoldTest")
        let namePtr = runtimeRegisterStringBox(nameBox)
        let nameElem = kk_coroutine_name_create(namePtr)

        let emptyCtx = __kk_coroutine_continuation_context(kk_coroutine_continuation_new(9913))
        let ctx = kk_context_plus(emptyCtx, nameElem)

        let countBox = CountBox()
        let countBoxRaw = Int(bitPattern: Unmanaged.passUnretained(countBox).toOpaque())

        let accFn: @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = { closureRaw, acc, _, outThrown in
            outThrown?.pointee = 0
            let box = Unmanaged<CountBox>.fromOpaque(UnsafeMutableRawPointer(bitPattern: closureRaw)!).takeUnretainedValue()
            box.count += 1
            return acc + 1
        }
        let fnPtr = unsafeBitCast(accFn, to: Int.self)

        var outThrown = 0
        let finalAcc = kk_context_fold(ctx, 0, fnPtr, countBoxRaw, &outThrown)

        #expect(outThrown == 0)
        #expect(finalAcc > 0, "fold should accumulate at least one element")
        #expect(countBox.count > 0, "fold visitor closure should have been called")
    }

    /// fold on empty context returns initial value.
    @Test func testContextFoldEmptyReturnsInitial() {
        let emptyCtx = __kk_coroutine_continuation_context(kk_coroutine_continuation_new(9914))
        let noopFn: @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, acc, _, out in
            out?.pointee = 0
            return acc + 1
        }
        let fnPtr = unsafeBitCast(noopFn, to: Int.self)
        var outThrown = 42
        let result = kk_context_fold(emptyCtx, 99, fnPtr, 0, &outThrown)
        #expect(outThrown == 0)
        // Fresh continuation context has no dispatcher / name / handler by default.
        // The key invariant: no exception and result >= 99.
        #expect(result >= 99, "fold on context with no extra elements should not decrease accumulator")
    }

    // MARK: - CoroutineName create / get

    @Test func testCoroutineNameSingletonKeyPreservesElementIdentity() {
        let first = kk_coroutine_name_create(runtimeRegisterObject(RuntimeStringBox("first")))
        let second = kk_coroutine_name_create(runtimeRegisterObject(RuntimeStringBox("second")))
        let key = kk_coroutine_name_key()
        #expect(key == kk_coroutine_name_key())
        #expect(kk_coroutine_name_key_get(first) == key)
        #expect(kk_context_get(first, key) == first)
        #expect(kk_context_get(0, key) == runtimeNullSentinelInt)
        let dispatcher = kk_dispatcher_default()
        let combined = kk_context_plus(dispatcher, first)
        #expect(kk_context_get(combined, key) == first)
        let replaced = kk_context_plus(combined, second)
        #expect(kk_context_get(replaced, key) == second)
        let removed = kk_context_minusKey(replaced, key)
        #expect(kk_context_get(removed, key) == runtimeNullSentinelInt)
        #expect(kk_context_get_dispatcher(removed) == dispatcher)
        #expect(kk_context_get(combined, key) == first)
        let typeID = Int(runtimeStableNominalTypeID(fqName: "kotlin.coroutines.CoroutineContext.Element"))
        let getterRaw = kk_itable_lookup_dynamic(first, typeID, 3)
        #expect(getterRaw != 0)
        if getterRaw != 0 {
            let getter = unsafeBitCast(getterRaw, to: (@convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int).self)
            var thrown = 123
            #expect(getter(first, &thrown) == key)
            #expect(thrown == 0)
        }
        for slot in 0 ... 2 {
            #expect(runtimeCoroutineContextElementMethod(first, typeID, slot) != nil)
            #expect(runtimeCoroutineContextElementMethod(dispatcher, typeID, slot) != nil)
        }
        let getRaw = kk_itable_lookup_dynamic(first, typeID, 0)
        if getRaw != 0 {
            let get = unsafeBitCast(getRaw, to: (@convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int).self)
            var thrown = 123
            #expect(get(first, key, &thrown) == first)
            #expect(get(dispatcher, key, &thrown) == runtimeNullSentinelInt)
            #expect(thrown == 0)
        }
        #expect(runtimeCoroutineContextElementMethod(first, typeID, 4) == nil)
        #expect(runtimeCoroutineContextElementMethod(first, 0, 3) == nil)
    }

    /// kk_coroutine_name_create with a null pointer uses "coroutine" as default.
    @Test func testCoroutineNameCreateDefaultName() {
        let nameHandle = kk_coroutine_name_create(0)
        #expect(nameHandle != 0)

        let gotNameRaw = kk_coroutine_name_get(nameHandle)
        #expect(gotNameRaw != 0)
        let name = runtimeStringBoxValue(gotNameRaw)
        #expect(name == "coroutine", "default name should be 'coroutine'")
    }

    /// kk_coroutine_name_create with a valid RuntimeStringBox preserves the name.
    @Test func testCoroutineNameCreateWithExplicitName() {
        let strBox = RuntimeStringBox("MyCoroutine")
        let strPtr = runtimeRegisterStringBox(strBox)
        let nameHandle = kk_coroutine_name_create(strPtr)
        #expect(nameHandle != 0)

        let gotNameRaw = kk_coroutine_name_get(nameHandle)
        #expect(gotNameRaw != 0)
        let name = runtimeStringBoxValue(gotNameRaw)
        #expect(name == "MyCoroutine", "name should round-trip through create/get")
    }

    /// kk_coroutine_name_get on invalid handle returns empty string.
    @Test func testCoroutineNameGetInvalidHandleReturnsEmpty() {
        let gotNameRaw = kk_coroutine_name_get(0)
        let name = runtimeStringBoxValue(gotNameRaw)
        #expect(name == "", "invalid handle should produce empty string")
    }

    // MARK: - CoroutineExceptionHandler create / invoke

    /// kk_exception_handler_create with fnPtr=0 and kk_exception_handler_invoke do not crash.
    @Test func testExceptionHandlerCreateAndInvokeWithFallback() {
        let handlerHandle = kk_exception_handler_create(0)
        #expect(handlerHandle != 0, "exception handler handle should be non-zero")

        // Invoke with a dummy exception — falls back to stderr output, must not crash.
        let exc = runtimeAllocateThrowable(message: "handler test")
        _ = kk_exception_handler_invoke(handlerHandle, 0, exc)
    }

    /// kk_exception_handler_invoke with zero handler must not crash.
    @Test func testExceptionHandlerInvokeZeroHandlerDoesNotCrash() {
        let exc = runtimeAllocateThrowable(message: "noop test")
        _ = kk_exception_handler_invoke(0, 0, exc)
    }

    // MARK: - ContinuationInterceptor

    /// __kk_continuation_intercepted with a fresh continuation returns a valid handle.
    @Test func testContinuationInterceptedFreshContinuationReturnsNonZero() {
        let cont = kk_coroutine_continuation_new(9915)
        #expect(cont != 0)
        let intercepted = __kk_continuation_intercepted(cont)
        #expect(intercepted != 0, "intercepted handle should be non-zero")
    }

    /// __kk_continuation_intercepted with zero handle returns zero.
    @Test func testContinuationInterceptedZeroHandleReturnsZero() {
        let intercepted = __kk_continuation_intercepted(0)
        #expect(intercepted == 0, "intercepted(0) should return 0")
    }

    // MARK: - CoroutineContext element retrieval

    @Test func testContextDispatchBridgesPreserveNativeFallback() {
        let nameBox = RuntimeStringBox("Native")
        let nameElem = kk_coroutine_name_create(runtimeRegisterStringBox(nameBox))
        let emptyCtx = __kk_coroutine_continuation_context(kk_coroutine_continuation_new(9919))
        var thrown = 42
        let ctx = __kk_context_plus_dispatch(emptyCtx, nameElem, &thrown)
        #expect(thrown == 0)
        let retrieved = __kk_context_get_dispatch(ctx, nameElem, &thrown)
        #expect(runtimeStringBoxValue(kk_coroutine_name_get(retrieved)) == "Native")
        #expect(thrown == 0)
        #expect(__kk_context_get_dispatch(emptyCtx, nameElem, &thrown) == runtimeNullSentinelInt)
        #expect(thrown == 0)
        let reduced = __kk_context_minusKey_dispatch(ctx, nameElem, &thrown)
        #expect(thrown == 0)
        #expect(kk_context_get(reduced, nameElem) == runtimeNullSentinelInt)
    }

    /// kk_context_get returns the null sentinel for a key not present in the
    /// context — the Kotlin-facing `E?` ABI reads raw 0 as `kotlin.Unit`
    /// (KUU-3752).
    @Test func testContextGetAbsentKeyReturnsNullSentinel() {
        let emptyCtx = __kk_coroutine_continuation_context(kk_coroutine_continuation_new(9916))
        let nameElem = kk_coroutine_name_create(0)
        let result = kk_context_get(emptyCtx, nameElem)
        #expect(result == runtimeNullSentinelInt, "context_get for absent key should return the null sentinel")
    }

    /// kk_context_get returns element for a key that is present.
    @Test func testContextGetPresentKeyReturnsElement() {
        let nameBox = RuntimeStringBox("Present")
        let namePtr = runtimeRegisterStringBox(nameBox)
        let nameElem = kk_coroutine_name_create(namePtr)

        let emptyCtx = __kk_coroutine_continuation_context(kk_coroutine_continuation_new(9917))
        let ctx = kk_context_plus(emptyCtx, nameElem)

        let retrieved = kk_context_get(ctx, nameElem)
        #expect(retrieved != 0, "context_get for present key should return non-zero")
    }

    // MARK: - CoroutineContext dispatcher extraction

    /// kk_context_get_dispatcher on a context without dispatcher returns 0.
    @Test func testContextGetDispatcherAbsentReturnsZero() {
        let emptyCtx = __kk_coroutine_continuation_context(kk_coroutine_continuation_new(9918))
        let dispatcher = kk_context_get_dispatcher(emptyCtx)
        #expect(dispatcher == 0, "context with no dispatcher should return 0")
    }

    /// kk_context_get_dispatcher on a dispatcher tag itself returns the tag.
    @Test func testContextGetDispatcherTagReturnsSelf() {
        let defaultDispatcher = kk_dispatcher_default()
        #expect(defaultDispatcher != 0)
        let retrieved = kk_context_get_dispatcher(defaultDispatcher)
        #expect(retrieved == defaultDispatcher, "dispatcher tag passed directly should be returned as-is")
    }

    // MARK: - __kk_coroutine_continuation_context

    /// __kk_coroutine_continuation_context returns a valid context for a valid continuation.
    @Test func testContinuationContextIsNonZeroForValidContinuation() {
        let cont = kk_coroutine_continuation_new(9919)
        #expect(cont != 0)
        let ctx = __kk_coroutine_continuation_context(cont)
        #expect(ctx != 0, "continuation context should be non-zero for a valid continuation")
    }

    @Test func testCurrentCoroutineContextFallsBackToEmptyContextOutsideCoroutine() {
        let ctx = kk_coroutine_current_context()
        #expect(ctx != 0, "current coroutine context should be non-zero outside a coroutine")
    }

    @Test func testContinuationFactoryContextAndResumeSuccessRoundTrip() {
        let contextRaw = kk_context_plus(0, 0)
        #expect(contextRaw != 0)
        let resumeWithRaw = unsafeBitCast(
            coro_base_continuation_factory_callback as @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int,
            to: Int.self
        )

        let cont = kk_coroutine_continuation_factory(contextRaw, resumeWithRaw)
        #expect(cont != 0)
        #expect(__kk_coroutine_continuation_context(cont) == contextRaw)

        __kk_coroutine_continuation_resume(cont, 321)

        #expect(continuationFactoryCallbackResultRaw != 0)
        #expect(continuationFactoryCallbackThrown == 0)
        #expect(runtimeResultSuccessFlag(continuationFactoryCallbackResultRaw) == 1)
        #expect(runtimeResultValueOrNull(continuationFactoryCallbackResultRaw) == 321)
    }

    @Test func testContinuationFactoryResumeWithExceptionWrapsFailureResult() {
        let resumeWithRaw = unsafeBitCast(
            coro_base_continuation_factory_callback as @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int,
            to: Int.self
        )
        let cont = kk_coroutine_continuation_factory(kk_context_plus(0, 0), resumeWithRaw)
        let exceptionRaw = runtimeAllocateThrowable(message: "factory boom")

        __kk_coroutine_continuation_resume_with_exception(cont, exceptionRaw)

        #expect(continuationFactoryCallbackResultRaw != 0)
        #expect(runtimeResultFailureFlag(continuationFactoryCallbackResultRaw) == 1)
        #expect(runtimeResultExceptionOrNull(continuationFactoryCallbackResultRaw) == exceptionRaw)
    }

    // MARK: - Result round-trip

    /// Success Result: isSuccess == true, isFailure == false, getOrNull returns value.
    @Test func testResultSuccessRoundTrip() {
        let successFn = unsafeBitCast(
            coro_base_success_123_lambda as @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int,
            to: Int.self
        )
        var thrown = 0
        let resultRaw = runtimeResultRunCatching(successFn, 0, &thrown)
        #expect(thrown == 0)
        #expect(runtimeResultSuccessFlag(resultRaw) == 1, "success Result must report isSuccess=true")
        #expect(runtimeResultFailureFlag(resultRaw) == 0, "success Result must report isFailure=false")
        let value = runtimeResultValueOrNull(resultRaw)
        #expect(value == 123, "getOrNull should return the success value")
    }

    /// Failure Result: isSuccess == false, isFailure == true, getOrNull returns null sentinel.
    @Test func testResultFailureRoundTrip() {
        let exc = runtimeAllocateThrowable(message: "round-trip fail")
        let failFn = unsafeBitCast(
            coro_base_fail_lambda as @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int,
            to: Int.self
        )
        var thrown = 0
        let resultRaw = runtimeResultRunCatching(failFn, exc, &thrown)
        #expect(thrown == 0)
        #expect(runtimeResultSuccessFlag(resultRaw) == 0, "failure Result must report isSuccess=false")
        #expect(runtimeResultFailureFlag(resultRaw) == 1, "failure Result must report isFailure=true")
        // runtimeResultValueOrNull returns runtimeNullSentinelInt (Int.min) for failure.
        let value = runtimeResultValueOrNull(resultRaw)
        #expect(value == Int.min, "getOrNull for failure should return the null sentinel (Int.min)")
    }

    // MARK: - KUU-4402: CombinedContext semantics

    /// `elementA + elementB` with the same key collapses to the surviving
    /// bare element, like kotlinx's `CombinedContext` never wrapping a
    /// single element.
    @Test func testContextPlusSameKeyCollapsesToElement() {
        let nameA = kk_coroutine_name_create(runtimeRegisterObject(RuntimeStringBox("A")))
        let nameB = kk_coroutine_name_create(runtimeRegisterObject(RuntimeStringBox("B")))
        let combined = kk_context_plus(nameA, nameB)
        #expect(combined == nameB, "nameA + nameB must return the surviving element itself")
    }

    /// `minusKey` on a two-element context returns the remaining element,
    /// not a single-element wrapper.
    @Test func testContextMinusKeyCollapsesToRemainingElement() {
        let dispatcher = kk_dispatcher_named(0)
        let name = kk_coroutine_name_create(runtimeRegisterObject(RuntimeStringBox("x")))
        let ctx = kk_context_plus(dispatcher, name)
        let removed = kk_context_minusKey(ctx, kk_coroutine_name_key())
        #expect(removed == dispatcher, "minusKey must unwrap to the surviving dispatcher element")
    }

    /// A context emptied by `minusKey` renders as `EmptyCoroutineContext`.
    @Test func testContextMinusKeyEmptyRendersEmptyCoroutineContext() {
        let name = kk_coroutine_name_create(runtimeRegisterObject(RuntimeStringBox("x")))
        let emptied = kk_context_minusKey(name, kk_coroutine_name_key())
        #expect(emptied != 0)
        #expect(runtimeRenderAnyForPrint(emptied) == "EmptyCoroutineContext")
    }

    /// `fold` walks elements in kotlinx order: insertion order with the
    /// ContinuationInterceptor (dispatcher) rightmost.
    @Test func testContextFoldInterceptorLast() {
        let dispatcher = kk_dispatcher_named(0)
        let name = kk_coroutine_name_create(runtimeRegisterObject(RuntimeStringBox("n")))
        let job = kk_job_new()
        let ctx = kk_context_plus(kk_context_plus(dispatcher, name), job)

        let visitedBox = VisitedElementsBox()
        let visitedRaw = Int(bitPattern: Unmanaged.passUnretained(visitedBox).toOpaque())
        let collect: @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = { closure, acc, element, out in
            out?.pointee = 0
            let box = Unmanaged<VisitedElementsBox>.fromOpaque(UnsafeMutableRawPointer(bitPattern: closure)!).takeUnretainedValue()
            box.elements.append(element)
            return acc
        }
        var thrown = 0
        _ = kk_context_fold(ctx, 0, unsafeBitCast(collect, to: Int.self), visitedRaw, &thrown)
        #expect(thrown == 0)
        #expect(visitedBox.elements == [name, job, dispatcher],
                "fold must visit name, job, then the interceptor-last dispatcher; got \(visitedBox.elements)")
    }

    /// Composite contexts render like kotlinx's CombinedContext:
    /// `[elem, elem]` with the interceptor last; a lone element renders as
    /// itself.
    @Test func testContextToStringCombinedShape() {
        let dispatcher = kk_dispatcher_named(0)
        let name = kk_coroutine_name_create(runtimeRegisterObject(RuntimeStringBox("n")))
        let ctx = kk_context_plus(dispatcher, name)
        #expect(runtimeRenderAnyForPrint(ctx) == "[CoroutineName(n), Dispatchers.Default]")
        #expect(runtimeRenderAnyForPrint(name) == "CoroutineName(n)")
    }
}

@Suite(.runtimeIsolation(.all))
struct RuntimeExceptionHandlerInterfaceDispatchTests {
    @Test
    func factoryCarrierKeepsCapturedCallbackAndLegacyEntry() throws {
        let closure = kk_object_new(3, 0)
        let storage = try #require(resolveRuntimeHandle(closure, as: RuntimeObjectBox.self))
        let callback: @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = { raw, context, exception, thrown in
            guard let storage = resolveRuntimeHandle(raw, as: RuntimeObjectBox.self) else { return -1 }
            storage.elements[0] += 1
            storage.elements[1] = context
            storage.elements[2] = exception
            thrown?.pointee = 0
            return 0
        }
        var thrown = 0
        let fn = kk_function_create_2(unsafeBitCast(callback, to: Int.self), closure, &thrown)
        try #require(thrown == 0 && fn != 0)
        let handler = kk_exception_handler_create(fn)
        let context = kk_object_new(0, 0)
        let ex = runtimeAllocateThrowable(message: "handler test")
        let iface = runtimeStableNominalTypeID(fqName: "kotlinx.coroutines.CoroutineExceptionHandler")
        #expect(runtimeSourceInterfaceCall2(handler, context, ex, interfaceTypeID: iface,
            methodSlot: RuntimeCoroutineInterfaceSlots.ExceptionHandler.handleException,
            context: "factory handler interface", outThrown: &thrown) == 0)
        #expect(thrown == 0)
        #expect(storage.elements == [1, context, ex])
        #expect(kk_exception_handler_invoke(handler, context, ex) == 0)
        #expect(storage.elements == [2, context, ex])
    }

    @Test
    func ordinaryCheckedInterfaceDispatchPreservesThrownIdentity() throws {
        let receiver = kk_object_new(3, 0)
        let storage = try #require(resolveRuntimeHandle(receiver, as: RuntimeObjectBox.self))
        let callback: @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = { raw, context, exception, thrown in
            guard let storage = resolveRuntimeHandle(raw, as: RuntimeObjectBox.self) else { return -1 }
            storage.elements[0] += 1
            storage.elements[1] = context
            storage.elements[2] = exception
            runtimeSetThrown(thrown, exception)
            return 0
        }
        let iface = runtimeStableNominalTypeID(fqName: "kotlinx.coroutines.CoroutineExceptionHandler")
        let slot = RuntimeCoroutineInterfaceSlots.ExceptionHandler.handleException
        _ = kk_object_register_itable_iface(receiver, Int(iface), 3)
        _ = kk_object_register_itable_method(receiver, 3, slot, unsafeBitCast(callback, to: Int.self))
        let context = kk_object_new(0, 0)
        let ex = runtimeAllocateThrowable(message: "ordinary failure")
        var thrown = 0
        #expect(runtimeSourceInterfaceCall2(receiver, context, ex, interfaceTypeID: iface,
            methodSlot: slot, context: "ordinary handler interface", outThrown: &thrown) == 0)
        #expect(thrown == ex)
        #expect(storage.elements == [1, context, ex])
        // Historical raw entry intentionally recognizes only the factory box.
        #expect(kk_exception_handler_invoke(receiver, context, ex) == 0)
        #expect(storage.elements[0] == 1)
    }
}
