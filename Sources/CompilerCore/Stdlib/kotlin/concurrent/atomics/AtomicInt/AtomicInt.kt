/*
 * Copyright 2010-2025 JetBrains s.r.o. and Kotlin Programming Language contributors.
 * Licensed under the Apache License, Version 2.0.
 *
 * Derived from kotlin-stdlib <libraries/stdlib/src/kotlin/concurrent/atomics/Atomics.common.kt>.
 */
@file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)

package kotlin.concurrent.atomics

@ExperimentalAtomicApi
@SinceKotlin("2.1")
public fun AtomicInt.addAndFetch(delta: Int): Int =
    fetchAndAdd(delta) + delta

@ExperimentalAtomicApi
@SinceKotlin("2.1")
public fun AtomicInt.compareAndExchange(expectedValue: Int, newValue: Int): Int =
    this.compareAndExchange(expectedValue, newValue)

@ExperimentalAtomicApi
@SinceKotlin("2.1")
public fun AtomicInt.exchange(newValue: Int): Int =
    this.exchange(newValue)

@ExperimentalAtomicApi
@SinceKotlin("2.1")
public fun AtomicInt.fetchAndAdd(delta: Int): Int =
    this.fetchAndAdd(delta)

@ExperimentalAtomicApi
@SinceKotlin("2.1")
public fun AtomicInt.fetchAndDecrement(): Int =
    fetchAndAdd(-1)

@ExperimentalAtomicApi
@SinceKotlin("2.1")
public fun AtomicInt.fetchAndIncrement(): Int =
    fetchAndAdd(1)

@ExperimentalAtomicApi
@SinceKotlin("2.1")
public fun AtomicInt.load(): Int =
    this.load()

@ExperimentalAtomicApi
@SinceKotlin("2.1")
public fun AtomicInt.store(newValue: Int): Unit {
    this.store(newValue = newValue)
}

@ExperimentalAtomicApi
@SinceKotlin("2.1")
public fun AtomicInt.toString(): String =
    this.load().toString()

@ExperimentalAtomicApi
@SinceKotlin("2.1")
public operator fun AtomicInt.plusAssign(delta: Int): Unit {
    addAndFetch(delta)
}

@ExperimentalAtomicApi
@SinceKotlin("2.1")
public operator fun AtomicInt.minusAssign(delta: Int): Unit {
    addAndFetch(-delta)
}

@ExperimentalAtomicApi
@SinceKotlin("2.1")
public fun AtomicInt.incrementAndFetch(): Int =
    addAndFetch(1)

@ExperimentalAtomicApi
@SinceKotlin("2.1")
public fun AtomicInt.decrementAndFetch(): Int =
    addAndFetch(-1)

@ExperimentalAtomicApi
@SinceKotlin("2.2")
public inline fun AtomicInt.update(transform: (Int) -> Int): Unit {
    while (true) {
        val old = load()
        val newValue = transform(old)
        if (compareAndSet(old, newValue)) return
    }
}

@ExperimentalAtomicApi
@SinceKotlin("2.2")
public inline fun AtomicInt.updateAndFetch(transform: (Int) -> Int): Int {
    while (true) {
        val old = load()
        val newValue = transform(old)
        if (compareAndSet(old, newValue)) return newValue
    }
}

@ExperimentalAtomicApi
@SinceKotlin("2.1")
public inline fun AtomicInt.fetchAndUpdate(transform: (Int) -> Int): Int {
    while (true) {
        val old = load()
        val newValue = transform(old)
        if (compareAndSet(old, newValue)) return old
    }
}
