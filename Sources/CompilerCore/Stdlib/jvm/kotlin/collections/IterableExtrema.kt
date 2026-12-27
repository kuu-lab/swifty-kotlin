@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

public fun Iterable<Double>.maxOrNull(): Double? {
    val iterator = iterator()
    if (!iterator.hasNext()) return null
    var max = iterator.next()
    while (iterator.hasNext()) max = kotlin.math.max(max, iterator.next())
    return max
}

public fun Iterable<Float>.maxOrNull(): Float? {
    val iterator = iterator()
    if (!iterator.hasNext()) return null
    var max = iterator.next()
    while (iterator.hasNext()) max = kotlin.math.max(max, iterator.next())
    return max
}

public fun <T : Comparable<T>> Iterable<T>.maxOrNull(): T? {
    val iterator = iterator()
    if (!iterator.hasNext()) return null
    var max = iterator.next()
    while (iterator.hasNext()) {
        val value = iterator.next()
        if (max < value) max = value
    }
    return max
}

public fun Iterable<Double>.minOrNull(): Double? {
    val iterator = iterator()
    if (!iterator.hasNext()) return null
    var min = iterator.next()
    while (iterator.hasNext()) min = kotlin.math.min(min, iterator.next())
    return min
}

public fun Iterable<Float>.minOrNull(): Float? {
    val iterator = iterator()
    if (!iterator.hasNext()) return null
    var min = iterator.next()
    while (iterator.hasNext()) min = kotlin.math.min(min, iterator.next())
    return min
}

public fun <T : Comparable<T>> Iterable<T>.minOrNull(): T? {
    val iterator = iterator()
    if (!iterator.hasNext()) return null
    var min = iterator.next()
    while (iterator.hasNext()) {
        val value = iterator.next()
        if (min > value) min = value
    }
    return min
}

@kotlin.jvm.JvmName("maxOrThrow")
public fun Iterable<Double>.max(): Double = maxOrNull() ?: throw NoSuchElementException()

@kotlin.jvm.JvmName("maxOrThrow")
public fun Iterable<Float>.max(): Float = maxOrNull() ?: throw NoSuchElementException()

@kotlin.jvm.JvmName("maxOrThrow")
public fun <T : Comparable<T>> Iterable<T>.max(): T = maxOrNull() ?: throw NoSuchElementException()

@kotlin.jvm.JvmName("minOrThrow")
public fun Iterable<Double>.min(): Double = minOrNull() ?: throw NoSuchElementException()

@kotlin.jvm.JvmName("minOrThrow")
public fun Iterable<Float>.min(): Float = minOrNull() ?: throw NoSuchElementException()

@kotlin.jvm.JvmName("minOrThrow")
public fun <T : Comparable<T>> Iterable<T>.min(): T = minOrNull() ?: throw NoSuchElementException()

public inline fun <T, R : Comparable<R>> Iterable<T>.maxByOrNull(selector: (T) -> R): T? {
    val iterator = iterator()
    if (!iterator.hasNext()) return null
    return iterator.selectIterableExtreme(selector, preferLarge = true)
}

public inline fun <T, R : Comparable<R>> Iterable<T>.minByOrNull(selector: (T) -> R): T? {
    val iterator = iterator()
    if (!iterator.hasNext()) return null
    return iterator.selectIterableExtreme(selector, preferLarge = false)
}

@kotlin.jvm.JvmName("maxByOrThrow")
public inline fun <T, R : Comparable<R>> Iterable<T>.maxBy(selector: (T) -> R): T {
    val iterator = iterator()
    if (!iterator.hasNext()) throw NoSuchElementException()
    return iterator.selectIterableExtreme(selector, preferLarge = true)
}

@kotlin.jvm.JvmName("minByOrThrow")
public inline fun <T, R : Comparable<R>> Iterable<T>.minBy(selector: (T) -> R): T {
    val iterator = iterator()
    if (!iterator.hasNext()) throw NoSuchElementException()
    return iterator.selectIterableExtreme(selector, preferLarge = false)
}

@PublishedApi
internal inline fun <T, R : Comparable<R>> Iterator<T>.selectIterableExtreme(
    selector: (T) -> R,
    preferLarge: Boolean,
): T {
    var best = next()
    if (!hasNext()) return best
    var bestKey = selector(best)
    do {
        val candidate = next()
        val key = selector(candidate)
        if (if (preferLarge) bestKey < key else key < bestKey) {
            best = candidate
            bestKey = key
        }
    } while (hasNext())
    return best
}
