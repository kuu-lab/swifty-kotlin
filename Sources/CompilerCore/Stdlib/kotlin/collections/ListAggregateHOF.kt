package kotlin.collections

public inline fun <T, R> List<T>.fold(initial: R, operation: (R, T) -> R): R {
    var accumulator = initial
    var i = 0
    while (i < size) {
        accumulator = operation(accumulator, this[i])
        i += 1
    }
    return accumulator
}

public inline fun <T, R> List<T>.foldIndexed(initial: R, operation: (Int, R, T) -> R): R {
    var accumulator = initial
    var i = 0
    while (i < size) {
        accumulator = operation(i, accumulator, this[i])
        i += 1
    }
    return accumulator
}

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

public inline fun <T> List<T>.reduceIndexed(operation: (Int, T, T) -> T): T {
    if (size == 0) throw UnsupportedOperationException("Empty collection can't be reduced.")
    var accumulator = this[0]
    var i = 1
    while (i < size) {
        accumulator = operation(i, accumulator, this[i])
        i += 1
    }
    return accumulator
}

public inline fun <T> List<T>.reduceOrNull(operation: (T, T) -> T): T? {
    if (size == 0) return null
    var accumulator = this[0]
    var i = 1
    while (i < size) {
        accumulator = operation(accumulator, this[i])
        i += 1
    }
    return accumulator
}

public inline fun <T> List<T>.reduceIndexedOrNull(operation: (Int, T, T) -> T): T? {
    if (size == 0) return null
    var accumulator = this[0]
    var i = 1
    while (i < size) {
        accumulator = operation(i, accumulator, this[i])
        i += 1
    }
    return accumulator
}

public inline fun <T> List<T>.reduceRight(operation: (T, T) -> T): T {
    val iterator = listIterator(size)
    if (!iterator.hasPrevious()) throw UnsupportedOperationException("Empty list can't be reduced.")
    var accumulator = iterator.previous()
    while (iterator.hasPrevious()) {
        accumulator = operation(iterator.previous(), accumulator)
    }
    return accumulator
}

public inline fun <T> List<T>.reduceRightIndexed(operation: (Int, T, T) -> T): T {
    val iterator = listIterator(size)
    if (!iterator.hasPrevious()) throw UnsupportedOperationException("Empty list can't be reduced.")
    var accumulator = iterator.previous()
    while (iterator.hasPrevious()) {
        val index = iterator.previousIndex()
        accumulator = operation(index, iterator.previous(), accumulator)
    }
    return accumulator
}

public inline fun <T> List<T>.reduceRightOrNull(operation: (T, T) -> T): T? {
    val iterator = listIterator(size)
    if (!iterator.hasPrevious()) return null
    var accumulator = iterator.previous()
    while (iterator.hasPrevious()) {
        accumulator = operation(iterator.previous(), accumulator)
    }
    return accumulator
}

public inline fun <T> List<T>.reduceRightIndexedOrNull(operation: (Int, T, T) -> T): T? {
    val iterator = listIterator(size)
    if (!iterator.hasPrevious()) return null
    var accumulator = iterator.previous()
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

public fun <T> List<T>.sumOf(selector: (T) -> Int): Int {
    var sum = 0
    var i = 0
    while (i < size) { sum += selector(this[i]); i += 1 }
    return sum
}

public fun <T> List<T>.sumOf(selector: (T) -> Long): Long {
    var sum = 0L
    var i = 0
    while (i < size) { sum += selector(this[i]); i += 1 }
    return sum
}

public fun <T> List<T>.sumOf(selector: (T) -> Double): Double {
    var sum = 0.0
    for (element in this) sum += selector(element)
    return sum
}
