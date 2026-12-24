@file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)

package golden.sema

import kotlin.concurrent.atomics.AtomicIntArray
import kotlin.concurrent.atomics.updateAt
import kotlin.concurrent.atomics.updateAndFetchAt

fun atomicIntArrayUpdateAt(
    atomic: AtomicIntArray,
    transform: (Int) -> Int
): Unit = atomic.updateAt(0, transform)

fun atomicIntArrayUpdateAndFetchAt(
    atomic: AtomicIntArray,
    transform: (Int) -> Int
): Int = atomic.updateAndFetchAt(0, transform)
