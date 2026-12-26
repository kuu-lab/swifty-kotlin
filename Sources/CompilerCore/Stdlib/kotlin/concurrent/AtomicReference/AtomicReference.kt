/*
 * Copyright 2010-2026 JetBrains s.r.o. and Kotlin Programming Language contributors.
 * Licensed under the Apache License, Version 2.0.
 *
 * Derived from kotlin-stdlib <libraries/stdlib/src/kotlin/concurrent/Atomics.kt>.
 */
package kotlin.concurrent

import kotlin.internal.KsSymbolName

// The reference atomic value remains owned by the shared runtime atomic box.
// Keep load/store/exchange and their aliases as class-generic runtime-linked
// members. Function-generic extern returns would mis-decode stored null for
// nullable value types such as Int? (see atomics/AtomicReference.kt).
@KsSymbolName("__kk_atomic_ref_compareAndExchange")
private external fun <T> AtomicReference<T>.__kkAtomicRefCompareAndExchange(
    expectedValue: T,
    newValue: T
): T

@SinceKotlin("1.9")
public class AtomicReference<T> {
    @KsSymbolName("kk_atomic_ref_create")
    public constructor(value: T)

    @KsSymbolName("__kk_atomic_ref_load")
    public external fun load(): T

    @KsSymbolName("__kk_atomic_ref_store")
    public external fun store(value: T): Unit

    @KsSymbolName("__kk_atomic_ref_exchange")
    public external fun exchange(new: T): T

    @KsSymbolName("__kk_atomic_ref_load")
    public external fun get(): T

    @KsSymbolName("__kk_atomic_ref_store")
    public external fun set(value: T): Unit

    public fun compareAndExchange(expectedValue: T, newValue: T): T =
        __kkAtomicRefCompareAndExchange(expectedValue, newValue)

    public fun compareAndSet(expectedValue: T, newValue: T): Boolean =
        compareAndExchange(expectedValue, newValue) === expectedValue

    public fun getAndSet(newValue: T): T =
        exchange(newValue)

    public override fun toString(): String =
        load().toString()

    public fun getAndUpdate(transform: (T) -> T): T {
        while (true) {
            val old = load()
            val newValue = transform(old)
            if (compareAndExchange(old, newValue) === old) return old
        }
    }

    public fun updateAndGet(transform: (T) -> T): T {
        while (true) {
            val old = load()
            val newValue = transform(old)
            if (compareAndExchange(old, newValue) === old) return newValue
        }
    }

    public fun fetchAndUpdate(transform: (T) -> T): T {
        while (true) {
            val old = load()
            val newValue = transform(old)
            if (compareAndExchange(old, newValue) === old) return old
        }
    }

    public fun updateAndFetch(transform: (T) -> T): T {
        while (true) {
            val old = load()
            val newValue = transform(old)
            if (compareAndExchange(old, newValue) === old) return newValue
        }
    }

    public var value: T
        get() = load()
        set(value) {
            store(value)
        }
}
