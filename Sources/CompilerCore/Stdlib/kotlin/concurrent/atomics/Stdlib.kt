/*
 * Copyright 2010-2025 JetBrains s.r.o. and Kotlin Programming Language contributors.
 * Licensed under the Apache License, Version 2.0.
 *
 * Derived from kotlin-stdlib <libraries/stdlib/src/kotlin/concurrent/atomics/Atomics.common.kt>
 * and <libraries/stdlib/src/kotlin/concurrent/atomics/AtomicArrays.common.kt>.
 */
@file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)

package kotlin.concurrent.atomics

import kotlin.internal.KsSymbolName

@SinceKotlin("2.1")
@kotlin.concurrent.atomics.ExperimentalAtomicApi
public class AtomicBoolean private constructor() {
    @ExperimentalAtomicApi
    @SinceKotlin("2.1")
    @KsSymbolName("__kk_atomic_bool_load")
    public external fun load(): Boolean

    @ExperimentalAtomicApi
    @SinceKotlin("2.1")
    @KsSymbolName("__kk_atomic_bool_exchange")
    public external fun exchange(newValue: Boolean): Boolean

    @ExperimentalAtomicApi
    @SinceKotlin("2.1")
    @KsSymbolName("__kk_atomic_bool_compareAndExchange")
    public external fun compareAndExchange(expectedValue: Boolean, newValue: Boolean): Boolean

    @ExperimentalAtomicApi
    @SinceKotlin("2.1")
    public fun compareAndSet(expectedValue: Boolean, newValue: Boolean): Boolean =
        this.compareAndExchange(expectedValue, newValue) == expectedValue

    @ExperimentalAtomicApi
    @SinceKotlin("2.1")
    public fun store(newValue: Boolean): Unit {
        __kkAtomicBooleanStoreMember(this, newValue)
    }

    public override fun toString(): String = this.load().toString()
}

// The native store ABI returns an Int; the Kotlin member API returns Unit.
@KsSymbolName("__kk_atomic_bool_store")
private external fun __kkAtomicBooleanStoreMember(receiver: AtomicBoolean, newValue: Boolean): Int

@SinceKotlin("2.1")
@kotlin.concurrent.atomics.ExperimentalAtomicApi
public class AtomicInt private constructor() {
    @ExperimentalAtomicApi
    @SinceKotlin("2.1")
    @KsSymbolName("__kk_atomic_int_load")
    public external fun load(): Int

    @ExperimentalAtomicApi
    @SinceKotlin("2.1")
    public fun store(newValue: Int): Unit {
        __kkAtomicIntStoreMember(this, newValue)
    }

    @ExperimentalAtomicApi
    @SinceKotlin("2.1")
    @KsSymbolName("__kk_atomic_int_exchange")
    public external fun exchange(newValue: Int): Int

    @ExperimentalAtomicApi
    @SinceKotlin("2.1")
    @KsSymbolName("kk_atomic_int_compareAndSet")
    public external fun compareAndSet(expectedValue: Int, newValue: Int): Boolean

    @ExperimentalAtomicApi
    @SinceKotlin("2.1")
    @KsSymbolName("__kk_atomic_int_compareAndExchange")
    public external fun compareAndExchange(expectedValue: Int, newValue: Int): Int

    @ExperimentalAtomicApi
    @SinceKotlin("2.1")
    @KsSymbolName("__kk_atomic_int_fetchAndAdd")
    public external fun fetchAndAdd(delta: Int): Int

    @ExperimentalAtomicApi
    @SinceKotlin("2.1")
    public fun addAndFetch(delta: Int): Int = this.fetchAndAdd(delta) + delta

    public override fun toString(): String = this.load().toString()
}

// The native store ABI returns an Int; the Kotlin member API returns Unit.
@KsSymbolName("__kk_atomic_int_store")
private external fun __kkAtomicIntStoreMember(receiver: AtomicInt, newValue: Int): Int

@SinceKotlin("2.1")
@kotlin.concurrent.atomics.ExperimentalAtomicApi
public class AtomicLong private constructor() {
    @ExperimentalAtomicApi
    @SinceKotlin("2.1")
    @KsSymbolName("__kk_atomic_long_load")
    public external fun load(): Long

    @ExperimentalAtomicApi
    @SinceKotlin("2.1")
    @KsSymbolName("__kk_atomic_long_exchange")
    public external fun exchange(newValue: Long): Long

    @ExperimentalAtomicApi
    @SinceKotlin("2.1")
    @KsSymbolName("__kk_atomic_long_compareAndExchange")
    public external fun compareAndExchange(expectedValue: Long, newValue: Long): Long

    @ExperimentalAtomicApi
    @SinceKotlin("2.1")
    @KsSymbolName("__kk_atomic_long_fetchAndAdd")
    public external fun fetchAndAdd(delta: Long): Long

    @ExperimentalAtomicApi
    @SinceKotlin("2.1")
    public fun addAndFetch(delta: Long): Long = this.fetchAndAdd(delta) + delta

    @ExperimentalAtomicApi
    @SinceKotlin("2.1")
    public fun compareAndSet(expectedValue: Long, newValue: Long): Boolean =
        this.compareAndExchange(expectedValue, newValue) == expectedValue

    @ExperimentalAtomicApi
    @SinceKotlin("2.1")
    public fun store(newValue: Long): Unit {
        __kkAtomicLongStoreMember(this, newValue)
    }
}

// The native store ABI returns an Int; the Kotlin member API returns Unit.
@KsSymbolName("__kk_atomic_long_store")
private external fun __kkAtomicLongStoreMember(receiver: AtomicLong, newValue: Long): Int

@SinceKotlin("2.1")
@kotlin.concurrent.atomics.ExperimentalAtomicApi
public class AtomicReference<T> private constructor() {
    @KsSymbolName("__kk_atomic_ref_compareAndExchange")
    internal external fun __kkAtomicRefCompareAndExchangeMember(expectedValue: T, newValue: T): T

    @ExperimentalAtomicApi
    @SinceKotlin("2.1")
    public fun compareAndExchange(expectedValue: T, newValue: T): T =
        __kkAtomicRefCompareAndExchangeMember(expectedValue, newValue)

    @ExperimentalAtomicApi
    @SinceKotlin("2.1")
    public fun compareAndSet(expectedValue: T, newValue: T): Boolean =
        __kkAtomicRefCompareAndExchangeMember(expectedValue, newValue) === expectedValue

    @ExperimentalAtomicApi
    @SinceKotlin("2.1")
    @KsSymbolName("__kk_atomic_ref_load")
    public external fun load(): T

    @ExperimentalAtomicApi
    @SinceKotlin("2.1")
    @KsSymbolName("__kk_atomic_ref_store")
    public external fun store(newValue: T): Unit

    @ExperimentalAtomicApi
    @SinceKotlin("2.1")
    @KsSymbolName("__kk_atomic_ref_exchange")
    public external fun exchange(newValue: T): T
}

@kotlin.concurrent.atomics.ExperimentalAtomicApi
@SinceKotlin("2.1")
@KsSymbolName("kk_atomic_ref_array_new")
public external fun <T> atomicArrayOfNulls(size: Int): AtomicArray<T?>

// The runtime box is the same for `AtomicArray<T>` and `AtomicArray<T?>`;
// `is`/`as` cannot retype it, so the factory allocates with the erased
// element type directly instead of casting `atomicArrayOfNulls`' result.
@kotlin.concurrent.atomics.ExperimentalAtomicApi
@KsSymbolName("kk_atomic_ref_array_new")
@PublishedApi
internal external fun <T> __kkAtomicRefArrayNew(size: Int): AtomicArray<T>

@kotlin.concurrent.atomics.ExperimentalAtomicApi
@SinceKotlin("2.1")
public inline fun <reified T> AtomicArray(size: Int, init: (Int) -> T): AtomicArray<T> {
    val array = __kkAtomicRefArrayNew<T>(size)
    for (index in 0 until size) {
        array.storeAt(index, init(index))
    }
    return array
}
