package kotlin.collections

public inline fun <S, T : S> Iterable<T>.reduceIndexed(operation: (index: Int, acc: S, T) -> S): S {
    val iterator = iterator()
    if (!iterator.hasNext()) throw UnsupportedOperationException("Empty collection can't be reduced.")
    var accumulator: S = iterator.next()
    var index = 1
    while (iterator.hasNext()) {
        val current = index
        index += 1
        if (current < 0) throw ArithmeticException("Index overflow has happened.")
        accumulator = operation(current, accumulator, iterator.next())
    }
    return accumulator
}

public inline fun <S, T : S> Iterable<T>.reduceIndexedOrNull(operation: (index: Int, acc: S, T) -> S): S? {
    val iterator = iterator()
    if (!iterator.hasNext()) return null
    var accumulator: S = iterator.next()
    var index = 1
    while (iterator.hasNext()) {
        val current = index
        index += 1
        if (current < 0) throw ArithmeticException("Index overflow has happened.")
        accumulator = operation(current, accumulator, iterator.next())
    }
    return accumulator
}
