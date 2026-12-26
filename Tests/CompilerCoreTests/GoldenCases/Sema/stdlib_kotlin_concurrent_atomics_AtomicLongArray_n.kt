@file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)

package golden.sema

import kotlin.concurrent.atomics.AtomicLongArray
import kotlin.concurrent.atomics.updateAt
import kotlin.concurrent.atomics.updateAndFetchAt

fun atomicLongArrayUpdateAt(
    values: AtomicLongArray,
    index: Int,
    transform: (Long) -> Long
): Unit = values.updateAt(index, transform)

fun atomicLongArrayUpdateAndFetchAt(
    values: AtomicLongArray,
    index: Int,
    transform: (Long) -> Long
): Long = values.updateAndFetchAt(index, transform)
