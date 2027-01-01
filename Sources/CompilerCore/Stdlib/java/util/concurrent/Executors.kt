@file:OptIn(kotlinx.atomicfu.locks.ExperimentalThreadBlockingApi::class)

package java.util.concurrent

import java.lang.Runnable
import java.lang.threadReportUncaught
import kotlinx.atomicfu.locks.ParkingHandle
import kotlinx.atomicfu.locks.ParkingSupport
import kotlinx.atomicfu.locks.SynchronizedObject
import kotlinx.atomicfu.locks.synchronized
import platform.Foundation.NSThread

public object Executors {
    public fun newSingleThreadExecutor(): ExecutorService = PooledExecutorService(1)

    public fun newFixedThreadPool(nThreads: Int): ExecutorService {
        if (nThreads <= 0) throw IllegalArgumentException("nThreads <= 0")
        return PooledExecutorService(nThreads)
    }

    public fun newCachedThreadPool(): ExecutorService = CachedThreadExecutorService()

    public fun newScheduledThreadPool(corePoolSize: Int): ScheduledExecutorService =
        ScheduledThreadPoolExecutor(corePoolSize)

    public fun <T> callable(task: Runnable, result: T): Callable<T> = Callable {
        task.run()
        result
    }

    public fun callable(task: Runnable): Callable<Any?> = callable(task, null)

    public fun unconfigurableExecutorService(executor: ExecutorService): ExecutorService =
        executor
}

private fun runExecutorTask(task: Runnable) {
    try {
        task.run()
    } catch (exception: Throwable) {
        threadReportUncaught(exception)
    }
}

private abstract class BaseExecutorService : ExecutorService {
    override fun <T> submit(task: Callable<T>): Future<T> {
        val future = FutureTask(task)
        execute(future)
        return future
    }

    override fun submit(task: Runnable): Future<*> {
        val future = FutureTask<Unit>(Callable {
            task.run()
        })
        execute(future)
        return future
    }

    override fun <T> submit(task: Runnable, result: T): Future<T> {
        val future = FutureTask(Callable {
            task.run()
            result
        })
        execute(future)
        return future
    }

    override fun <T> invokeAll(tasks: Collection<Callable<T>>): List<Future<T>> {
        val futures = tasks.map { submit(it) }
        for (future in futures) future.get()
        return futures
    }

    override fun <T> invokeAny(tasks: Collection<Callable<T>>): T {
        if (tasks.isEmpty()) throw IllegalArgumentException("tasks is empty")
        val futures = tasks.map { submit(it) }
        var failure: Throwable? = null
        for (future in futures) {
            try {
                return future.get()
            } catch (thrown: ExecutionException) {
                failure = thrown
            }
        }
        throw ExecutionException(null as String?, failure)
    }
}

private class PooledExecutorService(private val workerCount: Int) : BaseExecutorService() {
    private val guard = SynchronizedObject()
    private val queue = ArrayDeque<Runnable>()
    private val idleWorkers = ArrayList<ParkingHandle>()
    private val terminationWaiters = ArrayList<ParkingHandle>()
    private var shutdown = false
    private var terminated = false
    private var started = false
    private var exitedWorkers = 0

    override fun execute(command: Runnable) {
        val wake = synchronized(guard) {
            if (shutdown) throw RejectedExecutionException("Executor is shutdown")
            queue.addLast(command)
            ensureStartedLocked()
            idleWorkers.removeLastOrNull()
        }
        if (wake != null) ParkingSupport.unpark(wake)
    }

    private fun ensureStartedLocked() {
        if (started) return
        started = true
        var spawned = 0
        while (spawned < workerCount) {
            val thread = NSThread { workerLoop() }
            spawned += 1
            thread.start()
        }
    }

    private fun workerLoop() {
        val handle = ParkingSupport.currentThreadHandle()
        try {
            while (true) {
                var task: Runnable? = null
                guard.lock()
                try {
                    if (queue.isNotEmpty()) {
                        task = queue.removeFirst()
                    } else {
                        if (shutdown) return
                        idleWorkers.add(handle)
                    }
                } finally {
                    guard.unlock()
                }
                if (task != null) {
                    runExecutorTask(task)
                    continue
                }
                jucPark(-1L)
                synchronized(guard) { idleWorkers.remove(handle) }
            }
        } finally {
            workerExited()
        }
    }

    private fun workerExited() {
        val release = synchronized(guard) {
            exitedWorkers += 1
            if (!shutdown || exitedWorkers < workerCount) return
            terminated = true
            jucDrainWaiters(terminationWaiters)
        }
        jucUnparkAll(release)
    }

    override fun shutdown() {
        var termRelease: List<ParkingHandle> = emptyList()
        val wake = synchronized(guard) {
            if (shutdown) return
            shutdown = true
            val idle = jucDrainWaiters(idleWorkers)
            if (!started) {
                terminated = true
                termRelease = jucDrainWaiters(terminationWaiters)
            }
            idle
        }
        jucUnparkAll(wake)
        jucUnparkAll(termRelease)
    }

    override fun shutdownNow(): List<Runnable> {
        val pending = ArrayList<Runnable>()
        val wake = synchronized(guard) {
            shutdown = true
            while (queue.isNotEmpty()) pending.add(queue.removeFirst())
            jucDrainWaiters(idleWorkers)
        }
        jucUnparkAll(wake)
        return pending
    }

    override val isShutdown: Boolean
        get() = synchronized(guard) { shutdown }

    override val isTerminated: Boolean
        get() = synchronized(guard) { terminated }

    override fun awaitTermination(timeout: Long, unit: TimeUnit): Boolean =
        jucAwait(guard, terminationWaiters, unit.toNanos(timeout).coerceAtLeast(0L), includeRegistrationTime = true) { terminated }
}

private class CachedThreadExecutorService : BaseExecutorService() {
    private val guard = SynchronizedObject()
    private val terminationWaiters = ArrayList<ParkingHandle>()
    private var shutdown = false
    private var running = 0

    override fun execute(command: Runnable) {
        synchronized(guard) {
            if (shutdown) throw RejectedExecutionException("Executor is shutdown")
            running += 1
        }
        NSThread {
            try {
                runExecutorTask(command)
            } finally {
                taskFinished()
            }
        }.start()
    }

    private fun taskFinished() {
        val release = synchronized(guard) {
            running -= 1
            if (!shutdown || running > 0) return
            jucDrainWaiters(terminationWaiters)
        }
        jucUnparkAll(release)
    }

    override fun shutdown() {
        val release = synchronized(guard) {
            if (shutdown) return
            shutdown = true
            if (running > 0) return
            jucDrainWaiters(terminationWaiters)
        }
        jucUnparkAll(release)
    }

    override fun shutdownNow(): List<Runnable> {
        shutdown()
        return emptyList()
    }

    override val isShutdown: Boolean
        get() = synchronized(guard) { shutdown }

    override val isTerminated: Boolean
        get() = synchronized(guard) { shutdown && running == 0 }

    override fun awaitTermination(timeout: Long, unit: TimeUnit): Boolean =
        jucAwait(guard, terminationWaiters, unit.toNanos(timeout).coerceAtLeast(0L), includeRegistrationTime = true) { isTerminated }
}
