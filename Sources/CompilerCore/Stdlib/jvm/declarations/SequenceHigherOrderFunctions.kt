package kotlin.sequences

inline fun <T> Sequence<T>.findLast(predicate: (T) -> Boolean): T? { var last: T? = null; for (item in this) if (predicate(item)) last = item; return last }
inline fun <T, R : Comparable<R>> Sequence<T>.maxByOrNull(selector: (T) -> R): T? { val iterator = iterator(); if (!iterator.hasNext()) return null; var best = iterator.next(); var bestKey = selector(best); while (iterator.hasNext()) { val candidate = iterator.next(); val key = selector(candidate); if (bestKey < key) { best = candidate; bestKey = key } }; return best }
inline fun <T, R : Comparable<R>> Sequence<T>.minByOrNull(selector: (T) -> R): T? { val iterator = iterator(); if (!iterator.hasNext()) return null; var best = iterator.next(); var bestKey = selector(best); while (iterator.hasNext()) { val candidate = iterator.next(); val key = selector(candidate); if (key < bestKey) { best = candidate; bestKey = key } }; return best }
inline fun <T, R : Comparable<R>> Sequence<T>.maxBy(selector: (T) -> R): T { val iterator = iterator(); if (!iterator.hasNext()) throw NoSuchElementException(); var best = iterator.next(); var bestKey = selector(best); while (iterator.hasNext()) { val candidate = iterator.next(); val key = selector(candidate); if (bestKey < key) { best = candidate; bestKey = key } }; return best }
inline fun <T, R : Comparable<R>> Sequence<T>.minBy(selector: (T) -> R): T { val iterator = iterator(); if (!iterator.hasNext()) throw NoSuchElementException(); var best = iterator.next(); var bestKey = selector(best); while (iterator.hasNext()) { val candidate = iterator.next(); val key = selector(candidate); if (key < bestKey) { best = candidate; bestKey = key } }; return best }
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
public inline fun <T> Sequence<T>.maxOf(selector: (T) -> Double): Double {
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
public inline fun <T> Sequence<T>.maxOf(selector: (T) -> Float): Float {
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
public inline fun <T, R : Comparable<R>> Sequence<T>.maxOf(selector: (T) -> R): R {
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
public inline fun <T> Sequence<T>.minOf(selector: (T) -> Double): Double {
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
public inline fun <T> Sequence<T>.minOf(selector: (T) -> Float): Float {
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
public inline fun <T, R : Comparable<R>> Sequence<T>.minOf(selector: (T) -> R): R {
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
public inline fun <T> Sequence<T>.maxOfOrNull(selector: (T) -> Double): Double? {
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
public inline fun <T> Sequence<T>.maxOfOrNull(selector: (T) -> Float): Float? {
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
public inline fun <T, R : Comparable<R>> Sequence<T>.maxOfOrNull(selector: (T) -> R): R? {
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
public inline fun <T> Sequence<T>.minOfOrNull(selector: (T) -> Double): Double? {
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
public inline fun <T> Sequence<T>.minOfOrNull(selector: (T) -> Float): Float? {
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
public inline fun <T, R : Comparable<R>> Sequence<T>.minOfOrNull(selector: (T) -> R): R? {
    val iterator = iterator()
    if (!iterator.hasNext()) return null
    var result = selector(iterator.next())
    while (iterator.hasNext()) {
        val value = selector(iterator.next())
        if (value < result) result = value
    }
    return result
}
