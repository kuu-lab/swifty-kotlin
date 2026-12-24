package kotlin.collections

@SinceKotlin("1.4")
public inline fun <T, R> Iterable<T>.runningFoldIndexed(initial: R, operation: (index: Int, acc: R, T) -> R): List<R> {
    val estimatedSize = if (this is Collection<*>) this.size else 9
    if (estimatedSize == 0) return listOf(initial)
    val result = ArrayList<R>(estimatedSize + 1)
    result.add(initial)
    var index = 0
    var accumulator = initial
    val iterator = this.iterator()
    while (iterator.hasNext()) {
        val element = iterator.next()
        accumulator = operation(index++, accumulator, element)
        result.add(accumulator)
    }
    return result
}

@SinceKotlin("1.4")
public inline fun <T, R> Iterable<T>.scanIndexed(initial: R, operation: (index: Int, acc: R, T) -> R): List<R> =
    runningFoldIndexed(initial, operation)

@SinceKotlin("1.4")
public inline fun <S, T : S> Iterable<T>.runningReduceIndexed(operation: (index: Int, acc: S, T) -> S): List<S> {
    val iterator = this.iterator()
    if (!iterator.hasNext()) return emptyList()
    var accumulator: S = iterator.next()
    val estimatedSize = if (this is Collection<*>) this.size else 10
    val result = ArrayList<S>(estimatedSize)
    result.add(accumulator)
    var index = 1
    while (iterator.hasNext()) {
        accumulator = operation(index++, accumulator, iterator.next())
        result.add(accumulator)
    }
    return result
}
