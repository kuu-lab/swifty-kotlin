import Foundation
import RuntimeABI
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

final class RuntimeMutexHandle: @unchecked Sendable {
    private let lock = NSLock()
    private var isHeld = false
    private var owner: Int = 0
    private enum Waiter {
        case blocking(DispatchSemaphore, owner: Int)
        case coroutine(RuntimeCancellableContinuation, owner: Int)
    }
    private var waiters = RuntimeFIFOQueue<Waiter>()

    var isLocked: Bool {
        lock.lock()
        defer { lock.unlock() }
        return isHeld
    }

    func holdsLock(owner: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return owner != 0 && isHeld && self.owner == owner
    }

    func tryLock() -> Bool {
        tryLock(owner: 0) == .acquired
    }

    enum TryLockOutcome {
        case acquired
        case busy
        case alreadyLockedByOwner
    }

    func tryLock(owner: Int) -> TryLockOutcome {
        lock.lock()
        defer { lock.unlock() }
        if isHeld {
            if owner != 0 && self.owner == owner {
                return .alreadyLockedByOwner
            }
            return .busy
        }
        if !waiters.isEmpty {
            return .busy
        }
        isHeld = true
        self.owner = owner
        return .acquired
    }

    func lockSync(continuation: Int, owner: Int = 0, outThrown: UnsafeMutablePointer<Int>? = nil) -> Int {
        lock.lock()
        if !isHeld && waiters.isEmpty {
            isHeld = true
            self.owner = owner
            lock.unlock()
            return 0
        }
        if isHeld, owner != 0, self.owner == owner {
            lock.unlock()
            if let outThrown {
                outThrown.pointee = runtimeAllocateIllegalStateException(
                    message: "This mutex is already locked by the specified owner"
                )
            }
            return 0
        }
        if continuation == 0 {
            let sema = DispatchSemaphore(value: 0)
            waiters.enqueue(.blocking(sema, owner: owner))
            lock.unlock()
            // A blocking (non-suspend-context) acquisition may be running on a
            // runBlocking event loop, where the holder that will release is
            // itself a coroutine queued on that loop; keep draining rather than
            // park the only thread that can run it.
            runtimeWaitDrainingEventLoop(sema)
            return 0
        }
        // Install delivery before parent cancellation can wake the caller.
        // A cancelled delivery returns any ownership transferred by unlock().
        let waiter = RuntimeCancellableContinuation(delegate: continuation)
        let result = waiter.getResult(nil)
        waiters.enqueue(.coroutine(waiter, owner: owner))
        waiter.initParent()
        lock.unlock()
        return result
    }

    @discardableResult
    func unlock(expectedOwner: Int = 0) -> Int {
        lock.lock()
        guard isHeld else {
            lock.unlock()
            return runtimeAllocateIllegalStateException(message: "This mutex is not locked")
        }
        if expectedOwner != 0, owner != expectedOwner {
            lock.unlock()
            return runtimeAllocateIllegalStateException(
                message: "This mutex is locked by a different owner"
            )
        }
        while let waiter = waiters.dequeue() {
            switch waiter {
            case let .blocking(sema, owner):
                self.owner = owner
                lock.unlock()
                sema.signal()
                return 0
            case let .coroutine(continuation, owner):
                if continuation.stateValue == 2 {
                    continue
                }
                self.owner = owner
                lock.unlock()
                continuation.resume(value: 0) { [self] in
                    _ = unlock(expectedOwner: owner)
                }
                return 0
            }
        }
        isHeld = false
        owner = 0
        lock.unlock()
        return 0
    }
}

final class RuntimeSemaphoreHandle: @unchecked Sendable {
    private let lock = NSLock()
    private let maxPermits: Int
    private var permits: Int
    private enum Waiter {
        case blocking(DispatchSemaphore)
        case coroutine(Int)
    }
    private var waiters = RuntimeFIFOQueue<Waiter>()

    init(permits: Int) {
        precondition(permits >= 0, "Semaphore permits must be non-negative")
        self.maxPermits = permits
        self.permits = permits
    }

    var availablePermits: Int {
        lock.lock()
        defer { lock.unlock() }
        return permits
    }

    func tryAcquire() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if permits > 0 {
            permits -= 1
            return true
        }
        return false
    }

    func acquireSync(continuation: Int) -> Int {
        lock.lock()
        if permits > 0 {
            permits -= 1
            lock.unlock()
            return 0
        }
        if continuation == 0 {
            let sema = DispatchSemaphore(value: 0)
            waiters.enqueue(.blocking(sema))
            lock.unlock()
            // A blocking (non-suspend-context) acquisition may be running on a
            // runBlocking event loop, where the holder that will release is
            // itself a coroutine queued on that loop; keep draining rather than
            // park the only thread that can run it.
            runtimeWaitDrainingEventLoop(sema)
            return 0
        }
        waiters.enqueue(.coroutine(continuation))
        lock.unlock()
        return Int(bitPattern: kk_coroutine_suspended())
    }

    @discardableResult
    func release() -> Int {
        lock.lock()
        while let waiter = waiters.dequeue() {
            switch waiter {
            case let .blocking(sema):
                lock.unlock()
                sema.signal()
                return 0
            case let .coroutine(continuation):
                if runtimeSyncContinuationIsCancelled(continuation) {
                    continue
                }
                lock.unlock()
                runtimeSyncResume(continuation)
                return 0
            }
        }
        guard permits < maxPermits else {
            lock.unlock()
            return runtimeAllocateIllegalStateException(
                message: "The number of released permits cannot be greater than \(maxPermits)"
            )
        }
        permits += 1
        lock.unlock()
        return 0
    }
}

private func runtimeSyncResume(_ continuation: Int) {
    guard continuation != 0,
          let state = runtimeContinuationState(from: continuation)
    else {
        return
    }
    state.signalResume()
}

private func runtimeSyncContinuationIsCancelled(_ continuation: Int) -> Bool {
    guard continuation != 0,
          let state = runtimeContinuationState(from: continuation),
          let job = state.jobHandle
    else {
        return false
    }
    return job.cancellationSnapshot()
}

private func runtimeSyncHandle<T: AnyObject>(
    _ handle: Int, as _: T.Type, _ caller: StaticString, _ kind: StaticString
) -> T {
    guard let ptr = UnsafeMutableRawPointer(bitPattern: handle) else {
        invalidContainerPanic(caller, kind)
    }
    return Unmanaged<T>.fromOpaque(ptr).takeUnretainedValue()
}

@_cdecl("__kk_mutex_create")
public func __kk_mutex_create() -> Int {
    registerRuntimeObject(RuntimeMutexHandle())
}

@_cdecl("kk_mutex_lock")
public func kk_mutex_lock(_ handle: Int, _ continuation: Int) -> Int {
    let mutex = runtimeSyncHandle(handle, as: RuntimeMutexHandle.self, "kk_mutex_lock", "mutex")
    return mutex.lockSync(continuation: continuation)
}

@_cdecl("kk_mutex_unlock")
public func kk_mutex_unlock(_ handle: Int, _ outThrown: UnsafeMutablePointer<Int>? = nil) -> Int {
    return runtimeThrowingBridge(outThrown) {
        let mutex = runtimeSyncHandle(handle, as: RuntimeMutexHandle.self, "kk_mutex_unlock", "mutex")
        let thrown = mutex.unlock()
        if thrown != 0 {
            runtimeSetThrown(outThrown, thrown)
        }
        return 0
    }
}

private func runtimeMutexNormalizeOwner(_ owner: Int) -> Int {
    owner == runtimeNullSentinelInt ? 0 : owner
}

private func runtimeMutexSourceOwner(_ owner: Int) -> Int {
    owner == 0 ? runtimeNullSentinelInt : owner
}

// A generated suspend wrapper binds its child to the ambient caller, not
// the explicit continuation argument carried by the legacy runtime ABI.
private func runtimeMatchesAmbientSyncContinuation(_ continuation: Int) -> Bool {
    let caller = RuntimeContinuationState.current
    if continuation == 0 { return caller == nil }
    guard let explicitCaller = runtimeContinuationState(from: continuation) else { return false }
    return explicitCaller === caller
}

@_cdecl("__kk_mutex_lock_owner")
public func __kk_mutex_lock_owner(
    _ handle: Int,
    _ owner: Int,
    _ continuation: Int,
    _ outThrown: UnsafeMutablePointer<Int>? = nil
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        if let mutex = resolveRuntimeHandle(handle, as: RuntimeMutexHandle.self) {
            return mutex.lockSync(
                continuation: continuation,
                owner: runtimeMutexNormalizeOwner(owner),
                outThrown: outThrown
            )
        }
        guard runtimeMatchesAmbientSyncContinuation(continuation) else {
            invalidContainerPanic("__kk_mutex_lock_owner", "continuation")
        }
        var sourceThrown = 0
        guard let receiver = resolveRuntimeHandle(handle, as: RuntimeObjectBox.self),
              let result = withExtendedLifetime(receiver, {
                  runtimeSourceInterfaceCall1(
                      handle, runtimeMutexSourceOwner(owner),
                      interfaceTypeID: runtimeMutexInterfaceTypeID,
                      methodSlot: RuntimeSynchronizationInterfaceSlots.Mutex.lockOwner,
                      context: "Mutex.lock(owner) dispatch",
                      outThrown: &sourceThrown
                  )
              })
        else {
            invalidContainerPanic("__kk_mutex_lock_owner", "mutex")
        }
        if sourceThrown != 0 {
            runtimeSetThrown(outThrown, sourceThrown)
        }
        // The ordinary wrapper boxes Unit on immediate success. Preserve
        // the legacy status word or the exact suspension token.
        return result == Int(bitPattern: kk_coroutine_suspended()) ? result : 0
    }
}

private let runtimeMutexInterfaceTypeID = runtimeStableNominalTypeID(
    fqName: "kotlinx.coroutines.sync.Mutex"
)

@_cdecl("__kk_mutex_unlock_owner")
public func __kk_mutex_unlock_owner(
    _ handle: Int,
    _ owner: Int,
    _ outThrown: UnsafeMutablePointer<Int>? = nil
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        if let mutex = resolveRuntimeHandle(handle, as: RuntimeMutexHandle.self) {
            let thrown = mutex.unlock(expectedOwner: runtimeMutexNormalizeOwner(owner))
            if thrown != 0 {
                runtimeSetThrown(outThrown, thrown)
            }
            return 0
        }
        // The raw bridge remains callable by older artifacts. An ordinary
        // Kotlin implementation owns the selected owner overload's itable
        // slot instead of the factory's private storage. Legacy zero denotes
        // a null owner; generated nullable arguments use the null sentinel.
        let sourceOwner = runtimeMutexSourceOwner(owner)
        var sourceThrown = 0
        guard let receiver = resolveRuntimeHandle(handle, as: RuntimeObjectBox.self),
              withExtendedLifetime(receiver, {
                  runtimeSourceInterfaceCall1(
                      handle, sourceOwner,
                      interfaceTypeID: runtimeMutexInterfaceTypeID,
                      methodSlot: RuntimeSynchronizationInterfaceSlots.Mutex.unlockOwner,
                      context: "Mutex.unlock(owner) dispatch",
                      outThrown: &sourceThrown
                  )
              }) != nil
        else {
            invalidContainerPanic("__kk_mutex_unlock_owner", "mutex")
        }
        // Match the legacy raw bridge's optional thrown channel.
        if sourceThrown != 0 {
            runtimeSetThrown(outThrown, sourceThrown)
        }
        return 0
    }
}

@_cdecl("__kk_mutex_tryLock")
public func __kk_mutex_tryLock(_ handle: Int) -> Int {
    let mutex = runtimeSyncHandle(handle, as: RuntimeMutexHandle.self, "__kk_mutex_tryLock", "mutex")
    return mutex.tryLock() ? 1 : 0
}

@_cdecl("__kk_mutex_tryLock_owner")
public func __kk_mutex_tryLock_owner(
    _ handle: Int,
    _ owner: Int,
    _ outThrown: UnsafeMutablePointer<Int>? = nil
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        let mutex = runtimeSyncHandle(handle, as: RuntimeMutexHandle.self, "__kk_mutex_tryLock_owner", "mutex")
        switch mutex.tryLock(owner: runtimeMutexNormalizeOwner(owner)) {
        case .acquired:
            return 1
        case .busy:
            return 0
        case .alreadyLockedByOwner:
            outThrown?.pointee = runtimeAllocateIllegalStateException(
                message: "This mutex is already locked by the specified owner"
            )
            return 0
        }
    }
}

/// `select { mutex.onLock(owner) }` poll. The acquisition is committed
/// through the clause's atomic selection: the mutex is taken only while
/// this clause owns (or wins) the select, so a losing clause never holds
/// the lock. Returns 1 when the clause owns the lock, 0 while the mutex is
/// still held elsewhere or the select decided for another clause, and 2
/// for the same-owner IllegalStateException upstream `tryLock(owner)`
/// reports. Lock order: `runtimeSelectClaimLock` → mutex lock.
@_cdecl("__kk_select_poll_lock")
public func __kk_select_poll_lock(_ handle: Int, _ clauseRaw: Int, _ owner: Int) -> Int {
    guard let ptr = UnsafeMutableRawPointer(bitPattern: handle),
          let mutex = tryCast(ptr, to: RuntimeMutexHandle.self),
          let clause = resolveRuntimeHandle(clauseRaw, as: RuntimeSelectClause.self),
          let select = clause.select else {
        return 0
    }
    runtimeSelectClaimLock.lock()
    defer { runtimeSelectClaimLock.unlock() }
    if clause.delivered {
        return clause.deliveredStatus == kChannelResultSuccess ? 1 : 0
    }
    if select.isDecidedUnlocked {
        return 0
    }
    switch mutex.tryLock(owner: runtimeMutexNormalizeOwner(owner)) {
    case .acquired:
        _ = select.trySelectUnlocked(clause)
        clause.delivered = true
        clause.deliveredStatus = kChannelResultSuccess
        return 1
    case .busy:
        return 0
    case .alreadyLockedByOwner:
        return 2
    }
}

@_cdecl("__kk_mutex_isLocked")
public func __kk_mutex_isLocked(_ handle: Int) -> Int {
    let mutex = runtimeSyncHandle(handle, as: RuntimeMutexHandle.self, "__kk_mutex_isLocked", "mutex")
    return mutex.isLocked ? 1 : 0
}

@_cdecl("__kk_mutex_holdsLock")
public func __kk_mutex_holdsLock(_ handle: Int, _ owner: Int) -> Int {
    let mutex = runtimeSyncHandle(handle, as: RuntimeMutexHandle.self, "__kk_mutex_holdsLock", "mutex")
    return mutex.holdsLock(owner: runtimeMutexNormalizeOwner(owner)) ? 1 : 0
}

private let runtimeSemaphoreInterfaceTypeID = runtimeStableNominalTypeID(
    fqName: "kotlinx.coroutines.sync.Semaphore"
)

// The factory's actual typed runtime carrier supplies the ordinary checked
// interface ABI for the two Kotlin-declared members. Keep the legacy raw
// entry points callable by older artifacts without changing their ABI.
private let runtimeSemaphoreTryAcquireEntry: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { handle, outThrown in
    outThrown?.pointee = 0
    return __kk_semaphore_tryAcquire(handle)
}

private let runtimeSemaphoreAvailablePermitsEntry: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { handle, outThrown in
    outThrown?.pointee = 0
    return __kk_semaphore_availablePermits(handle)
}

@_cdecl("__kk_semaphore_create")
public func __kk_semaphore_create(_ permits: Int) -> Int {
    let handle = registerRuntimeObject(RuntimeSemaphoreHandle(permits: permits))
    _ = kk_object_register_itable_iface(handle, Int(runtimeSemaphoreInterfaceTypeID), 0)
    _ = kk_object_register_itable_method(
        handle, 0, RuntimeSynchronizationInterfaceSlots.Semaphore.tryAcquire,
        unsafeBitCast(runtimeSemaphoreTryAcquireEntry, to: Int.self)
    )
    _ = kk_object_register_itable_method(
        handle, 0, RuntimeSynchronizationInterfaceSlots.Semaphore.availablePermits,
        unsafeBitCast(runtimeSemaphoreAvailablePermitsEntry, to: Int.self)
    )
    return handle
}

@_cdecl("kk_semaphore_acquire")
public func kk_semaphore_acquire(_ handle: Int, _ continuation: Int) -> Int {
    if let semaphore = resolveRuntimeHandle(handle, as: RuntimeSemaphoreHandle.self) {
        return semaphore.acquireSync(continuation: continuation)
    }
    guard runtimeMatchesAmbientSyncContinuation(continuation) else {
        invalidContainerPanic("kk_semaphore_acquire", "continuation")
    }
    guard let receiver = resolveRuntimeHandle(handle, as: RuntimeObjectBox.self),
          let result = withExtendedLifetime(receiver, {
              runtimeSourceInterfaceCall0(
                  handle,
                  interfaceTypeID: runtimeSemaphoreInterfaceTypeID,
                  methodSlot: RuntimeSynchronizationInterfaceSlots.Semaphore.acquire,
                  context: "Semaphore.acquire dispatch"
              )
          })
    else {
        invalidContainerPanic("kk_semaphore_acquire", "semaphore")
    }
    // Source wrappers return boxed Unit on immediate success. The existing
    // runtime ABI returns zero on success and the exact suspension token on
    // suspension/inline exceptional resumption.
    return result == Int(bitPattern: kk_coroutine_suspended()) ? result : 0
}

@_cdecl("kk_semaphore_release")
public func kk_semaphore_release(_ handle: Int, _ outThrown: UnsafeMutablePointer<Int>? = nil) -> Int {
    return runtimeThrowingBridge(outThrown) {
        if let semaphore = resolveRuntimeHandle(handle, as: RuntimeSemaphoreHandle.self) {
            let thrown = semaphore.release()
            if thrown != 0 {
                runtimeSetThrown(outThrown, thrown)
            }
            return 0
        }
        // Source implementations use the declared interface's ordinary
        // itable, not the private storage layout of the factory handle.
        guard let receiver = resolveRuntimeHandle(handle, as: RuntimeObjectBox.self),
              withExtendedLifetime(receiver, {
                  runtimeSourceInterfaceCall0(
                      handle,
                      interfaceTypeID: runtimeSemaphoreInterfaceTypeID,
                      methodSlot: RuntimeSynchronizationInterfaceSlots.Semaphore.release,
                      context: "Semaphore.release dispatch",
                      outThrown: outThrown
                  )
              }) != nil
        else {
            invalidContainerPanic("kk_semaphore_release", "semaphore")
        }
        return 0
    }
}

@_cdecl("__kk_semaphore_tryAcquire")
public func __kk_semaphore_tryAcquire(_ handle: Int) -> Int {
    guard let semaphore = resolveRuntimeHandle(handle, as: RuntimeSemaphoreHandle.self) else {
        invalidContainerPanic("__kk_semaphore_tryAcquire", "semaphore")
    }
    return semaphore.tryAcquire() ? 1 : 0
}

@_cdecl("__kk_semaphore_availablePermits")
public func __kk_semaphore_availablePermits(_ handle: Int) -> Int {
    guard let semaphore = resolveRuntimeHandle(handle, as: RuntimeSemaphoreHandle.self) else {
        invalidContainerPanic("__kk_semaphore_availablePermits", "semaphore")
    }
    return semaphore.availablePermits
}

@_cdecl("__kk_lock_withLock")
public func kk_lock_bridge_withLock(
    _ handle: Int,
    _ actionFnPtr: Int,
    _ actionClosureRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        let mutex = runtimeSyncHandle(handle, as: RuntimeMutexHandle.self, "__kk_lock_withLock", "mutex")

        _ = mutex.lockSync(continuation: 0)
        defer { mutex.unlock() }

        var thrown = 0
        let result = runtimeInvokeClosureThunk(fnPtr: actionFnPtr, closureRaw: actionClosureRaw, outThrown: &thrown)
        if thrown != 0 {
            return handleCollectionLambdaThrow(thrown, outThrown)
        }
        return result
    }
}
