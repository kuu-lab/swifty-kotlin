import Dispatch
import Foundation
@testable import Runtime
import Testing

// MARK: - kotlin.native.concurrent API Inventory Coverage (STDLIB-NATIVE-CONCURRENT-001)
//
// These Runtime suites test the runtime backing for kotlin.native.concurrent APIs that are
// implemented in RuntimeNativeAPI.swift, RuntimeAtomic.swift, and RuntimeThreadLocal.swift.
//
// Implemented APIs (tested here unless noted):
//   - Worker: kk_worker_new / kk_worker_execute / kk_worker_request_termination /
//             kk_worker_is_terminated / kk_worker_name / kk_worker_process_queue /
//             kk_worker_park / kk_worker_platform_thread_id / kk_worker_as_cpointer
//   - Worker.id: kk_worker_id (STDLIB-NATIVE-CONCURRENT-ABI-001)
//   - Future<T>: kk_future_new / kk_future_complete / kk_future_result / kk_future_consume /
//               kk_future_is_ready / kk_future_getState (STDLIB-NATIVE-CONCURRENT-ABI-002)
//   - TransferMode: kk_transfer_object (STDLIB-NATIVE-CONCURRENT-ABI-003) — NativeObjectLifetime suites
//   - Worker.executeAfter: kk_worker_execute_after (STDLIB-NATIVE-CONCURRENT-ABI-005)
//   - freeze() / isFrozen: runtimeFreezeObject / kk_is_frozen — NativeObjectLifetime suites
//   - AtomicInt (legacy kotlin.native.concurrent.AtomicInt / unified kotlin.concurrent.AtomicInt):
//             compareAndSet semantics — already tested in isolation via AtomicInt cdecl wrappers
//   - AtomicLong: compareAndSet semantics — ditto
//   - AtomicReference: compareAndExchange semantics — AtomicManagedPayload suites; the public compareAndSet
//             wrapper is covered by the compiler-backed atomic integration tests
//   - Java ThreadLocal<T> storage is tested separately in RuntimeThreadLocalTests.
//
// Remaining work / known limitations:
//   - TransferMode SAFE: full cycle-detection via DFS over the object graph is not yet
//     implemented; the current stub performs a lightweight freeze-based check only.

// ---------------------------------------------------------------------------
// MARK: - Helpers
// ---------------------------------------------------------------------------


private let workerExecuteProducerThunk: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { _, outThrown in
    outThrown?.pointee = 0
    return 21
}

private let workerExecuteJobThunk: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, value, outThrown in
    outThrown?.pointee = 0
    return value * 2
}

private let workerExecuteAfterNoopThunk: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { _, outThrown in
    outThrown?.pointee = 0
    return 0
}

// ---------------------------------------------------------------------------
// MARK: - Worker Tests
// ---------------------------------------------------------------------------

@Suite(.runtimeIsolation(.gcAndThreadLocal))
struct RuntimeWorkerTests {

    // MARK: Worker lifecycle

    @Test func workerNewReturnsNonZeroHandle() {
        let nameHandle = registerRuntimeObject(RuntimeStringBox("worker-lifecycle"))
        let handle = kk_worker_new(nameHandle)
        #expect(handle != 0)
    }

    @Test func workerNameRoundTrip() {
        let nameHandle = registerRuntimeObject(RuntimeStringBox("my-worker"))
        let workerHandle = kk_worker_new(nameHandle)
        let resultHandle = kk_worker_name(workerHandle)
        #expect(resultHandle != 0)
        // The name round-trips through a RuntimeStringBox; we verify it is non-null.
    }

    @Test func workerAnonymousCreationWhenNameHandleIsZero() {
        // Passing 0 as the name handle should create an anonymous Worker; the
        // Kotlin source wrapper supplies the public fallback name on access.
        let handle = kk_worker_new(0)
        #expect(handle != 0)
    }

    // MARK: Worker termination

    @Test func workerIsNotTerminatedAfterCreation() {
        let handle = kk_worker_new(0)
        #expect(kk_worker_is_terminated(handle) == 0)
    }

    @Test func workerRequestTerminationWithoutDraining() {
        let handle = kk_worker_new(0)
        _ = kk_worker_request_termination(handle, 0) // processScheduled = false
        #expect(kk_worker_is_terminated(handle) == 1)
    }

    @Test func workerRequestTerminationReturnsCompletedFuture() {
        let handle = kk_worker_new(0)
        let futureHandle = kk_worker_request_termination(handle, 1)
        #expect(futureHandle != 0)
        #expect(kk_future_result(futureHandle) == kk_box_unit(0))
        #expect(kk_future_consume(futureHandle) == kk_box_unit(0))
        #expect(kk_worker_is_terminated(handle) == 1)
    }

    @Test func workerInvalidHandleIsReportedTerminated() {
        // An invalid (zero) handle should be treated as terminated.
        #expect(kk_worker_is_terminated(0) == 1)
    }

    // MARK: Worker.execute

    @Test func workerExecuteReturnsFutureResultWhenActive() {
        let workerHandle = kk_worker_new(0)
        defer { _ = kk_worker_request_termination(workerHandle, 1) }

        let producerFnPtr = unsafeBitCast(workerExecuteProducerThunk, to: Int.self)
        let jobFnPtr = unsafeBitCast(workerExecuteJobThunk, to: Int.self)
        let futureHandle = kk_worker_execute(workerHandle, 0, producerFnPtr, 0, jobFnPtr, 0)

        #expect(futureHandle != 0)
        if futureHandle != 0 {
            #expect(kk_future_result(futureHandle) == 42)
        }
    }

    @Test func workerQueueModesPreserveAdmissionTimingAndCurrentWorker() {
        final class Probe: @unchecked Sendable {
            private let lock = NSLock()
            private var records: [(Int?, UInt64)] = []

            func append() {
                lock.lock()
                defer { lock.unlock() }
                records.append((RuntimeWorkerBox.currentWorkerHandle(), DispatchTime.now().uptimeNanoseconds))
            }

            func snapshot() -> [(Int?, UInt64)] {
                lock.lock()
                defer { lock.unlock() }
                return records
            }
        }

        let worker = RuntimeWorkerBox(name: "queue-modes")
        defer { worker.requestTermination(processScheduled: true) }
        let expected = Int(bitPattern: Unmanaged.passUnretained(worker).toOpaque())
        let probe = Probe()
        let immediateDone = DispatchSemaphore(value: 0)
        let delayedDone = DispatchSemaphore(value: 0)
        #expect(worker.execute {
            probe.append()
            immediateDone.signal()
        })
        let deadline = DispatchTime.now() + .milliseconds(25)
        #expect(worker.executeAfter(deadline: deadline) {
            probe.append()
            delayedDone.signal()
        })
        #expect(immediateDone.wait(timeout: .now() + .seconds(5)) == .success)
        #expect(delayedDone.wait(timeout: .now() + .seconds(5)) == .success)
        _ = worker.processQueue()
        #expect(!worker.processQueue())
        let records = probe.snapshot()
        #expect(records.count == 2)
        if records.count == 2 {
            #expect(records[0].0 == expected && records[1].0 == expected)
            #expect(records[0].1 <= records[1].1)
            #expect(records[1].1 >= deadline.uptimeNanoseconds)
        }
        worker.requestTermination(processScheduled: true)
        #expect(!worker.execute { probe.append() })
        #expect(!worker.executeAfter(deadline: .now()) { probe.append() })
        #expect(probe.snapshot().count == 2)
    }

    @Test func workerExecuteDeclinedAfterTermination() {
        let workerHandle = kk_worker_new(0)
        _ = kk_worker_request_termination(workerHandle, 1)
        // Submitting with a null function pointer to a terminated worker should return 0.
        #expect(kk_worker_execute(workerHandle, 0, 0, 0, 0, 0) == 0)
    }

    @Test func multipleDistinctWorkersHaveIndependentTerminationState() {
        let workerA = kk_worker_new(0)
        let workerB = kk_worker_new(0)
        _ = kk_worker_request_termination(workerA, 1)
        #expect(kk_worker_is_terminated(workerA) == 1)
        #expect(kk_worker_is_terminated(workerB) == 0,
                "Terminating worker A must not affect worker B")
    }

}

// ---------------------------------------------------------------------------
// MARK: - AtomicInt compareAndSet semantics (legacy kotlin.native.concurrent.AtomicInt)
// ---------------------------------------------------------------------------

@Suite(.runtimeIsolation(.gcOnly))
struct RuntimeAtomicIntNativeConcurrentTests {

    @Test func compareAndSetSucceedsWhenExpectMatches() {
        let handle = kk_atomic_int_create(10)
        let result = kk_atomic_int_compareAndSet(handle, 10, 20)
        #expect(result == 1, "compareAndSet must return 1 (true) on success")
        #expect(__kk_atomic_int_load(handle) == 20)
    }

    @Test func compareAndSetFailsWhenExpectMismatches() {
        let handle = kk_atomic_int_create(10)
        let result = kk_atomic_int_compareAndSet(handle, 99, 20)
        #expect(result == 0, "compareAndSet must return 0 (false) when expected != actual")
        #expect(__kk_atomic_int_load(handle) == 10, "Value must not change on failed CAS")
    }

    @Test func compareAndExchangeReturnsOldValue() {
        let handle = kk_atomic_int_create(5)
        let old = __kk_atomic_int_compareAndExchange(handle, 5, 15)
        #expect(old == 5)
        #expect(__kk_atomic_int_load(handle) == 15)
    }

    @Test func compareAndExchangeFailureReturnsCurrentValue() {
        let handle = kk_atomic_int_create(5)
        let old = __kk_atomic_int_compareAndExchange(handle, 99, 15)
        #expect(old == 5, "On failure compareAndExchange must return current value")
        #expect(__kk_atomic_int_load(handle) == 5)
    }

    @Test func fetchAndAddReturnsOldValue() {
        let handle = kk_atomic_int_create(100)
        let old = __kk_atomic_int_fetchAndAdd(handle, 5)
        #expect(old == 100)
        #expect(__kk_atomic_int_load(handle) == 105)
    }

    @Test func incrementDecrement() {
        let handle = kk_atomic_int_create(0)
        _ = __kk_atomic_int_incrementAndFetch(handle)
        _ = __kk_atomic_int_incrementAndFetch(handle)
        let afterInc = __kk_atomic_int_load(handle)
        #expect(afterInc == 2)
        let oldBeforeDec = __kk_atomic_int_fetchAndDecrement(handle)
        #expect(oldBeforeDec == 2)
        #expect(__kk_atomic_int_load(handle) == 1)
        _ = __kk_atomic_int_decrementAndFetch(handle)
        #expect(__kk_atomic_int_load(handle) == 0)
    }

    @Test
    func int32OverflowKeepsCompareAndSetValueInSync() {
        let handle = kk_atomic_int_create(Int(Int32.max))
        let intMin = Int(Int32.min)

        #expect(__kk_atomic_int_incrementAndFetch(handle) == intMin)
        #expect(kk_atomic_int_compareAndSet(handle, intMin, 5) == 1)
        #expect(__kk_atomic_int_load(handle) == 5)
    }
}

// ---------------------------------------------------------------------------
// MARK: - AtomicLong compareAndSet semantics (legacy kotlin.native.concurrent.AtomicLong)
// ---------------------------------------------------------------------------

@Suite(.runtimeIsolation(.gcOnly))
struct RuntimeAtomicLongNativeConcurrentTests {

    @Test func compareAndSetSucceedsWhenExpectMatches() {
        let handle = kk_atomic_long_create(100)
        let result = kk_atomic_long_compareAndSet(handle, 100, 200)
        #expect(result == 1)
        #expect(__kk_atomic_long_load(handle) == 200)
    }

    @Test func compareAndSetFailsWhenExpectMismatches() {
        let handle = kk_atomic_long_create(100)
        let result = kk_atomic_long_compareAndSet(handle, 999, 200)
        #expect(result == 0)
        #expect(__kk_atomic_long_load(handle) == 100)
    }

    @Test func compareAndExchangeReturnsOldValue() {
        let handle = kk_atomic_long_create(50)
        let old = __kk_atomic_long_compareAndExchange(handle, 50, 150)
        #expect(old == 50)
        #expect(__kk_atomic_long_load(handle) == 150)
    }

    @Test func fetchAndDecrementReturnsOldValue() {
        let handle = kk_atomic_long_create(10)
        let old = __kk_atomic_long_fetchAndDecrement(handle)
        #expect(old == 10)
        #expect(__kk_atomic_long_load(handle) == 9)
    }
}

// ---------------------------------------------------------------------------
// MARK: - Worker.id Tests (STDLIB-NATIVE-CONCURRENT-ABI-001)
// ---------------------------------------------------------------------------

@Suite(.runtimeIsolation(.gcAndThreadLocal))
struct RuntimeWorkerIDTests {

    @Test func workerIDIsPositive() {
        let handle = kk_worker_new(0)
        let id = kk_worker_id(handle)
        #expect(id > 0, "Worker IDs must be positive monotonic integers")
    }

    @Test func workerIDsAreMonotonicallyIncreasing() {
        let h1 = kk_worker_new(0)
        let h2 = kk_worker_new(0)
        let id1 = kk_worker_id(h1)
        let id2 = kk_worker_id(h2)
        #expect(id2 > id1, "Worker IDs must be monotonically increasing")
    }

    @Test func workerIDIsStable() {
        let handle = kk_worker_new(0)
        let id1 = kk_worker_id(handle)
        let id2 = kk_worker_id(handle)
        #expect(id1 == id2, "Worker ID must be stable across multiple calls")
    }

    @Test func workerIDForInvalidHandleReturnsNegative() {
        #expect(kk_worker_id(0) == -1, "Invalid handle must return -1")
    }
}

// ---------------------------------------------------------------------------
// MARK: - Worker receiver helpers (STDLIB-NATIVE-CONCURRENT-ABI-007)
// ---------------------------------------------------------------------------

@Suite(.runtimeIsolation(.gcAndThreadLocal))
struct RuntimeWorkerReceiverTests {

    @Test func workerAsCPointerContainsStableWorkerID() {
        let handle = kk_worker_new(0)
        let id = kk_worker_id(handle)
        let pointerHandle = kk_worker_as_cpointer(handle)

        #expect(pointerHandle != 0)
        #expect(kk_copaque_pointer_address(pointerHandle) == id)
    }

    @Test func workerPlatformThreadIDIsAvailable() {
        let handle = kk_worker_new(0)
        #expect(kk_worker_platform_thread_id(handle) > 0)
    }

    @Test func workerQueueHelpersValidateHandles() {
        #expect(kk_worker_process_queue(0) == 0)
        #expect(kk_worker_park(0, 0, 0) == 0)

        let handle = kk_worker_new(0)
        #expect(kk_worker_process_queue(handle) == 0)
        #expect(kk_worker_park(handle, 0, 0) == 0)
    }

    @Test func workerExecuteAfterAcceptsMicrosecondTimeout() {
        let handle = kk_worker_new(0)
        defer { _ = kk_worker_request_termination(handle, 1) }
        let fnPtr = unsafeBitCast(workerExecuteAfterNoopThunk, to: Int.self)

        #expect(kk_worker_execute_after(handle, 1_000, fnPtr, 0) == 1)
        _ = kk_worker_process_queue(handle)
    }
}

// ---------------------------------------------------------------------------
// MARK: - Future<T> Tests (STDLIB-NATIVE-CONCURRENT-ABI-002)
// ---------------------------------------------------------------------------

@Suite(.runtimeIsolation(.gcAndThreadLocal))
struct RuntimeFutureTests {

    @Test func futureNewReturnsNonZeroHandle() {
        let handle = kk_future_new()
        #expect(handle != 0)
    }

    @Test func futureIsNotReadyBeforeComplete() {
        let handle = kk_future_new()
        #expect(kk_future_is_ready(handle) == 0)
    }

    @Test func futureStateTracksScheduledComputedAndInvalid() {
        let handle = kk_future_new()
        #expect(kk_future_getState(handle) == 1) // FutureState.SCHEDULED

        kk_future_complete(handle, 42)
        #expect(kk_future_getState(handle) == 2) // FutureState.COMPUTED

        _ = kk_future_consume(handle)
        #expect(kk_future_getState(handle) == 0) // FutureState.INVALID
    }

    @Test func futureIsReadyAfterComplete() {
        let handle = kk_future_new()
        kk_future_complete(handle, 42)
        #expect(kk_future_is_ready(handle) == 1)
    }

    @Test func futureResultReturnsCompletedValue() {
        let handle = kk_future_new()
        kk_future_complete(handle, 99)
        #expect(kk_future_result(handle) == 99)
    }

    @Test func futureResultDoesNotConsumeValue() {
        let handle = kk_future_new()
        kk_future_complete(handle, 7)
        _ = kk_future_result(handle)
        #expect(kk_future_result(handle) == 7, "result() must be idempotent")
    }

    @Test func futureConsumeReturnsValue() {
        let handle = kk_future_new()
        kk_future_complete(handle, 55)
        #expect(kk_future_consume(handle) == 55)
    }

    @Test func futureConsumeSecondCallReturnsZero() {
        let handle = kk_future_new()
        kk_future_complete(handle, 100)
        _ = kk_future_consume(handle)
        #expect(kk_future_consume(handle) == 0, "Second consume must return 0")
    }

    @Test func futureCompletedFromBackgroundThread() {
        let handle = kk_future_new()
        let dispatchGroup = DispatchGroup()
        dispatchGroup.enter()
        DispatchQueue.global().async {
            Thread.sleep(forTimeInterval: 0.01)
            kk_future_complete(handle, 1234)
            dispatchGroup.leave()
        }
        let result = kk_future_result(handle)
        #expect(result == 1234)
        dispatchGroup.wait()
    }

    @Test func workerExecuteReturnsFutureHandle() {
        // kk_worker_execute now returns a Future handle, not 1.
        let workerHandle = kk_worker_new(0)
        // Terminate immediately; execute must decline (return 0).
        _ = kk_worker_request_termination(workerHandle, 1)
        let result = kk_worker_execute(workerHandle, 0, 0, 0, 0, 0)
        #expect(result == 0, "Terminated worker returns 0 (no future)")
    }
}

// ---------------------------------------------------------------------------
// MARK: - Worker.executeAfter Tests (STDLIB-NATIVE-CONCURRENT-ABI-005)
// ---------------------------------------------------------------------------

@Suite(.runtimeIsolation(.gcAndThreadLocal))
struct RuntimeWorkerExecuteAfterTests {

    @Test func executeAfterReturnsZeroForTerminatedWorker() {
        let handle = kk_worker_new(0)
        _ = kk_worker_request_termination(handle, 1)
        let result = kk_worker_execute_after(handle, 0, 0, 0)
        #expect(result == 0, "Terminated worker must decline executeAfter")
    }

    @Test func executeAfterReturnsZeroForInvalidHandle() {
        let result = kk_worker_execute_after(0, 0, 0, 0)
        #expect(result == 0)
    }

    @Test func executeAfterReturnsZeroForNullFnPtr() {
        let handle = kk_worker_new(0)
        defer { _ = kk_worker_request_termination(handle, 1) }
        let result = kk_worker_execute_after(handle, 0, 0, 0)
        #expect(result == 0, "Null function pointer must be rejected")
    }
}
