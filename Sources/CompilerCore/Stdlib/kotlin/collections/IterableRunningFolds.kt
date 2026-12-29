package kotlin.collections

public inline fun <T, R> Iterable<T>.scan(initial: R, operation: (acc: R, T) -> R): List<R> {
    return runningFoldIndexed<T, R>(initial) { _, acc, value -> operation(acc, value) }
}

public inline fun <S, T : S> Iterable<T>.runningReduce(operation: (acc: S, T) -> S): List<S> {
    return runningReduceIndexed<S, T> { _, acc, value -> operation(acc, value) }
}

public inline fun <T, R> Iterable<T>.runningFold(initial: R, operation: (acc: R, T) -> R): List<R> =
    scan(initial, operation)
