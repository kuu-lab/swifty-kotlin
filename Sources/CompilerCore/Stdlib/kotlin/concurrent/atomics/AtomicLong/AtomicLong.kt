/*
 * Copyright 2010-2026 JetBrains s.r.o. and Kotlin Programming Language contributors.
 * Licensed under the Apache License, Version 2.0.
 *
 * Derived from kotlin-stdlib <libraries/stdlib/src/kotlin/concurrent/atomics/Atomics.common.kt>.
 */
@file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)

package kotlin.concurrent.atomics

@ExperimentalAtomicApi
@SinceKotlin("2.1")
public fun AtomicLong.addAndFetch(delta: Long): Long =
    fetchAndAdd(delta) + delta

@ExperimentalAtomicApi
@SinceKotlin("2.1")
public fun AtomicLong.compareAndExchange(expectedValue: Long, newValue: Long): Long =
    this.compareAndExchange(expectedValue, newValue)

@ExperimentalAtomicApi
@SinceKotlin("2.1")
public fun AtomicLong.exchange(newValue: Long): Long =
    this.exchange(newValue)

@ExperimentalAtomicApi
@SinceKotlin("2.1")
public fun AtomicLong.fetchAndAdd(delta: Long): Long =
    this.fetchAndAdd(delta)

@ExperimentalAtomicApi
@SinceKotlin("2.1")
public fun AtomicLong.fetchAndDecrement(): Long =
    fetchAndAdd(-1L)

@ExperimentalAtomicApi
@SinceKotlin("2.1")
public fun AtomicLong.fetchAndIncrement(): Long =
    fetchAndAdd(1L)

@ExperimentalAtomicApi
@SinceKotlin("2.1")
public fun AtomicLong.load(): Long =
    this.load()

@ExperimentalAtomicApi
@SinceKotlin("2.1")
public fun AtomicLong.store(value: Long): Unit {
    this.store(newValue = value)
}

@ExperimentalAtomicApi
@SinceKotlin("2.1")
public fun AtomicLong.toString(): String =
    this.load().toString()
