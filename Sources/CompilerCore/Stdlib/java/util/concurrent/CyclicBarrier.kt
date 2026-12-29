@file:OptIn(kotlinx.atomicfu.locks.ExperimentalThreadBlockingApi::class)

package java.util.concurrent

import java.lang.Runnable
import kotlinx.atomicfu.locks.ParkingHandle
import kotlinx.atomicfu.locks.ParkingSupport
import kotlinx.atomicfu.locks.SynchronizedObject

public class CyclicBarrier(
    public val parties: Int,
    private val barrierAction: Runnable?
) {
    private class Generation {
        var broken: Boolean = false
    }

    private val guard = SynchronizedObject()
    private val waiters = ArrayList<ParkingHandle>()
    private var generation = Generation()

    private var remaining: Int = parties

    public constructor(parties: Int) : this(parties, null)

    init {
        if (parties <= 0) throw IllegalArgumentException("parties <= 0")
    }

    public val numberWaiting: Int
        get() {
            guard.lock()
            try {
                return waiters.size
            } finally {
                guard.unlock()
            }
        }

    public val isBroken: Boolean
        get() {
            guard.lock()
            try {
                return generation.broken
            } finally {
                guard.unlock()
            }
        }

    public fun await(): Int = awaitNanos(-1L)

    public fun await(timeout: Long, unit: TimeUnit): Int =
        awaitNanos(unit.toNanos(timeout))

    public fun reset() {
        guard.lock()
        try {
            breakBarrier()
            generation = Generation()
        } finally {
            guard.unlock()
        }
    }

    private fun breakBarrier() {
        generation.broken = true
        releaseWaiters()
    }

    private fun releaseWaiters() {
        remaining = parties
        jucUnparkAll(waiters)
        waiters.clear()
    }

    private fun awaitNanos(nanos: Long): Int {
        val deadline = jucDeadlineNanos(nanos)
        val handle = ParkingSupport.currentThreadHandle()
        val myGeneration: Generation
        val index: Int
        guard.lock()
        try {
            myGeneration = generation
            if (myGeneration.broken) throw BrokenBarrierException()
            remaining -= 1
            index = remaining
            if (index == 0) {
                // The barrier action runs on the last-arriving thread before the
                // generation is released, matching JVM ordering.
                try {
                    barrierAction?.run()
                } catch (thrown: Throwable) {
                    breakBarrier()
                    throw thrown
                }
                releaseWaiters()
                generation = Generation()
                return 0
            }
            waiters.add(handle)
        } finally {
            guard.unlock()
        }
        try {
            while (true) {
                val left: Long
                guard.lock()
                try {
                    if (myGeneration.broken) throw BrokenBarrierException()
                    if (myGeneration !== generation) return index
                    left = jucNanosLeft(deadline)
                    if (left <= 0L) {
                        breakBarrier()
                        throw TimeoutException()
                    }
                } finally {
                    guard.unlock()
                }
                jucPark(if (deadline < 0L) -1L else left)
            }
        } finally {
            guard.lock()
            try {
                waiters.remove(handle)
            } finally {
                guard.unlock()
            }
        }
    }
}
