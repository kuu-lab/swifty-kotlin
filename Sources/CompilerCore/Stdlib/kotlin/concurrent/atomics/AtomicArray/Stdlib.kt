/*
 * Copyright 2010-2025 JetBrains s.r.o. and Kotlin Programming Language contributors.
 * Licensed under the Apache License, Version 2.0.
 *
 * Derived from kotlin-stdlib <libraries/stdlib/src/kotlin/concurrent/atomics/AtomicArrays.common.kt>.
 */
@file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)

package kotlin.concurrent.atomics

@ExperimentalAtomicApi
@SinceKotlin("2.1")
public fun <T> AtomicArray(array: Array<T>): AtomicArray<T> {
    val result = __kkAtomicRefArrayNew<T>(array.size)
    for (index in array.indices) {
        result.storeAt(index, array[index])
    }
    return result
}

@ExperimentalAtomicApi
@SinceKotlin("2.1")
public fun <T> AtomicArray<T>.toString(): String = this.toString()
