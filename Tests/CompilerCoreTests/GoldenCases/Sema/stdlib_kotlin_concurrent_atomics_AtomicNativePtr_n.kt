@file:OptIn(
    kotlin.concurrent.atomics.ExperimentalAtomicApi::class,
    kotlinx.cinterop.ExperimentalForeignApi::class
)

package golden.sema

import kotlin.concurrent.atomics.AtomicNativePtr
import kotlin.concurrent.atomics.fetchAndUpdate
import kotlin.concurrent.atomics.update
import kotlin.concurrent.atomics.updateAndFetch
import kotlinx.cinterop.NativePtr

fun atomicNativePtrFetchAndUpdate(
    atomic: AtomicNativePtr,
    transform: (NativePtr) -> NativePtr
): NativePtr = atomic.fetchAndUpdate(transform)

fun atomicNativePtrUpdate(
    atomic: AtomicNativePtr,
    transform: (NativePtr) -> NativePtr
): Unit = atomic.update(transform)

fun atomicNativePtrUpdateAndFetch(
    atomic: AtomicNativePtr,
    transform: (NativePtr) -> NativePtr
): NativePtr = atomic.updateAndFetch(transform)
