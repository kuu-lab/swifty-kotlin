package kotlin.collections

public inline fun <T, R> List<T>.fold(initial: R, operation: (R, T) -> R): R =
    (this as Iterable<T>).fold(initial, operation)

public inline fun <T, R> List<T>.foldIndexed(initial: R, operation: (Int, R, T) -> R): R =
    (this as Iterable<T>).foldIndexed(initial, operation)

public inline fun <T, R> List<T>.foldRight(initial: R, operation: (T, R) -> R): R {
    var accumulator = initial
    if (!isEmpty()) {
        val iterator = listIterator(size)
        while (iterator.hasPrevious()) {
            accumulator = operation(iterator.previous(), accumulator)
        }
    }
    return accumulator
}

public inline fun <T, R> List<T>.foldRightIndexed(initial: R, operation: (Int, T, R) -> R): R {
    var accumulator = initial
    if (!isEmpty()) {
        val iterator = listIterator(size)
        while (iterator.hasPrevious()) {
            val index = iterator.previousIndex()
            accumulator = operation(index, iterator.previous(), accumulator)
        }
    }
    return accumulator
}

public inline fun <T> List<T>.reduceIndexed(operation: (Int, T, T) -> T): T =
    (this as Iterable<T>).reduceIndexed(operation)

public inline fun <T> List<T>.reduceOrNull(operation: (T, T) -> T): T? =
    (this as Iterable<T>).reduceOrNull(operation)

public inline fun <T> List<T>.reduceIndexedOrNull(operation: (Int, T, T) -> T): T? =
    (this as Iterable<T>).reduceIndexedOrNull(operation)

public inline fun <S, T : S> List<T>.reduceRight(operation: (T, S) -> S): S {
    val iterator = listIterator(size)
    if (!iterator.hasPrevious()) throw UnsupportedOperationException("Empty list can't be reduced.")
    var accumulator: S = iterator.previous()
    while (iterator.hasPrevious()) {
        accumulator = operation(iterator.previous(), accumulator)
    }
    return accumulator
}

public inline fun <S, T : S> List<T>.reduceRightIndexed(operation: (Int, T, S) -> S): S {
    val iterator = listIterator(size)
    if (!iterator.hasPrevious()) throw UnsupportedOperationException("Empty list can't be reduced.")
    var accumulator: S = iterator.previous()
    while (iterator.hasPrevious()) {
        val index = iterator.previousIndex()
        accumulator = operation(index, iterator.previous(), accumulator)
    }
    return accumulator
}

public inline fun <S, T : S> List<T>.reduceRightOrNull(operation: (T, S) -> S): S? {
    val iterator = listIterator(size)
    if (!iterator.hasPrevious()) return null
    var accumulator: S = iterator.previous()
    while (iterator.hasPrevious()) {
        accumulator = operation(iterator.previous(), accumulator)
    }
    return accumulator
}

public inline fun <S, T : S> List<T>.reduceRightIndexedOrNull(operation: (Int, T, S) -> S): S? {
    val iterator = listIterator(size)
    if (!iterator.hasPrevious()) return null
    var accumulator: S = iterator.previous()
    while (iterator.hasPrevious()) {
        val index = iterator.previousIndex()
        accumulator = operation(index, iterator.previous(), accumulator)
    }
    return accumulator
}

public inline fun <T, R> List<T>.scan(initial: R, operation: (R, T) -> R): List<R> =
    (this as Iterable<T>).scan(initial, operation)

public inline fun <T, R> List<T>.scanIndexed(initial: R, operation: (Int, R, T) -> R): List<R> =
    (this as Iterable<T>).scanIndexed(initial, operation)

public inline fun <T, R> List<T>.runningFold(initial: R, operation: (R, T) -> R): List<R> =
    (this as Iterable<T>).runningFold(initial, operation)

public inline fun <T, R> List<T>.runningFoldIndexed(initial: R, operation: (Int, R, T) -> R): List<R> =
    (this as Iterable<T>).runningFoldIndexed(initial, operation)

public inline fun <S, T : S> List<T>.runningReduce(operation: (S, T) -> S): List<S> =
    (this as Iterable<T>).runningReduce(operation)

public inline fun <S, T : S> List<T>.runningReduceIndexed(operation: (Int, S, T) -> S): List<S> =
    (this as Iterable<T>).runningReduceIndexed(operation)

public inline fun <T> List<T>.sumOf(selector: (T) -> Int): Int {
    var sum = 0
    for (element in this) sum += selector(element)
    return sum
}

public inline fun <T> List<T>.sumOf(selector: (T) -> Long): Long {
    var sum = 0L
    for (element in this) sum += selector(element)
    return sum
}

public inline fun <T> List<T>.sumOf(selector: (T) -> Double): Double {
    var sum = 0.0
    for (element in this) sum += selector(element)
    return sum
}
