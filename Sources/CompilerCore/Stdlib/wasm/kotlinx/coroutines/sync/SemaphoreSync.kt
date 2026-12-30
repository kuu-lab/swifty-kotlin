package kotlinx.coroutines.sync

import kotlin.internal.KsSymbolName

@KsSymbolName("__kk_semaphore_availablePermits")
internal external fun __kkSemaphoreAvailablePermits(semaphore: Semaphore): Int

@KsSymbolName("__kk_semaphore_tryAcquire")
internal external fun __kkSemaphoreTryAcquire(semaphore: Semaphore): Boolean

public val Semaphore.availablePermits: Int
    get() = __kkSemaphoreAvailablePermits(this)

public fun Semaphore.tryAcquire(): Boolean = __kkSemaphoreTryAcquire(this)
