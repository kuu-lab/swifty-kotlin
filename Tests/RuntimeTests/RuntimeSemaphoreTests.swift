import Dispatch
import Foundation
import RuntimeABI
@testable import Runtime
import Testing

private func resetRuntimeSemaphoreTestState() {}

@Suite(.runtimeIsolation(.gcOnly, resetAdditionalState: resetRuntimeSemaphoreTestState))
struct RuntimeSemaphoreTests {
    @Test func validatedSemaphoreAllocationIsNonthrowing() throws {
        let name = "__kk_semaphore_create"
        let spec = try #require(RuntimeABISpec.byName[name])
        #expect(!spec.isThrowing)
        #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
        #expect(spec.parameterTypeStrings == [RuntimeABICType.intptr.rawValue])
        let handle = __kk_semaphore_create(2)
        #expect(handle != 0 && __kk_semaphore_availablePermits(handle) == 2)
    }

    @Test func semaphoreCreateAcquireTryAcquireAndRelease() {
        let handle = __kk_semaphore_create(2)
        #expect(handle != 0)

        #expect(__kk_semaphore_availablePermits(handle) == 2)
        #expect(kk_semaphore_acquire(handle, 0) == 0)
        #expect(__kk_semaphore_availablePermits(handle) == 1)
        #expect(__kk_semaphore_tryAcquire(handle) == 1)
        #expect(__kk_semaphore_availablePermits(handle) == 0)
        #expect(__kk_semaphore_tryAcquire(handle) == 0)
        #expect(kk_semaphore_release(handle) == 0)
        #expect(__kk_semaphore_availablePermits(handle) == 1)
        #expect(kk_semaphore_release(handle) == 0)
        #expect(__kk_semaphore_availablePermits(handle) == 2)
    }

    @Test func semaphoreReleaseBeyondPermitsThrowsIllegalStateException() throws {
        let handle = __kk_semaphore_create(1)
        #expect(handle != 0)
        #expect(__kk_semaphore_availablePermits(handle) == 1)

        var thrown = 0
        #expect(kk_semaphore_release(handle, &thrown) == 0)
        let box = try requireThrownBox(thrown)
        #expect(box.exceptionFQName == "kotlin.IllegalStateException")
        #expect(box.message == "The number of released permits cannot be greater than 1")
        #expect(__kk_semaphore_availablePermits(handle) == 1)

        thrown = 0
        #expect(kk_semaphore_acquire(handle, 0) == 0)
        #expect(kk_semaphore_release(handle, &thrown) == 0)
        #expect(thrown == 0)
        #expect(__kk_semaphore_availablePermits(handle) == 1)
    }

    // KSP-677: Semaphore.withPermit is Kotlin source composing the c-soft
    // acquire()/release() kernel primitives, so its runtime coverage is the
    // acquire/tryAcquire/release paths in this suite.
    @Test func semaphoreAcquireBlocksUntilPermitAvailable() {
        let handle = __kk_semaphore_create(1)
        #expect(handle != 0)
        #expect(kk_semaphore_acquire(handle, 0) == 0)

        let waiterAcquired = DispatchSemaphore(value: 0)
        let waiterDone = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            #expect(
                kk_semaphore_acquire(handle, 0) == 0,
                "a blocking acquire must return 0 once unblocked"
            )
            waiterAcquired.signal()
            _ = kk_semaphore_release(handle)
            waiterDone.signal()
        }

        // The waiter must genuinely block while the only permit is held by the
        // main thread — a non-blocking (buggy) acquire would signal immediately.
        #expect(
            waiterAcquired.wait(timeout: .now() + 0.2) == .timedOut,
            "waiter must not acquire while the permit is held"
        )

        #expect(kk_semaphore_release(handle) == 0)
        #expect(
            waiterAcquired.wait(timeout: .now() + 2) == .success,
            "waiter must acquire once the permit is released"
        )
        #expect(waiterDone.wait(timeout: .now() + 2) == .success)
        #expect(__kk_semaphore_availablePermits(handle) == 1)
    }
}

@Suite(.runtimeIsolation(.all))
struct RuntimeSourceSemaphoreReleaseTests {
    @Test func ordinaryReleaseDispatchUsesRegisteredInterfaceSlotAndPreservesThrownIdentity() throws {
        // An ordinary generated object can implement another interface first;
        // the Semaphore physical itable index is deliberately nonzero.
        let receiver = kk_object_new(2, 0)
        let box = try #require(resolveRuntimeHandle(receiver, as: RuntimeObjectBox.self))
        let callback: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { raw, outThrown in
            guard let box = resolveRuntimeHandle(raw, as: RuntimeObjectBox.self) else { return -1 }
            box.elements[0] += 1
            if box.elements[1] != 0 {
                runtimeSetThrown(outThrown, box.elements[1])
            }
            return 91
        }
        let interfaceID = Int(runtimeStableNominalTypeID(fqName: "kotlinx.coroutines.sync.Semaphore"))
        _ = kk_object_register_itable_iface(receiver, interfaceID, 3)
        _ = kk_object_register_itable_method(
            receiver, 3, RuntimeSynchronizationInterfaceSlots.Semaphore.release,
            unsafeBitCast(callback, to: Int.self)
        )

        var thrown = 123
        #expect(kk_semaphore_release(receiver, &thrown) == 0)
        #expect(thrown == 0)
        #expect(box.elements[0] == 1)

        let exception = runtimeAllocateIllegalStateException(message: "custom release")
        box.elements[1] = exception
        #expect(kk_semaphore_release(receiver, &thrown) == 0)
        #expect(thrown == exception)
        #expect(box.elements[0] == 2)

        box.elements[1] = 0
        #expect(kk_semaphore_release(receiver, &thrown) == 0)
        #expect(thrown == 0)
        #expect(box.elements[0] == 3)
    }
}

// Match the ordinary generated suspend wrapper's physical ABI. Its child
// continuation receives the receiver in launcher argument zero, while the
// wrapper itself binds the child to the ambient caller.
private let sourceAcquireEntry: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { continuation, outThrown in
    let receiver = Int(kk_coroutine_launcher_arg_get(continuation, 0))
    guard let box = resolveRuntimeHandle(receiver, as: RuntimeObjectBox.self) else {
        return kk_coroutine_state_exit(continuation, -1)
    }
    if kk_coroutine_state_enter(continuation, 9310) == 0 {
        box.elements[1] += 1
        if box.elements[0] != 0 {
            _ = kk_coroutine_state_set_label(continuation, 1)
            if box.elements[0] == 2 {
                // Cancel the actual inherited coroutine Job while the child
                // is delayed. A short finite delay bounds failure cases.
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
    if box.elements[2] != 0 {
        outThrown?.pointee = box.elements[2]
        return kk_coroutine_state_exit(continuation, 0)
    }
    outThrown?.pointee = 0
    return kk_coroutine_state_exit(continuation, kk_box_unit(0))
}

private let sourceAcquireWrapper: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { receiver, outThrown in
    let entry = unsafeBitCast(sourceAcquireEntry, to: Int.self)
    let child = kk_coroutine_continuation_new(entry)
    _ = kk_coroutine_launcher_arg_set(child, 0, Int64(receiver))
    return kk_coroutine_call_suspend_wrapper(entry, child, outThrown)
}

private let sourceAcquireCaller: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { continuation, outThrown in
    let receiver = Int(kk_coroutine_launcher_arg_get(continuation, 0))
    guard let box = resolveRuntimeHandle(receiver, as: RuntimeObjectBox.self) else {
        return kk_coroutine_state_exit(continuation, -1)
    }
    if kk_coroutine_state_enter(continuation, 9311) == 0 {
        _ = kk_coroutine_state_set_label(continuation, 1)
        let result = kk_semaphore_acquire(receiver, continuation)
        if result == Int(bitPattern: kk_coroutine_suspended()) {
            box.elements[3] += 1
            return result
        }
        if result != 0 {
            return kk_coroutine_state_exit(continuation, -2)
        }
    }
    let thrown = kk_coroutine_state_get_thrown_exception(continuation)
    outThrown?.pointee = thrown
    return kk_coroutine_state_exit(continuation, thrown == 0 ? 77 : 0)
}

@Suite(.runtimeIsolation(.all))
struct RuntimeSourceSemaphoreAcquireTests {
    private func registerSourceAcquire(_ receiver: Int) {
        let interfaceID = Int(runtimeStableNominalTypeID(fqName: "kotlinx.coroutines.sync.Semaphore"))
        _ = kk_object_register_itable_iface(receiver, interfaceID, 3)
        _ = kk_object_register_itable_method(
            receiver, 3, RuntimeSynchronizationInterfaceSlots.Semaphore.acquire,
            unsafeBitCast(sourceAcquireWrapper, to: Int.self)
        )
    }

    @Test(arguments: [false, true])
    func blockingAcquireUsesTheSameOrdinarySuspendWrapper(delays: Bool) throws {
        let receiver = kk_object_new(4, 0)
        let pin = kk_pin_object(receiver)
        defer { _ = kk_unpin_object(pin) }
        let box = try #require(resolveRuntimeHandle(receiver, as: RuntimeObjectBox.self))
        box.elements[0] = delays ? 1 : 0
        registerSourceAcquire(receiver)
        try #require(RuntimeContinuationState.current == nil)
        #expect(kk_semaphore_acquire(receiver, 0) == 0)
        #expect(box.elements[1] == 1)
        #expect(box.elements[3] == 0)
    }

    @Test func cancelledSourceAcquireResumesTheCallingCoroutine() throws {
        let receiver = kk_object_new(4, 0)
        let pin = kk_pin_object(receiver)
        defer { _ = kk_unpin_object(pin) }
        let box = try #require(resolveRuntimeHandle(receiver, as: RuntimeObjectBox.self))
        box.elements[0] = 2
        registerSourceAcquire(receiver)
        let entry = unsafeBitCast(sourceAcquireCaller, to: Int.self)
        let caller = kk_coroutine_continuation_new(entry)
        _ = kk_coroutine_launcher_arg_set(caller, 0, Int64(receiver))
        var thrown = 0
        #expect(kk_kxmini_run_blocking_with_cont(entry, caller, &thrown) == 0)
        #expect(kk_is_cancellation_exception(thrown) == 1)
        #expect(box.elements[1] == 1)
        #expect(box.elements[3] == 1)
    }

    @Test(arguments: [false, true], [false, true])
    func ordinaryAcquireDispatchCompletesOrResumesAndTransfersTheOriginalThrowable(
        delays: Bool, throwsError: Bool
    ) throws {
        let receiver = kk_object_new(4, 0)
        let receiverPin = kk_pin_object(receiver)
        defer { _ = kk_unpin_object(receiverPin) }
        let box = try #require(resolveRuntimeHandle(receiver, as: RuntimeObjectBox.self))
        let exception = throwsError ? runtimeAllocateIllegalStateException(message: "custom acquire") : 0
        let exceptionPin = exception == 0 ? 0 : kk_pin_object(exception)
        defer { if exceptionPin != 0 { _ = kk_unpin_object(exceptionPin) } }
        box.elements[0] = delays ? 1 : 0
        box.elements[2] = exception
        registerSourceAcquire(receiver)
        let entry = unsafeBitCast(sourceAcquireCaller, to: Int.self)
        let caller = kk_coroutine_continuation_new(entry)
        _ = kk_coroutine_launcher_arg_set(caller, 0, Int64(receiver))
        var thrown = 0
        let result = kk_kxmini_run_blocking_with_cont(entry, caller, &thrown)
        #expect(result == (throwsError ? 0 : 77))
        #expect(thrown == exception)
        #expect(box.elements[1] == 1)
        // An immediate exceptional child must enter the resume label just like
        // a delayed child; it never returns a successful zero from acquire.
        #expect(box.elements[3] == ((delays || throwsError) ? 1 : 0))
    }
}

@Suite(.runtimeIsolation(.all))
struct RuntimeSemaphoreOrdinaryMembersTests {
    @Test func synchronizationFactoriesPreserveRegisteredNativeBoxIdentity() {
        let mutex = __kk_mutex_create()
        let semaphore = __kk_semaphore_create(2)
        #expect(resolveRuntimeHandle(mutex, as: RuntimeMutexHandle.self) != nil)
        #expect(resolveRuntimeHandle(semaphore, as: RuntimeSemaphoreHandle.self) != nil)
        for raw in [mutex, semaphore] {
            let key = UInt(bitPattern: raw)
            runtimeStorage.withGCLock { state in
                #expect(state.objectPointers.contains(key))
                #expect(!state.managedObjectPointers.contains(key))
                #expect(state.retainedObjectHeapFields[key] == nil)
            }
            #expect(runtimeObjectTypeID(rawValue: raw) == nil)
        }
        #expect(__kk_mutex_tryLock(mutex) == 1)
        #expect(kk_mutex_unlock(mutex) == 0)
        #expect(__kk_semaphore_availablePermits(semaphore) == 2)
    }

    @Test func factoryHandleRegistersCheckedOrdinaryMembersAndRetainsRawABI() throws {
        let handle = __kk_semaphore_create(2)
        let interface = Int(runtimeStableNominalTypeID(fqName: "kotlinx.coroutines.sync.Semaphore"))
        typealias CheckedUnary = @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int
        let tryPointer = kk_itable_lookup_dynamic(
            handle, interface, RuntimeSynchronizationInterfaceSlots.Semaphore.tryAcquire)
        let permitsPointer = kk_itable_lookup_dynamic(
            handle, interface, RuntimeSynchronizationInterfaceSlots.Semaphore.availablePermits)
        try #require(tryPointer != 0 && permitsPointer != 0)
        let tryAcquire = unsafeBitCast(tryPointer, to: CheckedUnary.self)
        let availablePermits = unsafeBitCast(permitsPointer, to: CheckedUnary.self)

        var thrown = 99
        #expect(availablePermits(handle, &thrown) == 2)
        #expect(thrown == 0)
        #expect(tryAcquire(handle, &thrown) == 1)
        #expect(__kk_semaphore_availablePermits(handle) == 1)
        #expect(__kk_semaphore_tryAcquire(handle) == 1)
        thrown = 99
        #expect(tryAcquire(handle, &thrown) == 0)
        #expect(thrown == 0)
        #expect(availablePermits(handle, &thrown) == 0)
        #expect(kk_semaphore_release(handle, &thrown) == 0)
        #expect(availablePermits(handle, &thrown) == 1)
        #expect(thrown == 0)
    }
}
