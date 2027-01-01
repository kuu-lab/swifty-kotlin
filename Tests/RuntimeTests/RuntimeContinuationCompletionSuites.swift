import Dispatch
import Foundation
@testable import Runtime
import RuntimeABI
import Testing

private final class CancellationProbe: @unchecked Sendable {
    var causes: [Int] = []
    var handle = 0
}

private func recordCancellation(_ closure: Int, _ cause: Int, _ thrown: UnsafeMutablePointer<Int>?) -> Int {
    let probe = Unmanaged<CancellationProbe>.fromOpaque(UnsafeRawPointer(bitPattern: closure)!).takeUnretainedValue()
    probe.causes.append(cause)
    if probe.handle != 0 {
        _ = __kk_cancellable_continuation_state(probe.handle)
        _ = __kk_cancellable_continuation_cancel(probe.handle, cause)
    }
    thrown?.pointee = 0
    return 0
}

@Suite(.runtimeIsolation(.gcOnly))
struct RuntimeCancellableContinuationTests {
    private func makeHandle(parent: RuntimeJobHandle? = nil) -> Int {
        let delegate = kk_coroutine_continuation_new(9003)
        runtimeContinuationState(from: delegate)?.jobHandle = parent
        return __kk_cancellable_continuation_new(delegate)
    }

    private func callback(_ probe: CancellationProbe) -> Int {
        let fn = unsafeBitCast(recordCancellation as @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int, to: Int.self)
        return kk_function_create_1(fn, runtimeRegisterObject(probe), nil)
    }

    @Test func synchronousNullAndDuplicateResume() {
        let handle = makeHandle()
        var thrown = 0
        #expect(__kk_cancellable_continuation_state(handle) == 0)
        __kk_cancellable_continuation_resume(handle, runtimeResultSuccess(runtimeNullSentinelInt), 0, &thrown)
        #expect(thrown == 0)
        #expect(__kk_cancellable_continuation_get_result(handle, &thrown) == runtimeNullSentinelInt)
        #expect(thrown == 0)
        #expect(__kk_cancellable_continuation_state(handle) == 1)
        __kk_cancellable_continuation_resume(handle, runtimeResultSuccess(2), 0, &thrown)
        #expect(thrown != 0)
    }

    @Test
    func cancellationHasNoDirectThrownResultChannel() throws {
        let name = "__kk_cancellable_continuation_cancel"
        let spec = try #require(RuntimeABISpec.byName[name])
        #expect(spec.parameters.map(\.name) == ["handle", "cause"])
        #expect(spec.parameterTypeStrings == ["intptr_t", "intptr_t"])
        #expect(spec.returnType == .intptr)
        #expect(!spec.isThrowing)
        #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
        let extern = try #require(RuntimeABIExterns.externDecl(named: name))
        #expect(extern.parameterTypes == spec.parameterTypeStrings)
        for checkedName in ["__kk_cancellable_continuation_resume",
                            "__kk_cancellable_continuation_invoke_on_cancellation",
                            "__kk_cancellable_continuation_get_result"] {
            let checked = try #require(RuntimeABISpec.byName[checkedName])
            #expect(checked.isThrowing)
            #expect(checked.parameters.last?.name == "outThrown")
        }
    }

    @Test func cancellationHandlersCanReenterAndResumeDiscardsOnce() {
        let handle = makeHandle()
        let probe = CancellationProbe()
        probe.handle = handle
        let handler = callback(probe)
        var thrown = 0
        __kk_cancellable_continuation_invoke_on_cancellation(handle, handler, &thrown)
        let cause = runtimeAllocateCancellationException(message: "stop")
        #expect(__kk_cancellable_continuation_cancel(handle, cause) == 1)
        #expect(__kk_cancellable_continuation_cancel(handle, cause) == 0)
        #expect(probe.causes == [cause])
        __kk_cancellable_continuation_resume(handle, runtimeResultSuccess(42), handler, &thrown)
        #expect(thrown == 0)
        #expect(probe.causes == [cause, cause])
        __kk_cancellable_continuation_resume(handle, runtimeResultSuccess(43), handler, &thrown)
        #expect(thrown != 0)
        #expect(probe.causes.count == 2)
        _ = __kk_cancellable_continuation_get_result(handle, &thrown)
        #expect(thrown == cause)
        #expect(__kk_cancellable_continuation_state(handle) == 2)
    }

    @Test func lateHandlerAndDuplicateRegistration() {
        let handle = makeHandle()
        let cause = runtimeAllocateCancellationException(message: "late")
        _ = __kk_cancellable_continuation_cancel(handle, cause)
        let probe = CancellationProbe()
        var thrown = 0
        __kk_cancellable_continuation_invoke_on_cancellation(handle, callback(probe), &thrown)
        #expect(probe.causes == [cause])
        __kk_cancellable_continuation_invoke_on_cancellation(handle, callback(probe), &thrown)
        #expect(thrown != 0)
        #expect(probe.causes == [cause])
    }

    @Test func reservationTokensValidateOwnerAndPreserveFailures() {
        let handle = makeHandle()
        let key = runtimeRegisterObject(NSObject())
        let cause = runtimeAllocateThrowable(message: "failure")
        let result = runtimeResultFailure(cause)
        let token = __kk_cancellable_continuation_try_resume(handle, result, key)
        #expect(token != runtimeNullSentinelInt)
        #expect(__kk_cancellable_continuation_try_resume(handle, result, key) == token)
        #expect(__kk_cancellable_continuation_try_resume(handle, result, runtimeNullSentinelInt) == runtimeNullSentinelInt)
        #expect(__kk_cancellable_continuation_cancel(handle, cause) == 0)
        var thrown = 0
        __kk_cancellable_continuation_complete_resume(makeHandle(), token, &thrown)
        #expect(thrown != 0)
        __kk_cancellable_continuation_complete_resume(handle, token, &thrown)
        #expect(thrown == 0)
        _ = __kk_cancellable_continuation_get_result(handle, &thrown)
        #expect(thrown == cause)
    }

    @Test(arguments: [false, true])
    func parentCancellationDiscardsUndeliveredSuccess(taskHandle: Bool) {
        let task = RuntimeAsyncTask()
        let taskRaw = runtimeRegisterObject(task)
        defer { _ = runtimeReleaseObject(taskRaw) }
        let parent = taskHandle ? task.completionJob : RuntimeJobHandle()
        let handle = makeHandle(parent: parent)
        let handlerProbe = CancellationProbe()
        let discardProbe = CancellationProbe()
        var thrown = 0
        __kk_cancellable_continuation_invoke_on_cancellation(handle, callback(handlerProbe), &thrown)
        __kk_cancellable_continuation_resume(handle, runtimeResultSuccess(42), callback(discardProbe), &thrown)
        let cause = runtimeAllocateCancellationException(message: "parent")
        _ = parent.cancel(cause: cause)
        _ = __kk_cancellable_continuation_get_result(handle, &thrown)
        #expect(thrown == cause)
        #expect(handlerProbe.causes == [cause])
        #expect(discardProbe.causes == [cause])
    }

    @Test func parentCancellationAfterDelegateExitDoesNotResumeReleasedState() {
        let parent = RuntimeJobHandle()
        let delegate = kk_coroutine_continuation_new(9003)
        runtimeContinuationState(from: delegate)?.jobHandle = parent
        let continuation = RuntimeCancellableContinuation(delegate: delegate)
        continuation.initParent()
        var thrown = 0
        #expect(continuation.getResult(&thrown) == Int(bitPattern: kk_coroutine_suspended()))
        #expect(thrown == 0)

        _ = kk_coroutine_state_exit(delegate, 0)
        #expect(runtimeContinuationState(from: delegate) == nil)
        #expect(continuation.stateValue == 2)
        _ = parent.cancel(cause: runtimeAllocateCancellationException(message: "parent"))
        #expect(continuation.stateValue == 2)
    }

    @Test func resultRequestedAfterDelegateExitDoesNotInstallDelivery() {
        let parent = RuntimeJobHandle()
        let delegate = kk_coroutine_continuation_new(9003)
        runtimeContinuationState(from: delegate)?.jobHandle = parent
        let continuation = RuntimeCancellableContinuation(delegate: delegate)
        continuation.initParent()

        _ = kk_coroutine_state_exit(delegate, 0)
        var thrown = 0
        _ = continuation.getResult(&thrown)
        #expect(thrown != 0)
        #expect(continuation.stateValue == 2)
        #expect(runtimeContinuationState(from: delegate) == nil)
        _ = parent.cancel(cause: runtimeAllocateCancellationException(message: "parent"))
    }

    @Test func parentCancellationRacingDelegateExitDoesNotResumeReleasedState() {
        for _ in 0 ..< 128 {
            let parent = RuntimeJobHandle()
            let delegate = kk_coroutine_continuation_new(9003)
            runtimeContinuationState(from: delegate)?.jobHandle = parent
            let continuation = RuntimeCancellableContinuation(delegate: delegate)
            continuation.initParent()
            var thrown = 0
            _ = continuation.getResult(&thrown)
            #expect(thrown == 0)

            let group = DispatchGroup()
            group.enter()
            DispatchQueue.global().async {
                _ = parent.cancel(cause: runtimeAllocateCancellationException(message: "parent"))
                group.leave()
            }
            group.enter()
            DispatchQueue.global().async {
                _ = kk_coroutine_state_exit(delegate, 0)
                group.leave()
            }
            group.wait()
            #expect(continuation.stateValue == 2)
            #expect(runtimeContinuationState(from: delegate) == nil)
        }
    }

    @Test func concurrentResumeHasOneWinner() {
        let handle = makeHandle()
        DispatchQueue.concurrentPerform(iterations: 16) { value in
            __kk_cancellable_continuation_resume(handle, runtimeResultSuccess(value), 0, nil)
        }
        var thrown = 0
        let result = __kk_cancellable_continuation_get_result(handle, &thrown)
        #expect((0..<16).contains(result))
        #expect(thrown == 0)
        #expect(__kk_cancellable_continuation_state(handle) == 1)
    }
}

// MARK: - STDLIB-CORO-BUG-01: Resume-once (one-shot) guard tests
//
// Kotlin spec requires that a Continuation may be resumed at most once.
// A second `resume` must throw `IllegalStateException("Already resumed, ...")`.
// These tests verify the guard fires correctly for both the success path
// (resume(with:)) and the exception path (resume(withException:)), and that
// concurrent callers on separate threads are correctly serialised.

@Suite(.runtimeIsolation(.gcOnly))
struct RuntimeContinuationOneShotTests {
    // MARK: - Helpers

    /// Creates a fresh `RuntimeContinuationState` for testing without kicking
    /// off the full coroutine machinery.
    private func makeFreshState(functionID: Int64 = 9999) -> RuntimeContinuationState {
        RuntimeContinuationState(functionID: functionID)
    }

    /// Returns `true` if the raw `Int` pointer refers to a
    /// `RuntimeIllegalStateExceptionBox`.
    private func isIllegalStateException(_ raw: Int) -> Bool {
        guard raw != 0,
              let ptr = UnsafeMutableRawPointer(bitPattern: raw)
        else { return false }
        return tryCast(ptr, to: RuntimeIllegalStateExceptionBox.self) != nil
    }

    // MARK: - Basic one-shot guard: success value

    /// First `resume(with:)` returns nil (no error).
    @Test
    func firstResumeWithValueReturnsNil() {
        let state = makeFreshState()
        let result = state.resume(with: 42)
        #expect(result == nil, "First resume(with:) must succeed (return nil)")
    }

    /// Second `resume(with:)` returns an IllegalStateException.
    @Test
    func secondResumeWithValueReturnsIllegalStateException() {
        let state = makeFreshState()
        _ = state.resume(with: 42)
        let doubleResumeEx = state.resume(with: 99)
        #expect(doubleResumeEx != nil, "Second resume(with:) must return IllegalStateException")
        #expect(
            isIllegalStateException(doubleResumeEx ?? 0),
            "Double-resume exception must be IllegalStateException"
        )
    }

    /// The IllegalStateException message must contain "Already resumed".
    @Test
    func doubleResumeWithValueExceptionMessage() throws {
        let state = makeFreshState()
        _ = state.resume(with: 7)
        let ex = try #require(state.resume(with: 13))
        let ptr = try #require(UnsafeMutableRawPointer(bitPattern: ex))
        let box = try #require(
            tryCast(ptr, to: RuntimeIllegalStateExceptionBox.self),
            "Exception is not an IllegalStateException box"
        )
        #expect(
            box.message?.contains("Already resumed") == true,
            "Exception message must contain 'Already resumed', got: \(box.message)"
        )
    }

    // MARK: - Basic one-shot guard: exception value

    /// First `resume(withException:)` returns nil (no error).
    @Test
    func firstResumeWithExceptionReturnsNil() {
        let state = makeFreshState()
        let ex = runtimeAllocateThrowable(message: "boom")
        let result = state.resume(withException: ex)
        #expect(result == nil, "First resume(withException:) must succeed (return nil)")
    }

    /// Second `resume(withException:)` (after first success resume) returns ISE.
    @Test
    func secondResumeWithExceptionAfterSuccessReturnsISE() {
        let state = makeFreshState()
        _ = state.resume(with: 1)
        let ex = runtimeAllocateThrowable(message: "boom2")
        let doubleEx = state.resume(withException: ex)
        #expect(doubleEx != nil, "Second resume(withException:) must return IllegalStateException")
        #expect(
            isIllegalStateException(doubleEx ?? 0),
            "Double-resume exception must be IllegalStateException"
        )
    }

    /// Second `resume(withException:)` after first exception resume also returns ISE.
    @Test
    func secondResumeWithExceptionAfterExceptionReturnsISE() {
        let state = makeFreshState()
        let ex1 = runtimeAllocateThrowable(message: "first exception")
        _ = state.resume(withException: ex1)
        let ex2 = runtimeAllocateThrowable(message: "second exception")
        let doubleEx = state.resume(withException: ex2)
        #expect(doubleEx != nil, "Second resume(withException:) must return IllegalStateException")
        #expect(
            isIllegalStateException(doubleEx ?? 0),
            "Double-resume exception must be IllegalStateException"
        )
    }

    // MARK: - resetResumeState resets the guard

    /// After `resetResumeState()`, a fresh resume must succeed (no ISE).
    @Test
    func resetResumeStateAllowsSecondResumeToSucceed() {
        let state = makeFreshState()
        _ = state.resume(with: 1)
        // Simulate the coroutine loop advancing to the next suspend point
        state.resetResumeState()
        let result = state.resume(with: 2)
        #expect(result == nil, "resume(with:) after resetResumeState() must succeed")
    }

    // MARK: - deliverDoubleResumeException sets thrownException

    /// `deliverDoubleResumeException` must overwrite `thrownException` so that
    /// the coroutine body observes the violation when it next reads state.
    @Test
    func deliverDoubleResumeExceptionSetsThrownException() {
        let state = makeFreshState()
        _ = state.resume(with: 42)
        // Simulate what the C-level entry points do on double-resume.
        let ise = runtimeAllocateIllegalStateException(
            message: "Already resumed, but proposed with update 99"
        )
        state.deliverDoubleResumeException(ise)
        #expect(
            state.thrownException == ise,
            "deliverDoubleResumeException must store the ISE in thrownException"
        )
        #expect(state.completion == 0, "completion must be reset to 0 on double-resume")
    }

    // MARK: - C-level entry-point guard (__kk_coroutine_continuation_resume)

    /// Calling `__kk_coroutine_continuation_resume` twice must not crash and must
    /// surface the IllegalStateException via `thrownException` on the second call.
    @Test
    func cLevelResumeGuardSurfacesIllegalStateExceptionViaThrownException() throws {
        let continuation = kk_coroutine_continuation_new(8001)
        defer { _ = kk_coroutine_state_exit(continuation, 0) }

        let state = try #require(
            runtimeContinuationState(from: continuation),
            "Could not retrieve RuntimeContinuationState for continuation"
        )

        // First resume: should succeed silently.
        __kk_coroutine_continuation_resume(continuation, 42)
        #expect(state.thrownException == 0, "thrownException must be 0 after first resume")

        // Second resume: must deliver ISE via thrownException.
        __kk_coroutine_continuation_resume(continuation, 99)
        #expect(
            isIllegalStateException(state.thrownException),
            "thrownException must be IllegalStateException after double-resume via C-level API"
        )
    }

    /// Calling `__kk_coroutine_continuation_resume_with_exception` twice must
    /// surface ISE via `thrownException`.
    @Test
    func cLevelResumeWithExceptionGuardSurfacesISE() throws {
        let continuation = kk_coroutine_continuation_new(8002)
        defer { _ = kk_coroutine_state_exit(continuation, 0) }

        let state = try #require(
            runtimeContinuationState(from: continuation),
            "Could not retrieve RuntimeContinuationState"
        )

        let ex1 = runtimeAllocateThrowable(message: "first exception")
        __kk_coroutine_continuation_resume_with_exception(continuation, ex1)
        #expect(state.thrownException == ex1, "First resume must store the original exception")

        let ex2 = runtimeAllocateThrowable(message: "second exception — double resume")
        __kk_coroutine_continuation_resume_with_exception(continuation, ex2)
        #expect(
            isIllegalStateException(state.thrownException),
            "thrownException must be replaced with IllegalStateException after double resume-with-exception"
        )
    }

    // MARK: - Thread safety: concurrent double-resume

    /// Only one of two concurrent `resume(with:)` calls must succeed; the other
    /// must return an IllegalStateException.  This exercises the lock path.
    @Test
    func concurrentDoubleResumeOnlyOneSucceeds() {
        let iterations = 200
        var successCount = 0
        var failureCount = 0
        let countLock = NSLock()

        for _ in 0..<iterations {
            let state = makeFreshState()
            // Use a class wrapper to allow mutation from concurrent closures
            // while keeping Sendable conformance. The NSLock below guards access.
            final class ResultsBox: @unchecked Sendable {
                var values: [Int?] = [nil, nil]
            }
            let resultsBox = ResultsBox()
            let group = DispatchGroup()

            for i in 0..<2 {
                group.enter()
                DispatchQueue.global().async {
                    let ex = state.resume(with: 1)
                    countLock.lock()
                    resultsBox.values[i] = ex
                    countLock.unlock()
                    group.leave()
                }
            }
            group.wait()

            let results = resultsBox.values
            let wins = results.filter { $0 == nil }.count
            let losses = results.filter { $0 != nil }.count
            countLock.lock()
            successCount += wins
            failureCount += losses
            countLock.unlock()
        }

        #expect(
            successCount == iterations,
            "Exactly one resume per pair must succeed across \(iterations) iterations"
        )
        #expect(
            failureCount == iterations,
            "Exactly one resume per pair must fail across \(iterations) iterations"
        )
    }
}

extension RuntimeCancellableContinuationTests {
    @Test func emptyCancellationHandlerStillOccupiesRegistration() throws {
        let delegate = kk_coroutine_continuation_new(9003)
        defer { _ = kk_coroutine_state_exit(delegate, 0) }
        let handle = __kk_cancellable_continuation_new(delegate)
        defer { _ = runtimeReleaseObject(handle) }
        var thrown = 0
        __kk_cancellable_continuation_invoke_on_cancellation(handle, 0, &thrown)
        try #require(thrown == 0)
        __kk_cancellable_continuation_invoke_on_cancellation(handle, 0, &thrown)
        try #require(thrown != 0)
        _ = runtimeReleaseObject(thrown)
        #expect(__kk_cancellable_continuation_cancel(handle, 0) == 1)
        #expect(__kk_cancellable_continuation_cancel(handle, 0) == 0)
    }
}
