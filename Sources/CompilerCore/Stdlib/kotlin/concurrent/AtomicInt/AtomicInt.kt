/*
 * Copyright 2010-2026 JetBrains s.r.o. and Kotlin Programming Language contributors.
 * Licensed under the Apache License, Version 2.0.
 *
 * Derived from kotlin-stdlib <libraries/stdlib/src/kotlin/concurrent/Atomics.kt>.
 */
package kotlin.concurrent

import kotlin.internal.KsSymbolName

@KsSymbolName("__kk_atomic_int_compareAndExchange")
private external fun AtomicInt.__kkAtomicIntCompareAndExchange(
    expectedValue: Int,
    newValue: Int
): Int

@KsSymbolName("__kk_atomic_int_fetchAndAdd")
private external fun AtomicInt.__kkAtomicIntFetchAndAdd(delta: Int): Int

@KsSymbolName("__kk_atomic_int_load")
private external fun AtomicInt.__kkAtomicIntLoad(): Int

@KsSymbolName("__kk_atomic_int_store")
private external fun AtomicInt.__kkAtomicIntStore(value: Int): Unit

@SinceKotlin("1.9")
public class AtomicInt private constructor() {
    public fun compareAndExchange(expectedValue: Int, newValue: Int): Int =
        __kkAtomicIntCompareAndExchange(expectedValue, newValue)

    public fun getAndAdd(delta: Int): Int =
        __kkAtomicIntFetchAndAdd(delta)

    public fun getAndDecrement(): Int =
        getAndAdd(-1)

    public fun getAndIncrement(): Int =
        getAndAdd(1)

    public override fun toString(): String =
        __kkAtomicIntLoad().toString()

    public var value: Int
        get() = __kkAtomicIntLoad()
        set(value) {
            __kkAtomicIntStore(value)
        }

    public fun getAndUpdate(transform: (Int) -> Int): Int {
        while (true) {
            val old = __kkAtomicIntLoad()
            val newValue = transform(old)
            if (__kkAtomicIntCompareAndExchange(old, newValue) == old) return old
        }
    }

    public fun updateAndGet(transform: (Int) -> Int): Int {
        while (true) {
            val old = __kkAtomicIntLoad()
            val newValue = transform(old)
            if (__kkAtomicIntCompareAndExchange(old, newValue) == old) return newValue
        }
    }

    public fun fetchAndUpdate(transform: (Int) -> Int): Int {
        while (true) {
            val old = __kkAtomicIntLoad()
            val newValue = transform(old)
            if (__kkAtomicIntCompareAndExchange(old, newValue) == old) return old
        }
    }
}
