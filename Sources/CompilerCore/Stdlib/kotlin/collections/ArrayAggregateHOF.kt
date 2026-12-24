package kotlin.collections

import kotlin.experimental.ExperimentalTypeInference

// The empty-receiver message is "Empty array can't be reduced." (verified
// against kotlinc), distinct from the List/Iterable wording.

public fun <T, R> Array<out T>.fold(initial: R, operation: (R, T) -> R): R {
    var acc = initial
    var i = 0
    val sz = this.size
    while (i < sz) {
        acc = operation(acc, this[i])
        i++
    }
    return acc
}

public fun <T, R> Array<out T>.foldIndexed(initial: R, operation: (Int, R, T) -> R): R {
    var acc = initial
    var i = 0
    val sz = this.size
    while (i < sz) {
        acc = operation(i, acc, this[i])
        i++
    }
    return acc
}

public inline fun <S, T : S> Array<out T>.reduce(operation: (S, T) -> S): S {
    if (this.size == 0) throw UnsupportedOperationException("Empty array can't be reduced.")
    var acc: S = this[0]
    var i = 1
    val sz = this.size
    while (i < sz) {
        acc = operation(acc, this[i])
        i++
    }
    return acc
}

public inline fun <S, T : S> Array<out T>.reduceIndexed(operation: (Int, S, T) -> S): S {
    if (this.size == 0) throw UnsupportedOperationException("Empty array can't be reduced.")
    var acc: S = this[0]
    var i = 1
    val sz = this.size
    while (i < sz) {
        acc = operation(i, acc, this[i])
        i++
    }
    return acc
}

public inline fun <S, T : S> Array<out T>.reduceOrNull(operation: (S, T) -> S): S? {
    if (this.size == 0) return null
    var acc: S = this[0]
    var i = 1
    val sz = this.size
    while (i < sz) {
        acc = operation(acc, this[i])
        i++
    }
    return acc
}

public inline fun <S, T : S> Array<out T>.reduceIndexedOrNull(operation: (Int, S, T) -> S): S? {
    if (this.size == 0) return null
    var acc: S = this[0]
    var i = 1
    val sz = this.size
    while (i < sz) {
        acc = operation(i, acc, this[i])
        i++
    }
    return acc
}

@SinceKotlin("1.4")
@OptIn(ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
public inline fun <T> Array<out T>.sumOf(selector: (T) -> Double): Double {
    var sum = 0.0
    for (element in this) sum += selector(element)
    return sum
}

@SinceKotlin("1.4")
public inline fun <T> Array<out T>.sumOf(selector: (T) -> Int): Int {
    var sum = 0
    for (element in this) sum += selector(element)
    return sum
}

@SinceKotlin("1.4")
@OptIn(ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
public inline fun <T> Array<out T>.sumOf(selector: (T) -> Long): Long {
    var sum = 0L
    for (element in this) sum += selector(element)
    return sum
}

@SinceKotlin("1.5")
public inline fun <T> Array<out T>.sumOf(selector: (T) -> UInt): UInt {
    var sum = 0u
    for (element in this) sum += selector(element)
    return sum
}

@SinceKotlin("1.5")
@OptIn(ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
public inline fun <T> Array<out T>.sumOf(selector: (T) -> ULong): ULong {
    var sum = 0uL
    for (element in this) sum += selector(element)
    return sum
}

@Deprecated("Use sumOf instead.", ReplaceWith("sumOf(selector)"))
public inline fun <T> Array<out T>.sumBy(selector: (T) -> Int): Int {
    var sum = 0
    for (element in this) sum += selector(element)
    return sum
}

@Deprecated("Use sumOf instead.", ReplaceWith("sumOf(selector)"))
public inline fun <T> Array<out T>.sumByDouble(selector: (T) -> Double): Double {
    var sum = 0.0
    for (element in this) sum += selector(element)
    return sum
}

public fun Array<out Byte>.sum(): Int = asIterable().sum()

public fun Array<out Byte>.average(): Double = asIterable().average()

public fun Array<out Short>.sum(): Int = asIterable().sum()

public fun Array<out Short>.average(): Double = asIterable().average()

public fun Array<out Int>.sum(): Int = asIterable().sum()

public fun Array<out Int>.average(): Double = asIterable().average()

public fun Array<out Long>.sum(): Long = asIterable().sum()

public fun Array<out Long>.average(): Double = asIterable().average()

public fun Array<out Float>.sum(): Float = asIterable().sum()

public fun Array<out Float>.average(): Double = asIterable().average()

public fun Array<out Double>.sum(): Double = asIterable().sum()

public fun Array<out Double>.average(): Double = asIterable().average()

public fun <T : Comparable<T>> Array<out T>.min(): T = asList().min()

public fun <T : Comparable<T>> Array<out T>.max(): T = asList().max()

public fun <T : Comparable<T>> Array<out T>.minOrNull(): T? = asList().minOrNull()

public fun <T : Comparable<T>> Array<out T>.maxOrNull(): T? = asList().maxOrNull()

@SinceKotlin("1.7")
@kotlin.jvm.JvmName("maxByOrThrow")
public inline fun <T, R : Comparable<R>> Array<out T>.maxBy(selector: (T) -> R): T {
    val sz = size
    if (sz == 0) throw NoSuchElementException()
    var bestElem = this[0]
    // Kotlin skips the selector when there is only one element.
    if (sz == 1) return bestElem
    var bestKey = selector(bestElem)
    var index = 1
    while (index < sz) {
        val elem = this[index]
        val key = selector(elem)
        if (bestKey < key) {
            bestElem = elem
            bestKey = key
        }
        index++
    }
    return bestElem
}

public inline fun <T, R> Array<out T>.foldRight(initial: R, operation: (T, R) -> R): R {
    var accumulator = initial
    var index = size - 1
    while (index >= 0) {
        accumulator = operation(this[index], accumulator)
        index--
    }
    return accumulator
}

public inline fun <S, T : S> Array<out T>.reduceRight(operation: (T, S) -> S): S {
    if (size == 0) throw UnsupportedOperationException("Empty array can't be reduced.")
    var accumulator: S = this[size - 1]
    var index = size - 2
    while (index >= 0) {
        accumulator = operation(this[index], accumulator)
        index--
    }
    return accumulator
}

public inline fun <S, T : S> Array<out T>.reduceRightIndexed(operation: (Int, T, S) -> S): S {
    if (size == 0) throw UnsupportedOperationException("Empty array can't be reduced.")
    var accumulator: S = this[size - 1]
    var index = size - 2
    while (index >= 0) {
        accumulator = operation(index, this[index], accumulator)
        index--
    }
    return accumulator
}

public inline fun <T, R> Array<out T>.scan(initial: R, operation: (R, T) -> R): List<R> =
    runningFold(initial, operation)

public inline fun <T, R> Array<out T>.scanIndexed(initial: R, operation: (Int, R, T) -> R): List<R> {
    val result = mutableListOf<R>()
    var accumulator = initial
    result.add(accumulator)
    var index = 0
    while (index < size) {
        accumulator = operation(index, accumulator, this[index])
        result.add(accumulator)
        index++
    }
    return result
}

public inline fun <T, R> Array<out T>.runningFold(initial: R, operation: (R, T) -> R): List<R> {
    val result = mutableListOf<R>()
    var accumulator = initial
    result.add(accumulator)
    for (element in this) {
        accumulator = operation(accumulator, element)
        result.add(accumulator)
    }
    return result
}

public inline fun <T, R> Array<out T>.runningFoldIndexed(
    initial: R,
    operation: (Int, R, T) -> R
): List<R> = scanIndexed(initial, operation)

public inline fun <S, T : S> Array<out T>.runningReduce(operation: (S, T) -> S): List<S> {
    if (size == 0) return emptyList()
    val result = mutableListOf<S>()
    var accumulator: S = this[0]
    result.add(accumulator)
    var index = 1
    while (index < size) {
        accumulator = operation(accumulator, this[index])
        result.add(accumulator)
        index++
    }
    return result
}

public inline fun <S, T : S> Array<out T>.runningReduceIndexed(operation: (Int, S, T) -> S): List<S> {
    if (size == 0) return emptyList()
    val result = mutableListOf<S>()
    var accumulator: S = this[0]
    result.add(accumulator)
    var index = 1
    while (index < size) {
        accumulator = operation(index, accumulator, this[index])
        result.add(accumulator)
        index++
    }
    return result
}

public fun Array<out Double>.minOrNull(): Double? {
    if (size == 0) return null
    var result = this[0]
    var index = 1
    while (index < size) {
        result = kotlin.math.min(result, this[index])
        index++
    }
    return result
}

public fun Array<out Double>.min(): Double = minOrNull() ?: throw NoSuchElementException()

public fun Array<out Double>.maxOrNull(): Double? {
    if (size == 0) return null
    var result = this[0]
    var index = 1
    while (index < size) {
        result = kotlin.math.max(result, this[index])
        index++
    }
    return result
}

public fun Array<out Double>.max(): Double = maxOrNull() ?: throw NoSuchElementException()

public fun Array<out Float>.minOrNull(): Float? {
    if (size == 0) return null
    var result = this[0]
    var index = 1
    while (index < size) {
        result = kotlin.math.min(result, this[index])
        index++
    }
    return result
}

public fun Array<out Float>.min(): Float = minOrNull() ?: throw NoSuchElementException()

public fun Array<out Float>.maxOrNull(): Float? {
    if (size == 0) return null
    var result = this[0]
    var index = 1
    while (index < size) {
        result = kotlin.math.max(result, this[index])
        index++
    }
    return result
}

public fun Array<out Float>.max(): Float = maxOrNull() ?: throw NoSuchElementException()
