package kotlinx.coroutines.sync

import kotlin.internal.KsSymbolName

@KsSymbolName("__kk_mutex_create")
internal external fun __kkMutexCreate(): Mutex

@KsSymbolName("__kk_mutex_isLocked")
internal external fun __kkMutexIsLocked(mutex: Mutex): Boolean

@KsSymbolName("__kk_mutex_holdsLock")
internal external fun __kkMutexHoldsLock(mutex: Mutex, owner: Any): Boolean

@KsSymbolName("__kk_mutex_tryLock")
internal external fun __kkMutexTryLock(mutex: Mutex): Boolean

@KsSymbolName("__kk_mutex_tryLock_owner")
internal external fun __kkMutexTryLockOwner(mutex: Mutex, owner: Any?): Boolean

public fun Mutex(locked: Boolean = false): Mutex {
    val mutex = __kkMutexCreate()
    if (locked) __kkMutexTryLock(mutex)
    return mutex
}

public val Mutex.isLocked: Boolean
    get() = __kkMutexIsLocked(this)

public fun Mutex.holdsLock(owner: Any): Boolean = __kkMutexHoldsLock(this, owner)

public fun Mutex.tryLock(): Boolean = __kkMutexTryLock(this)

public fun Mutex.tryLock(owner: Any?): Boolean = __kkMutexTryLockOwner(this, owner)

public suspend fun <T> Mutex.withLock(action: suspend () -> T): T {
    lock()
    try {
        return action()
    } finally {
        unlock()
    }
}

@KsSymbolName("__kk_semaphore_create")
private external fun __kkSemaphoreCreate(permits: Int): Semaphore

public fun Semaphore(permits: Int): Semaphore = Semaphore(permits, acquiredPermits = 0)

public fun Semaphore(permits: Int, acquiredPermits: Int): Semaphore {
    require(permits > 0) { "Semaphore should have at least 1 permit, but had $permits" }
    require(acquiredPermits >= 0 && acquiredPermits <= permits) {
        "The number of acquired permits should be in 0..$permits"
    }
    val semaphore = __kkSemaphoreCreate(permits)
    repeat(acquiredPermits) { semaphore.tryAcquire() }
    return semaphore
}

public suspend fun <T> Semaphore.withPermit(action: suspend () -> T): T {
    acquire()
    try {
        return action()
    } finally {
        release()
    }
}
