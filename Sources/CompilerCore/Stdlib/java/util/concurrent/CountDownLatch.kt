@file:OptIn(kotlinx.atomicfu.locks.ExperimentalThreadBlockingApi::class)

package java.util.concurrent

import kotlinx.atomicfu.locks.ParkingHandle
import kotlinx.atomicfu.locks.SynchronizedObject
import kotlinx.atomicfu.locks.synchronized
import kotlin.concurrent.Volatile

public class CountDownLatch(count: Int) {
    private val guard = SynchronizedObject()
    private val waiters = ArrayList<ParkingHandle>()

    @Volatile
    private var remaining: Int

    init {
        if (count < 0) throw IllegalArgumentException("count < 0")
        remaining = count
    }

    public val count: Long
        get() = remaining.toLong()

    public fun countDown() {
        val release = synchronized(guard) {
            if (remaining == 0) return
            remaining -= 1
            if (remaining != 0) return
            jucDrainWaiters(waiters)
        }
        jucUnparkAll(release)
    }

    public fun await() {
        awaitNanos(-1L)
    }

    public fun await(timeout: Long, unit: TimeUnit): Boolean =
        awaitNanos(unit.toNanos(timeout).coerceAtLeast(0L))

    private fun awaitNanos(nanos: Long): Boolean =
        remaining == 0 || jucAwait(guard, waiters, nanos) { remaining == 0 }

    override fun toString(): String =
        "CountDownLatch[count = $remaining]"
}
