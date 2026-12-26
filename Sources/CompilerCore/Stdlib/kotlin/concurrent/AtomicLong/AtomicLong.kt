/*
 * Copyright 2010-2026 JetBrains s.r.o. and Kotlin Programming Language contributors.
 * Licensed under the Apache License, Version 2.0.
 *
 * Derived from kotlin-stdlib <libraries/stdlib/src/kotlin/concurrent/Atomics.kt>.
 */
package kotlin.concurrent

import kotlin.internal.KsSymbolName

@KsSymbolName("__kk_atomic_long_compareAndExchange")
private external fun AtomicLong.__kkAtomicLongCompareAndExchange(
    expectedValue: Long,
    newValue: Long
): Long

@KsSymbolName("__kk_atomic_long_fetchAndAdd")
private external fun AtomicLong.__kkAtomicLongFetchAndAdd(delta: Long): Long

@KsSymbolName("__kk_atomic_long_load")
private external fun AtomicLong.__kkAtomicLongLoad(): Long

@KsSymbolName("__kk_atomic_long_store")
private external fun AtomicLong.__kkAtomicLongStore(value: Long): Unit

@SinceKotlin("1.9")
public class AtomicLong private constructor() {
    @KsSymbolName("__kk_atomic_long_load")
    public external fun load(): Long

    public fun store(value: Long) {
        __kkAtomicLongStore(value)
    }

    @KsSymbolName("__kk_atomic_long_exchange")
    public external fun exchange(new: Long): Long

    public fun get(): Long = load()

    public fun set(value: Long) {
        store(value)
    }

    public fun getAndSet(newValue: Long): Long = exchange(newValue)

    public fun compareAndExchange(expectedValue: Long, newValue: Long): Long =
        __kkAtomicLongCompareAndExchange(expectedValue, newValue)

    public fun compareAndSet(expectedValue: Long, newValue: Long): Boolean =
        __kkAtomicLongCompareAndExchange(expectedValue, newValue) == expectedValue

    public fun getAndAdd(delta: Long): Long =
        __kkAtomicLongFetchAndAdd(delta)

    public fun fetchAndAdd(delta: Long): Long =
        __kkAtomicLongFetchAndAdd(delta)

    public fun fetchAndIncrement(): Long =
        __kkAtomicLongFetchAndAdd(1L)

    public fun fetchAndDecrement(): Long =
        __kkAtomicLongFetchAndAdd(-1L)

    public fun getAndDecrement(): Long =
        getAndAdd(-1L)

    public fun getAndIncrement(): Long =
        getAndAdd(1L)

    @KsSymbolName("__kk_atomic_long_addAndFetch")
    public external fun addAndFetch(delta: Long): Long

    @KsSymbolName("__kk_atomic_long_incrementAndFetch")
    public external fun incrementAndFetch(): Long

    @KsSymbolName("__kk_atomic_long_decrementAndFetch")
    public external fun decrementAndFetch(): Long

    public override fun toString(): String =
        __kkAtomicLongLoad().toString()

    public fun addAndGet(delta: Long): Long = addAndFetch(delta)

    public fun incrementAndGet(): Long = incrementAndFetch()

    public fun decrementAndGet(): Long = decrementAndFetch()

    public var value: Long
        get() = __kkAtomicLongLoad()
        set(value) {
            __kkAtomicLongStore(value)
        }

    public fun getAndUpdate(transform: (Long) -> Long): Long {
        while (true) {
            val old = __kkAtomicLongLoad()
            val newValue = transform(old)
            if (__kkAtomicLongCompareAndExchange(old, newValue) == old) return old
        }
    }

    public fun updateAndGet(transform: (Long) -> Long): Long {
        while (true) {
            val old = __kkAtomicLongLoad()
            val newValue = transform(old)
            if (__kkAtomicLongCompareAndExchange(old, newValue) == old) return newValue
        }
    }

    public fun fetchAndUpdate(transform: (Long) -> Long): Long {
        while (true) {
            val old = __kkAtomicLongLoad()
            val newValue = transform(old)
            if (__kkAtomicLongCompareAndExchange(old, newValue) == old) return old
        }
    }
}
