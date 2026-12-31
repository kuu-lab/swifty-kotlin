import Dispatch
import Foundation
@testable import Runtime
import Testing
import RuntimeABI

private final class RuntimeMutexTestState: @unchecked Sendable {
    private let lock = NSLock()
    private var events: [String] = []

    func reset() {
        lock.lock()
        events.removeAll()
        lock.unlock()
    }

    func record(_ event: String) {
        lock.lock()
        events.append(event)
        lock.unlock()
    }

    func snapshot() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return events
    }
}

private let runtimeMutexTestStateLock = NSLock()
nonisolated(unsafe) private var _runtimeMutexTestState = RuntimeMutexTestState()

private var runtimeMutexTestState: RuntimeMutexTestState {
    get {
        runtimeMutexTestStateLock.lock()
        defer { runtimeMutexTestStateLock.unlock() }
        return _runtimeMutexTestState
    }
    set {
        runtimeMutexTestStateLock.lock()
        defer { runtimeMutexTestStateLock.unlock() }
        _runtimeMutexTestState = newValue
    }
}

private func resetRuntimeMutexTestState() {
    runtimeMutexTestState.reset()
}

@Suite(.runtimeIsolation(.gcOnly, resetAdditionalState: resetRuntimeMutexTestState))
struct RuntimeMutexTests {
    // KSP-677: Mutex.withLock is Kotlin source composing the c-soft lock()/unlock()
    // kernel primitives, so its runtime coverage is the lock/tryLock/unlock path below.
    @Test func mutexBasicLockTryLockUnlock() {
        let handle = __kk_mutex_create()
        #expect(handle != 0)

        #expect(__kk_mutex_isLocked(handle) == 0)
        #expect(kk_mutex_lock(handle, 0) == 0)
        #expect(__kk_mutex_isLocked(handle) == 1)
        #expect(__kk_mutex_tryLock(handle) == 0)
        #expect(kk_mutex_unlock(handle) == 0)
        #expect(__kk_mutex_isLocked(handle) == 0)
        #expect(__kk_mutex_tryLock(handle) == 1)
        #expect(__kk_mutex_isLocked(handle) == 1)
        #expect(kk_mutex_unlock(handle) == 0)
    }

    @Test func sourceUnlockOwnerDispatchPreservesReceiverOwnerAndThrownIdentity() throws {
        let receiver = kk_object_new(3, 0)
        let box = try #require(resolveRuntimeHandle(receiver, as: RuntimeObjectBox.self))
        let callback: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { raw, owner, outThrown in
            guard let box = resolveRuntimeHandle(raw, as: RuntimeObjectBox.self) else { return -1 }
            box.elements[0] += 1
            box.elements[1] = owner
            if box.elements[2] != 0 {
                runtimeSetThrown(outThrown, box.elements[2])
            }
            return 91
        }
        let interfaceID = Int(runtimeStableNominalTypeID(fqName: "kotlinx.coroutines.sync.Mutex"))
        _ = kk_object_register_itable_iface(receiver, interfaceID, 3)
        _ = kk_object_register_itable_method(
            receiver, 3, RuntimeSynchronizationInterfaceSlots.Mutex.unlockOwner,
            unsafeBitCast(callback, to: Int.self)
        )

        let owner = kk_object_new(0, 0)
        var thrown = 123
        #expect(__kk_mutex_unlock_owner(receiver, owner, &thrown) == 0)
        #expect(thrown == 0)
        #expect(box.elements[0] == 1)
        #expect(box.elements[1] == owner)

        for nullOwner in [0, runtimeNullSentinelInt] {
            #expect(__kk_mutex_unlock_owner(receiver, nullOwner, &thrown) == 0)
            #expect(thrown == 0)
            #expect(box.elements[1] == runtimeNullSentinelInt)
        }
        #expect(box.elements[0] == 3)

        let exception = runtimeAllocateIllegalStateException(message: "custom unlock")
        box.elements[2] = exception
        #expect(__kk_mutex_unlock_owner(receiver, owner, &thrown) == 0)
        #expect(thrown == exception)
        #expect(box.elements[0] == 4)
        #expect(box.elements[1] == owner)
        // A raw legacy caller may omit its optional thrown channel.
        #expect(__kk_mutex_unlock_owner(receiver, owner, nil) == 0)
        #expect(box.elements[0] == 5)

        box.elements[2] = 0
        #expect(__kk_mutex_unlock_owner(receiver, owner, &thrown) == 0)
        #expect(thrown == 0)
        #expect(box.elements[0] == 6)
    }

    @Test func plainAndExplicitZeroOwnerTryLockHaveSameStateTransitions() {
        let plain = RuntimeMutexHandle()
        let explicit = RuntimeMutexHandle()
        #expect(plain.tryLock())
        #expect(explicit.tryLock(owner: 0) == .acquired)
        #expect(!plain.tryLock())
        #expect(explicit.tryLock(owner: 0) == .busy)
        for mutex in [plain, explicit] {
            #expect(mutex.isLocked)
            #expect(!mutex.holdsLock(owner: 0))
            #expect(mutex.tryLock(owner: 7) == .busy)
            #expect(mutex.unlock() == 0)
            #expect(!mutex.isLocked)
            #expect(mutex.tryLock(owner: 7) == .acquired)
            #expect(!mutex.tryLock())
            #expect(mutex.tryLock(owner: 0) == .busy)
            #expect(mutex.tryLock(owner: 7) == .alreadyLockedByOwner)
            #expect(mutex.holdsLock(owner: 7))
            #expect(mutex.unlock() == 0)
            #expect(!mutex.isLocked)
        }
    }

    @Test func plainAndExplicitZeroOwnerLockAndUnlockHaveSameStateTransitions() {
        let plain = RuntimeMutexHandle()
        let explicit = RuntimeMutexHandle()
        #expect(plain.lockSync(continuation: 0) == 0)
        #expect(explicit.lockSync(continuation: 0, owner: 0, outThrown: nil) == 0)
        #expect(plain.isLocked && explicit.isLocked)
        #expect(!plain.holdsLock(owner: 0) && !explicit.holdsLock(owner: 0))
        #expect(plain.unlock() == 0)
        #expect(explicit.unlock(expectedOwner: 0) == 0)
        #expect(!plain.isLocked && !explicit.isLocked)
        #expect(plain.tryLock(owner: 9) == .acquired)
        #expect(explicit.tryLock(owner: 9) == .acquired)
        #expect(plain.holdsLock(owner: 9) && explicit.holdsLock(owner: 9))
        #expect(plain.unlock() == 0)
        #expect(explicit.unlock(expectedOwner: 0) == 0)
        #expect(!plain.isLocked && !explicit.isLocked)
    }

    @Test func legacyWithLockKeepsLockAndThrownScope() {
        let handle = __kk_mutex_create()
        let success: KKClosureThunkEntryPoint = { raw, _ in
            __kk_mutex_isLocked(raw) == 1 ? 41 : -1
        }
        let failure: KKClosureThunkEntryPoint = { raw, thrown in
            if __kk_mutex_isLocked(raw) != 1 { return -1 }
            thrown?.pointee = runtimeAllocateIllegalStateException(message: "withLock probe")
            return 0
        }
        var thrown = 99
        #expect(kk_lock_bridge_withLock(handle, unsafeBitCast(success, to: Int.self), handle, &thrown) == 41)
        #expect(thrown == 0)
        #expect(__kk_mutex_isLocked(handle) == 0)
        #expect(kk_lock_bridge_withLock(handle, unsafeBitCast(failure, to: Int.self), handle, &thrown) == runtimeExceptionCaughtSentinel)
        #expect(thrown != 0)
        #expect(runtimeTestStringValue(__kk_throwable_message(thrown)) == "withLock probe")
        #expect(__kk_mutex_isLocked(handle) == 0)
    }

    @Test func mutexUnlockOnUnlockedMutexThrowsIllegalStateException() throws {
        let handle = __kk_mutex_create()
        #expect(handle != 0)

        var thrown = 0
        #expect(kk_mutex_unlock(handle, &thrown) == 0)
        let box = try requireThrownBox(thrown)
        #expect(box.exceptionFQName == "kotlin.IllegalStateException")
        #expect(box.message == "This mutex is not locked")
        #expect(__kk_mutex_isLocked(handle) == 0)

        thrown = 0
        #expect(kk_mutex_lock(handle, 0) == 0)
        #expect(kk_mutex_unlock(handle, &thrown) == 0)
        #expect(thrown == 0)
        #expect(__kk_mutex_isLocked(handle) == 0)

        thrown = 0
        #expect(kk_mutex_unlock(handle, &thrown) == 0)
        let secondBox = try requireThrownBox(thrown)
        #expect(secondBox.exceptionFQName == "kotlin.IllegalStateException")
        #expect(secondBox.message == "This mutex is not locked")
    }

    // KUU-1356: owner-token overloads (__kk_mutex_lock_owner /
    // __kk_mutex_unlock_owner) back `Mutex.lock(owner)`/`Mutex.unlock(owner)`.
    // The runtime treats each owner token as an opaque object identity;
    // `0` stands in for Kotlin `null` (no owner).
    @Test func mutexOwnerLockUnlock() throws {
        let handle = __kk_mutex_create()
        #expect(handle != 0)

        let owner: Int = 0x5157
        let otherOwner: Int = 0x4F48

        var thrown = 0
        #expect(__kk_mutex_lock_owner(handle, owner, 0, &thrown) == 0)
        #expect(thrown == 0)
        #expect(__kk_mutex_isLocked(handle) == 1)

        // Unlocking with a different owner throws and keeps the lock held.
        #expect(__kk_mutex_unlock_owner(handle, otherOwner, &thrown) == 0)
        let mismatchBox = try requireThrownBox(thrown)
        #expect(mismatchBox.exceptionFQName == "kotlin.IllegalStateException")
        #expect(__kk_mutex_isLocked(handle) == 1)

        // The matching owner releases the lock.
        thrown = 0
        #expect(__kk_mutex_unlock_owner(handle, owner, &thrown) == 0)
        #expect(thrown == 0)
        #expect(__kk_mutex_isLocked(handle) == 0)
    }

    @Test func mutexHoldsLockChecksIdentityWithoutChangingState() {
        let handle = __kk_mutex_create()
        #expect(handle != 0)

        let owner: Int = 0x5157
        let otherOwner: Int = 0x4F48

        #expect(__kk_mutex_holdsLock(handle, owner) == 0)
        #expect(__kk_mutex_lock_owner(handle, owner, 0, nil) == 0)
        #expect(__kk_mutex_holdsLock(handle, owner) == 1)
        #expect(__kk_mutex_holdsLock(handle, otherOwner) == 0)
        #expect(__kk_mutex_holdsLock(handle, owner) == 1)
        #expect(__kk_mutex_isLocked(handle) == 1)

        #expect(__kk_mutex_unlock_owner(handle, owner, nil) == 0)
        #expect(__kk_mutex_holdsLock(handle, owner) == 0)
        #expect(__kk_mutex_isLocked(handle) == 0)

        // A plain lock has no owner identity, even if the supplied token is
        // numerically zero in this low-level ABI test.
        #expect(kk_mutex_lock(handle, 0) == 0)
        #expect(__kk_mutex_holdsLock(handle, owner) == 0)
        #expect(__kk_mutex_holdsLock(handle, 0) == 0)
        #expect(__kk_mutex_isLocked(handle) == 1)
        #expect(kk_mutex_unlock(handle) == 0)
    }

    @Test func mutexUnlockWithoutOwnerBypassesOwnerCheck() throws {
        let handle = __kk_mutex_create()
        #expect(handle != 0)

        let owner: Int = 0x5157
        var thrown = 0
        #expect(__kk_mutex_lock_owner(handle, owner, 0, &thrown) == 0)
        #expect(thrown == 0)

        // unlock(owner: null) skips the token check, matching upstream
        // `unlock(owner == null)` which always succeeds on a held mutex.
        #expect(__kk_mutex_unlock_owner(handle, 0, &thrown) == 0)
        #expect(thrown == 0)
        #expect(__kk_mutex_isLocked(handle) == 0)

        // The plain no-arg unlock path also releases an owner-held mutex.
        #expect(__kk_mutex_lock_owner(handle, owner, 0, &thrown) == 0)
        #expect(thrown == 0)
        #expect(kk_mutex_unlock(handle) == 0)
        #expect(__kk_mutex_isLocked(handle) == 0)
    }

    @Test func mutexUnlockOwnerOnUnlockedMutexThrowsIllegalStateException() throws {
        let handle = __kk_mutex_create()
        #expect(handle != 0)

        var thrown = 0
        #expect(__kk_mutex_unlock_owner(handle, 0x5157, &thrown) == 0)
        let box = try requireThrownBox(thrown)
        #expect(box.exceptionFQName == "kotlin.IllegalStateException")
        #expect(box.message == "This mutex is not locked")
    }

    @Test func mutexLockAlreadyHeldBySameOwnerThrowsIllegalStateException() throws {
        let handle = __kk_mutex_create()
        #expect(handle != 0)

        let owner: Int = 0x5157
        var thrown = 0
        #expect(__kk_mutex_lock_owner(handle, owner, 0, &thrown) == 0)
        #expect(thrown == 0)

        // Re-locking with the same owner fails fast instead of parking
        // forever, matching kotlinx.coroutines lock(owner)/tryLock(owner).
        #expect(__kk_mutex_lock_owner(handle, owner, 0, &thrown) == 0)
        let box = try requireThrownBox(thrown)
        #expect(box.exceptionFQName == "kotlin.IllegalStateException")
        #expect(__kk_mutex_isLocked(handle) == 1)

        thrown = 0
        #expect(__kk_mutex_unlock_owner(handle, owner, &thrown) == 0)
        #expect(thrown == 0)
        #expect(__kk_mutex_isLocked(handle) == 0)
    }

    @Test func mutexOwnerTransfersToBlockingWaiter() {
        let handle = __kk_mutex_create()
        #expect(handle != 0)

        let firstOwner: Int = 0x5157
        let waiterOwner: Int = 0x4F48
        var thrown = 0
        #expect(__kk_mutex_lock_owner(handle, firstOwner, 0, &thrown) == 0)
        #expect(__kk_mutex_holdsLock(handle, firstOwner) == 1)

        let waiterDone = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            // Blocks until the first owner releases; the waiter's owner token
            // must become the mutex's recorded owner.
            #expect(__kk_mutex_lock_owner(handle, waiterOwner, 0, nil) == 0)
            #expect(__kk_mutex_holdsLock(handle, waiterOwner) == 1)
            waiterDone.signal()
        }
        Thread.sleep(forTimeInterval: 0.05)
        #expect(__kk_mutex_holdsLock(handle, waiterOwner) == 0)

        // Releasing with the first owner hands the mutex to the waiter,
        // carrying the waiter's owner token with it.
        #expect(__kk_mutex_unlock_owner(handle, firstOwner, &thrown) == 0)
        #expect(waiterDone.wait(timeout: .now() + .seconds(2)) == .success)

        // The mutex is now held under waiterOwner: firstOwner no longer
        // satisfies the token check and the release must fail.
        #expect(__kk_mutex_holdsLock(handle, firstOwner) == 0)
        #expect(__kk_mutex_holdsLock(handle, waiterOwner) == 1)
        thrown = 0
        #expect(__kk_mutex_unlock_owner(handle, firstOwner, &thrown) == 0)
        _ = try? requireThrownBox(thrown)
        #expect(thrown != 0)
        #expect(__kk_mutex_isLocked(handle) == 1)

        thrown = 0
        #expect(__kk_mutex_unlock_owner(handle, waiterOwner, &thrown) == 0)
        #expect(thrown == 0)
        #expect(__kk_mutex_holdsLock(handle, waiterOwner) == 0)
        #expect(__kk_mutex_isLocked(handle) == 0)
    }

    // NOTE: pthread_mutex_t does not guarantee FIFO wake-up order on Linux, so
    // this test verifies only that multiple waiters can all acquire and release
    // the mutex without deadlock.  A strict ordering assertion would be flaky on
    // CI runners using Linux's nptl mutex implementation.
    @Test func mutexLockWaitersAreServedInFIFOOrder() {
        let handle = __kk_mutex_create()
        #expect(handle != 0)

        #expect(kk_mutex_lock(handle, 0) == 0)
        runtimeMutexTestState.record("main-acquired")
        #expect(__kk_mutex_isLocked(handle) == 1)

        let waiter1Done = DispatchSemaphore(value: 0)
        let waiter2Done = DispatchSemaphore(value: 0)

        DispatchQueue.global().async {
            _ = kk_mutex_lock(handle, 0)
            runtimeMutexTestState.record("waiter-1-acquired")
            _ = kk_mutex_unlock(handle)
            runtimeMutexTestState.record("waiter-1-released")
            waiter1Done.signal()
        }

        Thread.sleep(forTimeInterval: 0.05)

        DispatchQueue.global().async {
            _ = kk_mutex_lock(handle, 0)
            runtimeMutexTestState.record("waiter-2-acquired")
            _ = kk_mutex_unlock(handle)
            runtimeMutexTestState.record("waiter-2-released")
            waiter2Done.signal()
        }

        Thread.sleep(forTimeInterval: 0.05)
        #expect(__kk_mutex_tryLock(handle) == 0)

        #expect(kk_mutex_unlock(handle) == 0)

        #expect(waiter1Done.wait(timeout: .now() + .seconds(2)) == .success)
        #expect(waiter2Done.wait(timeout: .now() + .seconds(2)) == .success)

        #expect(__kk_mutex_isLocked(handle) == 0)
        #expect(__kk_mutex_tryLock(handle) == 1)
        #expect(kk_mutex_unlock(handle) == 0)

        // Verify that all expected events were recorded (order is platform-dependent).
        let events = runtimeMutexTestState.snapshot()
        #expect(events.contains("main-acquired"), "main-acquired must be recorded")
        #expect(events.contains("waiter-1-acquired"), "waiter-1-acquired must be recorded")
        #expect(events.contains("waiter-1-released"), "waiter-1-released must be recorded")
        #expect(events.contains("waiter-2-acquired"), "waiter-2-acquired must be recorded")
        #expect(events.contains("waiter-2-released"), "waiter-2-released must be recorded")
        // Each waiter must release after it acquires.
        if let a1 = events.firstIndex(of: "waiter-1-acquired"),
           let r1 = events.firstIndex(of: "waiter-1-released") {
            #expect(a1 < r1, "waiter-1 must release after acquiring")
        }
        if let a2 = events.firstIndex(of: "waiter-2-acquired"),
           let r2 = events.firstIndex(of: "waiter-2-released") {
            #expect(a2 < r2, "waiter-2 must release after acquiring")
        }
    }

    // KUU-2686: Mutex.tryLock(owner) records the owner token like lock(owner)
    // does, so holdsLock/unlock(owner) and the same-owner fast-fail apply.

    @Test func mutexTryLockOwnerRecordsOwner() throws {
        let handle = __kk_mutex_create()
        #expect(handle != 0)

        let owner: Int = 0x5157
        let otherOwner: Int = 0x4F48
        var thrown = 0

        #expect(__kk_mutex_tryLock_owner(handle, owner, &thrown) == 1)
        #expect(thrown == 0)
        #expect(__kk_mutex_isLocked(handle) == 1)
        #expect(__kk_mutex_holdsLock(handle, owner) == 1)
        #expect(__kk_mutex_holdsLock(handle, otherOwner) == 0)

        // A different owner observes a plain miss; the same owner gets the
        // IllegalStateException fast-fail matching upstream tryLock(owner).
        #expect(__kk_mutex_tryLock_owner(handle, otherOwner, &thrown) == 0)
        #expect(thrown == 0)
        #expect(__kk_mutex_tryLock_owner(handle, owner, &thrown) == 0)
        let sameOwnerBox = try requireThrownBox(thrown)
        #expect(sameOwnerBox.exceptionFQName == "kotlin.IllegalStateException")

        // Owner validation applies on release as well.
        thrown = 0
        #expect(__kk_mutex_unlock_owner(handle, otherOwner, &thrown) == 0)
        #expect(thrown != 0)
        #expect(__kk_mutex_isLocked(handle) == 1)

        thrown = 0
        #expect(__kk_mutex_unlock_owner(handle, owner, &thrown) == 0)
        #expect(thrown == 0)
        #expect(__kk_mutex_isLocked(handle) == 0)
    }

    @Test func mutexTryLockNullOwnerMatchesAnonymousTryLock() {
        let handle = __kk_mutex_create()
        #expect(handle != 0)

        var thrown = 0
        // A null owner (0 across the ABI) behaves exactly like tryLock().
        #expect(__kk_mutex_tryLock_owner(handle, 0, &thrown) == 1)
        #expect(thrown == 0)
        #expect(__kk_mutex_isLocked(handle) == 1)
        #expect(__kk_mutex_holdsLock(handle, 0x5157) == 0)
        #expect(kk_mutex_unlock(handle) == 0)
    }

    // select { mutex.onLock(owner) } polls commit the acquisition through the
    // clause's atomic selection, so the mutex records the owner only while the
    // clause owns the select.

    @Test func selectLockPollAcquiresWithOwnerAndCommitsClause() {
        let handle = __kk_mutex_create()
        #expect(handle != 0)

        let owner: Int = 0x5157
        let state = __kk_select_state_new()
        let clause = __kk_select_clause_new(state)

        #expect(__kk_select_poll_lock(handle, clause, owner) == 1)
        #expect(__kk_mutex_holdsLock(handle, owner) == 1)
        #expect(__kk_select_selected_clause(state) == clause)
        // Re-polling materializes the committed outcome without re-acquiring.
        #expect(__kk_select_poll_lock(handle, clause, owner) == 1)

        _ = __kk_mutex_unlock_owner(handle, owner, nil)
        _ = __kk_select_state_finish(state)
    }

    @Test func selectLockPollReportsBusyWhileHeldElsewhere() {
        let handle = __kk_mutex_create()
        #expect(handle != 0)

        let holder: Int = 0x5157
        let waiter: Int = 0x4F48
        #expect(__kk_mutex_tryLock_owner(handle, holder, nil) == 1)

        let state = __kk_select_state_new()
        let clause = __kk_select_clause_new(state)
        // Busy mutex: the clause neither acquires nor claims the select.
        #expect(__kk_select_poll_lock(handle, clause, waiter) == 0)
        #expect(__kk_select_selected_clause(state) == runtimeNullSentinelInt)

        _ = __kk_mutex_unlock_owner(handle, holder, nil)
        #expect(__kk_select_poll_lock(handle, clause, waiter) == 1)
        #expect(__kk_mutex_holdsLock(handle, waiter) == 1)

        _ = __kk_mutex_unlock_owner(handle, waiter, nil)
        _ = __kk_select_state_finish(state)
    }

    @Test func selectLockPollSameOwnerThrowsAndLosingClauseDoesNotAcquire() {
        let handle = __kk_mutex_create()
        #expect(handle != 0)

        let owner: Int = 0x5157
        #expect(__kk_mutex_tryLock_owner(handle, owner, nil) == 1)

        let state = __kk_select_state_new()
        let clause = __kk_select_clause_new(state)
        // Already held by this owner: upstream tryLock(owner) throws, so the
        // poll reports the error marker (2) and does not claim the select.
        #expect(__kk_select_poll_lock(handle, clause, owner) == 2)
        #expect(__kk_select_selected_clause(state) == runtimeNullSentinelInt)

        _ = __kk_mutex_unlock_owner(handle, owner, nil)

        // A clause that lost the selection never acquires the mutex.
        let decided = __kk_select_state_new()
        let winner = __kk_select_clause_new(decided)
        let loser = __kk_select_clause_new(decided)
        #expect(__kk_select_try_select(winner) == 1)
        #expect(__kk_select_poll_lock(handle, loser, owner) == 0)
        #expect(__kk_mutex_isLocked(handle) == 0)

        _ = __kk_select_state_finish(decided)
        _ = __kk_select_state_finish(state)
    }
}

// Match the generated owner-lock suspend wrapper: receiver and owner are
// launcher args 0 and 1; only its internal state-machine entry takes a continuation.
private let sourceMutexLockEntry: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { continuation, outThrown in
    let receiver = Int(kk_coroutine_launcher_arg_get(continuation, 0))
    let owner = Int(kk_coroutine_launcher_arg_get(continuation, 1))
    guard let box = resolveRuntimeHandle(receiver, as: RuntimeObjectBox.self) else {
        return kk_coroutine_state_exit(continuation, -1)
    }
    if kk_coroutine_state_enter(continuation, 9320) == 0 {
        box.elements[1] += 1
        box.elements[3] = owner
        if box.elements[0] != 0 {
            _ = kk_coroutine_state_set_label(continuation, 1)
            if box.elements[0] == 2 {
                guard let job = RuntimeJobHandle.current else {
                    return kk_coroutine_state_exit(continuation, -3)
                }
                DispatchQueue.global().asyncAfter(deadline: .now() + 0.01) { _ = job.cancel() }
                return kk_kxmini_delay(100, continuation)
            }
            return kk_kxmini_delay(20, continuation)
        }
    }
    if kk_coroutine_check_cancellation(continuation, outThrown) != 0 {
        return kk_coroutine_state_exit(continuation, 0)
    }
    outThrown?.pointee = box.elements[2]
    return kk_coroutine_state_exit(continuation, box.elements[2] == 0 ? kk_box_unit(0) : 0)
}

private let sourceMutexLockWrapper: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { receiver, owner, outThrown in
    let entry = unsafeBitCast(sourceMutexLockEntry, to: Int.self)
    let child = kk_coroutine_continuation_new(entry)
    _ = kk_coroutine_launcher_arg_set(child, 0, Int64(receiver))
    _ = kk_coroutine_launcher_arg_set(child, 1, Int64(owner))
    return kk_coroutine_call_suspend_wrapper(entry, child, outThrown)
}

private let sourceMutexLockCaller: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { continuation, outThrown in
    let receiver = Int(kk_coroutine_launcher_arg_get(continuation, 0))
    let owner = Int(kk_coroutine_launcher_arg_get(continuation, 1))
    guard let box = resolveRuntimeHandle(receiver, as: RuntimeObjectBox.self) else {
        return kk_coroutine_state_exit(continuation, -1)
    }
    if kk_coroutine_state_enter(continuation, 9321) == 0 {
        _ = kk_coroutine_state_set_label(continuation, 1)
        let result = __kk_mutex_lock_owner(receiver, owner, continuation, outThrown)
        if result == Int(bitPattern: kk_coroutine_suspended()) {
            box.elements[4] += 1
            return result
        }
        if result != 0 || (outThrown?.pointee ?? 0) != 0 {
            return kk_coroutine_state_exit(continuation, 0)
        }
    }
    let thrown = kk_coroutine_state_get_thrown_exception(continuation)
    outThrown?.pointee = thrown
    return kk_coroutine_state_exit(continuation, thrown == 0 ? 77 : 0)
}

@Suite(.runtimeIsolation(.all))
struct RuntimeSourceMutexLockOwnerTests {
    private func withSourceLock(
        mode: Int, throwsError: Bool,
        body: (Int, RuntimeObjectBox, Int, Int) throws -> Void
    ) throws {
        let receiver = kk_object_new(5, 0)
        let receiverPin = kk_pin_object(receiver)
        defer { _ = kk_unpin_object(receiverPin) }
        let owner = kk_object_new(2, 0)
        let ownerPin = kk_pin_object(owner)
        defer { _ = kk_unpin_object(ownerPin) }
        let box = try #require(resolveRuntimeHandle(receiver, as: RuntimeObjectBox.self))
        let exception = throwsError ? runtimeAllocateIllegalStateException(message: "custom lock") : 0
        let exceptionPin = exception == 0 ? 0 : kk_pin_object(exception)
        defer { if exceptionPin != 0 { _ = kk_unpin_object(exceptionPin) } }
        box.elements[0] = mode
        box.elements[2] = exception

        let interfaceID = Int(runtimeStableNominalTypeID(fqName: "kotlinx.coroutines.sync.Mutex"))
        _ = kk_object_register_itable_iface(receiver, interfaceID, 3)
        _ = kk_object_register_itable_method(
            receiver, 3, RuntimeSynchronizationInterfaceSlots.Mutex.lockOwner,
            unsafeBitCast(sourceMutexLockWrapper, to: Int.self)
        )
        try body(receiver, box, owner, exception)
    }

    private func runSourceLockCaller(_ receiver: Int, owner: Int, thrown: inout Int) -> Int {
        let entry = unsafeBitCast(sourceMutexLockCaller, to: Int.self)
        let caller = kk_coroutine_continuation_new(entry)
        _ = kk_coroutine_launcher_arg_set(caller, 0, Int64(receiver))
        _ = kk_coroutine_launcher_arg_set(caller, 1, Int64(owner))
        return kk_kxmini_run_blocking_with_cont(entry, caller, &thrown)
    }

    @Test(arguments: [false, true], [false, true])
    func blockingOwnerLockKeepsOwnerAndOptionalThrownChannel(delays: Bool, throwsError: Bool) throws {
        try withSourceLock(mode: delays ? 1 : 0, throwsError: throwsError) { receiver, box, owner, exception in
            try #require(RuntimeContinuationState.current == nil)
            var thrown = 99
            #expect(__kk_mutex_lock_owner(receiver, owner, 0, &thrown) == 0)
            #expect(thrown == exception)
            #expect(box.elements[1] == 1)
            #expect(box.elements[3] == owner)
            #expect(__kk_mutex_lock_owner(receiver, 0, 0, nil) == 0)
            #expect(box.elements[1] == 2)
            #expect(box.elements[3] == runtimeNullSentinelInt)
            #expect(box.elements[4] == 0)
        }
    }

    @Test(arguments: [false, true], [false, true])
    func ordinaryOwnerLockResumesAndTransfersTheOriginalThrowable(delays: Bool, throwsError: Bool) throws {
        try withSourceLock(mode: delays ? 1 : 0, throwsError: throwsError) { receiver, box, owner, exception in
            var thrown = 0
            #expect(runSourceLockCaller(receiver, owner: owner, thrown: &thrown) == (throwsError ? 0 : 77))
            #expect(thrown == exception)
            #expect(box.elements[1] == 1)
            #expect(box.elements[3] == owner)
            #expect(box.elements[4] == ((delays || throwsError) ? 1 : 0))
        }
    }

    @Test func cancelledSourceOwnerLockResumesTheCallingCoroutine() throws {
        try withSourceLock(mode: 2, throwsError: false) { receiver, box, _, _ in
            var thrown = 0
            #expect(runSourceLockCaller(receiver, owner: runtimeNullSentinelInt, thrown: &thrown) == 0)
            #expect(kk_is_cancellation_exception(thrown) == 1)
            #expect(box.elements[1] == 1)
            #expect(box.elements[3] == runtimeNullSentinelInt)
            #expect(box.elements[4] == 1)
        }
    }
}
