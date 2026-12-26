package kotlinx.coroutines.sync

import kotlin.internal.KsSymbolName

public interface Mutex {
    @KsSymbolName("kk_mutex_lock")
    public suspend fun lock()

    @KsSymbolName("__kk_mutex_lock_owner")
    public suspend fun lock(owner: Any?)

    @KsSymbolName("kk_mutex_unlock")
    public fun unlock()

    @KsSymbolName("__kk_mutex_unlock_owner")
    public fun unlock(owner: Any?)
}
