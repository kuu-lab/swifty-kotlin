@file:OptIn(kotlinx.atomicfu.locks.ExperimentalThreadBlockingApi::class, kotlin.experimental.ExperimentalNativeApi::class)

package java.util

import java.lang.Runnable
import java.lang.Thread
import java.util.concurrent.TimeUnit
import kotlinx.atomicfu.locks.ParkingHandle
import kotlinx.atomicfu.locks.ParkingSupport
import kotlinx.atomicfu.locks.SynchronizedObject
import kotlinx.atomicfu.locks.synchronized
import kotlin.system.System
import kotlin.native.ref.WeakReference
import kotlin.time.Duration.Companion.milliseconds

private class TimerEntry(val task: TimerTask, var time: Long, val period: Long, val fixedRate: Boolean)

private object TimerNames {
    private val guard = SynchronizedObject()
    private var next = 0

    fun allocate(): String = synchronized(guard) {
        val name = "Timer-${next}"
        next += 1
        name
    }
}

private class TimerState {
    private val guard = SynchronizedObject()
    private val tasks = ArrayList<TimerEntry>()
    private var cancelled = false
    private var workerHandle: ParkingHandle? = null
    private var owner: WeakReference<Timer>? = null

    fun attach(timer: Timer) {
        owner = WeakReference(timer)
    }

    private fun ownerIsGone(): Boolean = owner?.value == null

    public fun schedule(task: TimerTask, delay: Long) = scheduleDelay(task, delay, 0L, false)
    public fun schedule(task: TimerTask, delay: Long, period: Long) {
        if (period <= 0L) throw IllegalArgumentException("period must be positive")
        scheduleDelay(task, delay, period, false)
    }
    public fun schedule(task: TimerTask, time: Date) = scheduleDate(task, time, 0L, false)
    public fun schedule(task: TimerTask, firstTime: Date, period: Long) {
        if (period <= 0L) throw IllegalArgumentException("period must be positive")
        scheduleDate(task, firstTime, period, false)
    }
    public fun scheduleAtFixedRate(task: TimerTask, delay: Long, period: Long) {
        if (period <= 0L) throw IllegalArgumentException("period must be positive")
        scheduleDelay(task, delay, period, true)
    }
    public fun scheduleAtFixedRate(task: TimerTask, firstTime: Date, period: Long) {
        if (period <= 0L) throw IllegalArgumentException("period must be positive")
        scheduleDate(task, firstTime, period, true)
    }
    private fun scheduleDelay(task: TimerTask, delay: Long, period: Long, fixedRate: Boolean) {
        if (delay < 0L) throw IllegalArgumentException("delay must not be negative")
        val now = System.currentTimeMillis()
        if (delay > Long.MAX_VALUE - now) throw IllegalArgumentException("execution time overflow")
        enqueue(task, now + delay, period, fixedRate)
    }
    private fun scheduleDate(task: TimerTask, date: Date, period: Long, fixedRate: Boolean) {
        val time = date.getTime()
        if (time < 0L) throw IllegalArgumentException("negative execution time")
        enqueue(task, time, period, fixedRate)
    }
    private fun enqueue(task: TimerTask, time: Long, period: Long, fixedRate: Boolean) {
        val wake = synchronized(guard) {
            if (cancelled) throw IllegalStateException("Timer is cancelled")
            task.markScheduled()
            tasks.add(TimerEntry(task, time, period, fixedRate))
            workerHandle
        }
        if (wake != null) ParkingSupport.unpark(wake)
    }
    public fun cancel() {
        val wake = synchronized(guard) {
            cancelled = true
            tasks.clear()
            workerHandle
        }
        if (wake != null) ParkingSupport.unpark(wake)
    }
    public fun purge(): Int = synchronized(guard) {
        var count = 0
        var i = tasks.size - 1
        while (i >= 0) {
            if (tasks[i].task.isCancelled) { tasks.removeAt(i); count += 1 }
            i -= 1
        }
        count
    }
    fun runLoop() {
        val handle = ParkingSupport.currentThreadHandle()
        synchronized(guard) { workerHandle = handle }
        while (runOneIteration()) {}
    }

    // Task references must leave the worker's frame after each iteration. A
    // completed task may capture its Timer, so keeping it in this long-lived
    // loop would prevent the weak owner from ever being collected.
    private fun runOneIteration(): Boolean {
        var entry: TimerEntry? = null
        var waitMillis = -1L
        guard.lock()
        try {
            if (cancelled) return false
            var earliest = -1
            var i = 0
            while (i < tasks.size) {
                if (tasks[i].task.isCancelled) { tasks.removeAt(i); continue }
                if (earliest < 0 || tasks[i].time < tasks[earliest].time) earliest = i
                i += 1
            }
            if (earliest >= 0) {
                val candidate = tasks[earliest]
                val now = System.currentTimeMillis()
                if (candidate.time <= now) entry = tasks.removeAt(earliest)
                else waitMillis = candidate.time - now
            } else if (ownerIsGone()) {
                return false
            }
        } finally { guard.unlock() }
        if (entry == null) {
            // Recheck an idle timer's weak owner even if no task wakes it.
            ParkingSupport.park(if (waitMillis < 0L) 100L.milliseconds else waitMillis.milliseconds)
            return true
        }
        val task = entry.task
        val startedAt = System.currentTimeMillis()
        try {
            val scheduledTime = if (entry.period != 0L && !entry.fixedRate) startedAt else entry.time
            if (task.prepareRun(scheduledTime, entry.period != 0L)) task.run()
        } catch (exception: Throwable) {
            cancel()
            throw exception
        }
        if (entry.period != 0L && !task.isCancelled) {
            val previous = if (entry.fixedRate) entry.time else startedAt
            entry.time = if (entry.period > Long.MAX_VALUE - previous) Long.MAX_VALUE else previous + entry.period
            guard.lock()
            try { if (!cancelled && !task.isCancelled) tasks.add(entry) } finally { guard.unlock() }
        }
        return true
    }
}
public class Timer private constructor(name: String?, isDaemon: Boolean, marker: Unit) {
    private val state = TimerState()

    init {
        // The worker must not retain its Timer: the state has an independent lifetime.
        val workerState = state
        workerState.attach(this)
        val worker = Thread(Runnable { workerState.runLoop() }, name ?: TimerNames.allocate())
        worker.isDaemon = isDaemon
        worker.start()
    }

    public constructor() : this(null, false, Unit)
    public constructor(isDaemon: Boolean) : this(null, isDaemon, Unit)
    public constructor(name: String) : this(name, false, Unit)
    public constructor(name: String, isDaemon: Boolean) : this(name, isDaemon, Unit)

    public fun schedule(task: TimerTask, delay: Long) = state.schedule(task, delay)
    public fun schedule(task: TimerTask, delay: Long, period: Long) = state.schedule(task, delay, period)
    public fun schedule(task: TimerTask, time: Date) = state.schedule(task, time)
    public fun schedule(task: TimerTask, firstTime: Date, period: Long) = state.schedule(task, firstTime, period)
    public fun scheduleAtFixedRate(task: TimerTask, delay: Long, period: Long) = state.scheduleAtFixedRate(task, delay, period)
    public fun scheduleAtFixedRate(task: TimerTask, firstTime: Date, period: Long) = state.scheduleAtFixedRate(task, firstTime, period)
    public fun cancel() = state.cancel()
    public fun purge(): Int = state.purge()
}

public abstract class TimerTask : Runnable {
    private val guard = SynchronizedObject()
    private var cancelled = false
    internal val isCancelled: Boolean
        get() = synchronized(guard) { cancelled }
    private var scheduled: Boolean = false
    private var finished: Boolean = false
    private var executionTime: Long = 0L

    public abstract override fun run()

    public fun cancel(): Boolean = synchronized(guard) {
        val wasPending = scheduled && !finished && !cancelled
        cancelled = true
        wasPending
    }

    public fun scheduledExecutionTime(): Long = synchronized(guard) { executionTime }

    internal fun markScheduled() {
        synchronized(guard) {
            if (scheduled || cancelled) throw IllegalStateException("TimerTask is already scheduled or cancelled")
            scheduled = true
        }
    }

    internal fun prepareRun(value: Long, periodic: Boolean): Boolean = synchronized(guard) {
        if (cancelled) {
            false
        } else {
            executionTime = value
            if (!periodic) finished = true
            true
        }
    }
}
