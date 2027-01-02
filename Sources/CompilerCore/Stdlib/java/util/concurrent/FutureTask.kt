@file:OptIn(kotlinx.atomicfu.locks.ExperimentalThreadBlockingApi::class)

package java.util.concurrent

import java.lang.Runnable
import kotlinx.atomicfu.locks.ParkingHandle
import kotlinx.atomicfu.locks.SynchronizedObject
import kotlinx.atomicfu.locks.synchronized
import kotlin.coroutines.cancellation.CancellationException
import kotlin.concurrent.Volatile

public interface RunnableFuture<V> : Runnable, Future<V> {
    public override fun run()
}

public open class FutureTask<V> : RunnableFuture<V> {
    private val callable: Callable<V>
    private val guard = SynchronizedObject()
    private val waiters = ArrayList<ParkingHandle>()

    // 0 = not run, 1 = result, 2 = exception, 3 = cancelled
    @Volatile
    private var state = 0
    private var result: V? = null
    private var failure: Throwable? = null

    public constructor(callable: Callable<V>) {
        this.callable = callable
    }

    public constructor(runnable: Runnable, result: V) {
        this.callable = Callable {
            runnable.run()
            result
        }
    }

    override fun run() {
        synchronized(guard) {
            if (state != 0) return
        }
        try {
            val value = callable.call()
            synchronized(guard) {
                if (state == 0) {
                    result = value
                    state = 1
                }
            }
        } catch (thrown: Throwable) {
            synchronized(guard) {
                if (state == 0) {
                    failure = thrown
                    state = 2
                }
            }
        }
        releaseWaiters()
    }

    override val isDone: Boolean get() = state != 0

    override val isCancelled: Boolean get() = state == 3

    override fun cancel(mayInterruptIfRunning: Boolean): Boolean {
        synchronized(guard) {
            if (state != 0) return false
            state = 3
        }
        releaseWaiters()
        return true
    }

    override fun get(): V = getNanos(-1L)

    override operator fun get(timeout: Long, unit: TimeUnit): V =
        getNanos(unit.toNanos(timeout).coerceAtLeast(0L))

    private fun getNanos(nanos: Long): V {
        if (!waitDone(nanos)) throw TimeoutException()
        when (state) {
            1 -> return unwrapResult()
            2 -> throw ExecutionException(null, failure)
            3 -> throw CancellationException("FutureTask was cancelled")
            else -> throw IllegalStateException("unreachable FutureTask state")
        }
    }

    @Suppress("UNCHECKED_CAST")
    private fun unwrapResult(): V = result as V

    private fun waitDone(nanos: Long): Boolean =
        state != 0 || jucAwait(guard, waiters, nanos) { state != 0 }

    private fun releaseWaiters() {
        val release = synchronized(guard) { jucDrainWaiters(waiters) }
        jucUnparkAll(release)
    }

    override fun toString(): String = when (state) {
        0 -> "FutureTask[Not completed]"
        1 -> "FutureTask[Completed normally]"
        2 -> "FutureTask[Completed exceptionally: $failure]"
        else -> "FutureTask[Cancelled]"
    }
}
