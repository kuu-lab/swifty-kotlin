@file:kotlin.jvm.JvmName("SequencesKt")
package kotlin.sequences

public fun <T: Comparable<T>> Sequence<T>.minOrNull(): T? {
    val iterator = this.iterator()
    if (!iterator.hasNext()) return null
    var result = iterator.next()
    while (iterator.hasNext()) { val element = iterator.next(); if (result.compareTo(element) > 0) result = element }
    return result
}
public fun <T: Comparable<T>> Sequence<T>.maxOrNull(): T? {
    val iterator = this.iterator()
    if (!iterator.hasNext()) return null
    var result = iterator.next()
    while (iterator.hasNext()) { val element = iterator.next(); if (result.compareTo(element) < 0) result = element }
    return result
}

public fun Sequence<Double>.minOrNull(): Double? {
    val iterator = this.iterator()
    if (!iterator.hasNext()) return null
    var result = iterator.next()
    while (iterator.hasNext()) result = kotlin.math.min(result, iterator.next())
    return result
}

public fun Sequence<Double>.maxOrNull(): Double? {
    val iterator = this.iterator()
    if (!iterator.hasNext()) return null
    var result = iterator.next()
    while (iterator.hasNext()) result = kotlin.math.max(result, iterator.next())
    return result
}

public fun Sequence<Float>.minOrNull(): Float? {
    val iterator = this.iterator()
    if (!iterator.hasNext()) return null
    var result = iterator.next()
    while (iterator.hasNext()) result = kotlin.math.min(result, iterator.next())
    return result
}

public fun Sequence<Float>.maxOrNull(): Float? {
    val iterator = this.iterator()
    if (!iterator.hasNext()) return null
    var result = iterator.next()
    while (iterator.hasNext()) result = kotlin.math.max(result, iterator.next())
    return result
}
@kotlin.jvm.JvmName("maxOrThrow")
public fun Sequence<Double>.max(): Double = maxOrNull() ?: throw NoSuchElementException("Sequence is empty.")
@kotlin.jvm.JvmName("maxOrThrow")
public fun Sequence<Float>.max(): Float = maxOrNull() ?: throw NoSuchElementException("Sequence is empty.")
@kotlin.jvm.JvmName("maxOrThrow")
public fun <T: Comparable<T>> Sequence<T>.max(): T = maxOrNull() ?: throw NoSuchElementException("Sequence is empty.")
@kotlin.jvm.JvmName("minOrThrow")
public fun Sequence<Double>.min(): Double = minOrNull() ?: throw NoSuchElementException("Sequence is empty.")
@kotlin.jvm.JvmName("minOrThrow")
public fun Sequence<Float>.min(): Float = minOrNull() ?: throw NoSuchElementException("Sequence is empty.")
@kotlin.jvm.JvmName("minOrThrow")
public fun <T: Comparable<T>> Sequence<T>.min(): T = minOrNull() ?: throw NoSuchElementException("Sequence is empty.")
