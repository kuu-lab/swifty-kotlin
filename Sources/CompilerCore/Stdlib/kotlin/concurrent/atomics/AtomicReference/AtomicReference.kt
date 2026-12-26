/*
 * Copyright 2010-2025 JetBrains s.r.o. and Kotlin Programming Language contributors.
 * Licensed under the Apache License, Version 2.0.
 *
 * Derived from kotlin-stdlib <libraries/stdlib/src/kotlin/concurrent/atomics/Atomics.common.kt>.
 */
@file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)

package kotlin.concurrent.atomics

// Retain explicit-import extension aliases, forwarding to the class-generic
// CAS members in atomics/Stdlib.kt rather than a function-generic extern.
@ExperimentalAtomicApi
@SinceKotlin("2.1")
public fun <T> AtomicReference<T>.compareAndExchange(expectedValue: T, newValue: T): T =
    this.__kkAtomicRefCompareAndExchangeMember(expectedValue, newValue)

@ExperimentalAtomicApi
@SinceKotlin("2.1")
public fun <T> AtomicReference<T>.compareAndSet(expectedValue: T, newValue: T): Boolean =
    this.__kkAtomicRefCompareAndExchangeMember(expectedValue, newValue) === expectedValue

@ExperimentalAtomicApi
@SinceKotlin("2.1")
public fun <T> AtomicReference<T>.fetchAndUpdate(transform: (T) -> T): T {
    while (true) {
        val old = load()
        val newValue = transform(old)
        if (compareAndExchange(old, newValue) === old) return old
    }
}

@ExperimentalAtomicApi
@SinceKotlin("2.1")
public fun <T> AtomicReference<T>.update(transform: (T) -> T): Unit {
    while (true) {
        val old = load()
        val newValue = transform(old)
        if (compareAndExchange(old, newValue) === old) return
    }
}

@ExperimentalAtomicApi
@SinceKotlin("2.1")
public fun <T> AtomicReference<T>.updateAndFetch(transform: (T) -> T): T {
    while (true) {
        val old = load()
        val newValue = transform(old)
        if (compareAndExchange(old, newValue) === old) return newValue
    }
}
