package kotlin.collections

public fun <T, R> Iterable<T>.runningFold(initial: R, operation: (R, T) -> R): List<R> = null!!

@kotlin.jvm.JvmName("sumOfByte")
public fun Iterable<Byte>.sum(): Int = null!!

@kotlin.jvm.JvmName("sumOfShort")
public fun Iterable<Short>.sum(): Int = null!!

@kotlin.jvm.JvmName("sumOfInt")
public fun Iterable<Int>.sum(): Int = null!!

@kotlin.jvm.JvmName("sumOfLong")
public fun Iterable<Long>.sum(): Long = null!!

@kotlin.jvm.JvmName("sumOfFloat")
public fun Iterable<Float>.sum(): Float = null!!

@kotlin.jvm.JvmName("sumOfDouble")
public fun Iterable<Double>.sum(): Double = null!!

public inline fun <T> Iterable<T>.count(predicate: (T) -> Boolean): Int {
    var count = 0
    for (element in this) {
        if (predicate(element)) {
            count += 1
            if (count < 0) throw ArithmeticException("Count overflow has happened.")
        }
    }
    return count
}

public fun Iterable<Double>.maxOrNull(): Double? = null!!
public fun Iterable<Float>.maxOrNull(): Float? = null!!
public fun <T : Comparable<T>> Iterable<T>.maxOrNull(): T? = null!!

public fun Iterable<Double>.minOrNull(): Double? = null!!
public fun Iterable<Float>.minOrNull(): Float? = null!!
public fun <T : Comparable<T>> Iterable<T>.minOrNull(): T? = null!!

public fun Iterable<Double>.max(): Double = null!!
public fun Iterable<Float>.max(): Float = null!!
public fun <T : Comparable<T>> Iterable<T>.max(): T = null!!
public fun Iterable<Double>.min(): Double = null!!
public fun Iterable<Float>.min(): Float = null!!
public fun <T : Comparable<T>> Iterable<T>.min(): T = null!!
public fun <T, R : Comparable<R>> Iterable<T>.maxByOrNull(selector: (T) -> R): T? = null!!
public fun <T, R : Comparable<R>> Iterable<T>.minByOrNull(selector: (T) -> R): T? = null!!
public fun <T, R : Comparable<R>> Iterable<T>.maxBy(selector: (T) -> R): T = null!!
public fun <T, R : Comparable<R>> Iterable<T>.minBy(selector: (T) -> R): T = null!!
public fun <T, R> Iterable<T>.maxOfWith(comparator: Comparator<in R>, selector: (T) -> R): R = null!!
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
public inline fun <T> Iterable<T>.maxOf(selector: (T) -> Double): Double {
    val iterator = iterator()
    if (!iterator.hasNext()) throw NoSuchElementException()
    var result = selector(iterator.next())
    while (iterator.hasNext()) {
        val value = selector(iterator.next())
        result = kotlin.math.max(result, value)
    }
    return result
}
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
public inline fun <T> Iterable<T>.maxOf(selector: (T) -> Float): Float {
    val iterator = iterator()
    if (!iterator.hasNext()) throw NoSuchElementException()
    var result = selector(iterator.next())
    while (iterator.hasNext()) {
        val value = selector(iterator.next())
        result = kotlin.math.max(result, value)
    }
    return result
}
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
public inline fun <T, R : Comparable<R>> Iterable<T>.maxOf(selector: (T) -> R): R {
    val iterator = iterator()
    if (!iterator.hasNext()) throw NoSuchElementException()
    var result = selector(iterator.next())
    while (iterator.hasNext()) {
        val value = selector(iterator.next())
        if (result < value) result = value
    }
    return result
}
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
public inline fun <T> Iterable<T>.minOf(selector: (T) -> Double): Double {
    val iterator = iterator()
    if (!iterator.hasNext()) throw NoSuchElementException()
    var result = selector(iterator.next())
    while (iterator.hasNext()) {
        val value = selector(iterator.next())
        result = kotlin.math.min(result, value)
    }
    return result
}
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
public inline fun <T> Iterable<T>.minOf(selector: (T) -> Float): Float {
    val iterator = iterator()
    if (!iterator.hasNext()) throw NoSuchElementException()
    var result = selector(iterator.next())
    while (iterator.hasNext()) {
        val value = selector(iterator.next())
        result = kotlin.math.min(result, value)
    }
    return result
}
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
public inline fun <T, R : Comparable<R>> Iterable<T>.minOf(selector: (T) -> R): R {
    val iterator = iterator()
    if (!iterator.hasNext()) throw NoSuchElementException()
    var result = selector(iterator.next())
    while (iterator.hasNext()) {
        val value = selector(iterator.next())
        if (value < result) result = value
    }
    return result
}
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
public inline fun <T> Iterable<T>.maxOfOrNull(selector: (T) -> Double): Double? {
    val iterator = iterator()
    if (!iterator.hasNext()) return null
    var result = selector(iterator.next())
    while (iterator.hasNext()) {
        val value = selector(iterator.next())
        result = kotlin.math.max(result, value)
    }
    return result
}
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
public inline fun <T> Iterable<T>.maxOfOrNull(selector: (T) -> Float): Float? {
    val iterator = iterator()
    if (!iterator.hasNext()) return null
    var result = selector(iterator.next())
    while (iterator.hasNext()) {
        val value = selector(iterator.next())
        result = kotlin.math.max(result, value)
    }
    return result
}
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
public inline fun <T, R : Comparable<R>> Iterable<T>.maxOfOrNull(selector: (T) -> R): R? {
    val iterator = iterator()
    if (!iterator.hasNext()) return null
    var result = selector(iterator.next())
    while (iterator.hasNext()) {
        val value = selector(iterator.next())
        if (result < value) result = value
    }
    return result
}
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
public inline fun <T> Iterable<T>.minOfOrNull(selector: (T) -> Double): Double? {
    val iterator = iterator()
    if (!iterator.hasNext()) return null
    var result = selector(iterator.next())
    while (iterator.hasNext()) {
        val value = selector(iterator.next())
        result = kotlin.math.min(result, value)
    }
    return result
}
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
public inline fun <T> Iterable<T>.minOfOrNull(selector: (T) -> Float): Float? {
    val iterator = iterator()
    if (!iterator.hasNext()) return null
    var result = selector(iterator.next())
    while (iterator.hasNext()) {
        val value = selector(iterator.next())
        result = kotlin.math.min(result, value)
    }
    return result
}
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
public inline fun <T, R : Comparable<R>> Iterable<T>.minOfOrNull(selector: (T) -> R): R? {
    val iterator = iterator()
    if (!iterator.hasNext()) return null
    var result = selector(iterator.next())
    while (iterator.hasNext()) {
        val value = selector(iterator.next())
        if (value < result) result = value
    }
    return result
}

@kotlin.jvm.JvmName("averageOfByte")
public fun Iterable<Byte>.average(): Double = null!!

@kotlin.jvm.JvmName("averageOfShort")
public fun Iterable<Short>.average(): Double = null!!

@kotlin.jvm.JvmName("averageOfInt")
public fun Iterable<Int>.average(): Double = null!!

@kotlin.jvm.JvmName("averageOfLong")
public fun Iterable<Long>.average(): Double = null!!

@kotlin.jvm.JvmName("averageOfFloat")
public fun Iterable<Float>.average(): Double = null!!

@kotlin.jvm.JvmName("averageOfDouble")
public fun Iterable<Double>.average(): Double = null!!
