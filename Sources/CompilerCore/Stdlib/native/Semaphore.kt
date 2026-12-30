package kotlinx.coroutines.sync

import kotlin.internal.KsSymbolName

public interface Semaphore {
    @KsSymbolName("kk_semaphore_acquire")
    public suspend fun acquire()

    @KsSymbolName("kk_semaphore_release")
    public fun release()

    public fun tryAcquire(): Boolean

    public val availablePermits: Int
}
