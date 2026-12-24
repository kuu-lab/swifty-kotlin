package kotlin.collections

import kotlin.sequences.runningReduce as sequenceRunningReduce
import kotlin.sequences.runningReduceIndexed as sequenceRunningReduceIndexed

// Preserve explicit imports from the old package without competing with the
// ordinary Kotlin default-imported declarations.
@kotlin.internal.LowPriorityInOverloadResolution
public fun <S, T : S> Sequence<T>.runningReduce(operation: (S, T) -> S): Sequence<S> =
    this.sequenceRunningReduce<S, T>(operation)

@kotlin.internal.LowPriorityInOverloadResolution
public fun <S, T : S> Sequence<T>.runningReduceIndexed(operation: (Int, S, T) -> S): Sequence<S> =
    this.sequenceRunningReduceIndexed<S, T>(operation)
