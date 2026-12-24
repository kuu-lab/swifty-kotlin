/*
 * Copyright 2010-2025 JetBrains s.r.o. and Kotlin Programming Language contributors.
 * Licensed under the Apache License, Version 2.0.
 *
 * Derived from kotlin-native <kotlin-native/runtime/src/main/kotlin/kotlin/concurrent/atomics/Atomics.native.kt>.
 */

@file:OptIn(
    kotlin.concurrent.atomics.ExperimentalAtomicApi::class,
    kotlinx.cinterop.ExperimentalForeignApi::class
)

package kotlin.concurrent.atomics

import kotlinx.cinterop.NativePtr

// Keep explicitly imported historical aliases working; normal calls resolve
// the declared AtomicNativePtr members. The update functions in the adjacent
// source file are ordinary Kotlin extensions, not member aliases.

@ExperimentalAtomicApi
@SinceKotlin("2.1")
public fun AtomicNativePtr.load(): NativePtr = this.load()

@ExperimentalAtomicApi
@SinceKotlin("2.1")
public fun AtomicNativePtr.store(newValue: NativePtr): Unit = this.store(newValue)

@ExperimentalAtomicApi
@SinceKotlin("2.1")
public fun AtomicNativePtr.exchange(newValue: NativePtr): NativePtr = this.exchange(newValue)

@ExperimentalAtomicApi
@SinceKotlin("2.1")
public fun AtomicNativePtr.getAndSet(newValue: NativePtr): NativePtr = this.getAndSet(newValue)

@ExperimentalAtomicApi
@SinceKotlin("2.1")
public fun AtomicNativePtr.compareAndExchange(expectedValue: NativePtr, newValue: NativePtr): NativePtr =
    this.compareAndExchange(expectedValue, newValue)

@ExperimentalAtomicApi
@SinceKotlin("2.1")
public fun AtomicNativePtr.compareAndSet(expectedValue: NativePtr, newValue: NativePtr): Boolean =
    this.compareAndSet(expectedValue, newValue)

@ExperimentalAtomicApi
@SinceKotlin("2.1")
public fun AtomicNativePtr.toString(): String = this.toString()
