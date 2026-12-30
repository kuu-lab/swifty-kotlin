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
