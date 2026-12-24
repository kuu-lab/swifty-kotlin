package kotlin.collections

import kotlin.sequences.runningFold as sequenceRunningFold
import kotlin.sequences.runningFoldIndexed as sequenceRunningFoldIndexed

// Preserve explicit imports from the old package. Default imports use the
// canonical kotlin.sequences declarations.
@kotlin.internal.LowPriorityInOverloadResolution
public fun <T, R> Sequence<T>.scan(initial: R, operation: (R, T) -> R): Sequence<R> =
    this.sequenceRunningFold(initial, operation)

@kotlin.internal.LowPriorityInOverloadResolution
public fun <T, R> Sequence<T>.scanIndexed(initial: R, operation: (Int, R, T) -> R): Sequence<R> =
    this.sequenceRunningFoldIndexed(initial, operation)

@kotlin.internal.LowPriorityInOverloadResolution
public fun <T, R> Sequence<T>.runningFold(initial: R, operation: (R, T) -> R): Sequence<R> =
    this.sequenceRunningFold(initial, operation)

@kotlin.internal.LowPriorityInOverloadResolution
public fun <T, R> Sequence<T>.runningFoldIndexed(initial: R, operation: (Int, R, T) -> R): Sequence<R> =
    this.sequenceRunningFoldIndexed(initial, operation)
