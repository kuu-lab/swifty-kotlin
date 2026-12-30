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
public fun AtomicBoolean.compareAndExchange(expectedValue: Boolean, newValue: Boolean): Boolean =
    this.compareAndExchange(expectedValue, newValue)

@ExperimentalAtomicApi
@SinceKotlin("2.1")
public fun AtomicBoolean.compareAndSet(expectedValue: Boolean, newValue: Boolean): Boolean =
    compareAndExchange(expectedValue, newValue) == expectedValue

@ExperimentalAtomicApi
@SinceKotlin("2.1")
public fun AtomicBoolean.exchange(newValue: Boolean): Boolean =
    this.exchange(newValue)

@ExperimentalAtomicApi
@SinceKotlin("2.1")
public fun AtomicBoolean.load(): Boolean =
    this.load()

@ExperimentalAtomicApi
@SinceKotlin("2.1")
public fun AtomicBoolean.store(value: Boolean): Unit {
    this.store(newValue = value)
}

@ExperimentalAtomicApi
@SinceKotlin("2.1")
public fun AtomicBoolean.toString(): String =
    this.load().toString()

