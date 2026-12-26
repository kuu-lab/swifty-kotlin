@file:kotlin.jvm.JvmName("CollectionsKt")
package kotlin.collections

@kotlin.jvm.JvmName("sumOfByte")
public fun Iterable<Byte>.sum(): Int {
    var sum = 0
    for (element in this) sum += element
    return sum
}

@kotlin.jvm.JvmName("sumOfShort")
public fun Iterable<Short>.sum(): Int {
    var sum = 0
    for (element in this) sum += element
    return sum
}

@kotlin.jvm.JvmName("sumOfInt")
public fun Iterable<Int>.sum(): Int {
    var sum = 0
    for (element in this) sum += element
    return sum
}

@kotlin.jvm.JvmName("sumOfLong")
public fun Iterable<Long>.sum(): Long {
    var sum = 0L
    for (element in this) sum += element
    return sum
}

@kotlin.jvm.JvmName("sumOfFloat")
public fun Iterable<Float>.sum(): Float {
    var sum = 0.0f
    for (element in this) sum += element
    return sum
}

@kotlin.jvm.JvmName("sumOfDouble")
public fun Iterable<Double>.sum(): Double {
    var sum = 0.0
    for (element in this) sum += element
    return sum
}

public inline fun <T> Iterable<T>.count(predicate: (T) -> Boolean): Int {
    if (this is Collection<*> && isEmpty()) return 0
    var count = 0
    for (element in this) {
        if (predicate(element)) {
            count += 1
            if (count < 0) throw ArithmeticException("Count overflow has happened.")
        }
    }
    return count
}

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

public fun Iterable<Double>.max(): Double = maxOrNull() ?: throw NoSuchElementException()

public fun Iterable<Float>.max(): Float = maxOrNull() ?: throw NoSuchElementException()

public fun <T : Comparable<T>> Iterable<T>.max(): T = maxOrNull() ?: throw NoSuchElementException()

public fun Iterable<Double>.min(): Double = minOrNull() ?: throw NoSuchElementException()

public fun Iterable<Float>.min(): Float = minOrNull() ?: throw NoSuchElementException()

public fun <T : Comparable<T>> Iterable<T>.min(): T = minOrNull() ?: throw NoSuchElementException()

public fun <T, R : Comparable<R>> Iterable<T>.maxOf(selector: (T) -> R): R {
    val iterator = iterator()
    if (!iterator.hasNext()) throw NoSuchElementException()
    var best = selector(iterator.next())
    while (iterator.hasNext()) {
        val value = selector(iterator.next())
        if (best < value) best = value
    }
    return best
}

public fun <T, R : Comparable<R>> Iterable<T>.maxByOrNull(selector: (T) -> R): T? {
    val iterator = iterator()
    if (!iterator.hasNext()) return null
    var best = iterator.next()
    if (!iterator.hasNext()) return best
    var bestKey = selector(best)
    do {
        val candidate = iterator.next()
        val key = selector(candidate)
        if (bestKey < key) {
            best = candidate
            bestKey = key
        }
    } while (iterator.hasNext())
    return best
}

public fun <T, R : Comparable<R>> Iterable<T>.minByOrNull(selector: (T) -> R): T? {
    val iterator = iterator()
    if (!iterator.hasNext()) return null
    var best = iterator.next()
    if (!iterator.hasNext()) return best
    var bestKey = selector(best)
    do {
        val candidate = iterator.next()
        val key = selector(candidate)
        if (key < bestKey) {
            best = candidate
            bestKey = key
        }
    } while (iterator.hasNext())
    return best
}

public fun <T, R : Comparable<R>> Iterable<T>.maxBy(selector: (T) -> R): T {
    if (!iterator().hasNext()) throw NoSuchElementException()
    @Suppress("UNCHECKED_CAST")
    return maxByOrNull(selector) as T
}

public fun <T, R : Comparable<R>> Iterable<T>.minBy(selector: (T) -> R): T {
    if (!iterator().hasNext()) throw NoSuchElementException()
    @Suppress("UNCHECKED_CAST")
    return minByOrNull(selector) as T
}

private fun checkAverageCountOverflow(count: Int): Int {
    if (count < 0) throw ArithmeticException("Count overflow has happened.")
    return count
}

@kotlin.jvm.JvmName("averageOfByte")
public fun Iterable<Byte>.average(): Double {
    var sum: Double = 0.0
    var count: Int = 0
    for (element in this) {
        sum += element
        count += 1
        checkAverageCountOverflow(count)
    }
    return if (count == 0) Double.NaN else sum / count
}

@kotlin.jvm.JvmName("averageOfShort")
public fun Iterable<Short>.average(): Double {
    var sum: Double = 0.0
    var count: Int = 0
    for (element in this) {
        sum += element
        count += 1
        checkAverageCountOverflow(count)
    }
    return if (count == 0) Double.NaN else sum / count
}

@kotlin.jvm.JvmName("averageOfInt")
public fun Iterable<Int>.average(): Double {
    var sum: Double = 0.0
    var count: Int = 0
    for (element in this) {
        sum += element
        count += 1
        checkAverageCountOverflow(count)
    }
    return if (count == 0) Double.NaN else sum / count
}

@kotlin.jvm.JvmName("averageOfLong")
public fun Iterable<Long>.average(): Double {
    var sum: Double = 0.0
    var count: Int = 0
    for (element in this) {
        sum += element
        count += 1
        checkAverageCountOverflow(count)
    }
    return if (count == 0) Double.NaN else sum / count
}

@kotlin.jvm.JvmName("averageOfFloat")
public fun Iterable<Float>.average(): Double {
    var sum: Double = 0.0
    var count: Int = 0
    for (element in this) {
        sum += element
        count += 1
        checkAverageCountOverflow(count)
    }
    return if (count == 0) Double.NaN else sum / count
}

@kotlin.jvm.JvmName("averageOfDouble")
public fun Iterable<Double>.average(): Double {
    var sum: Double = 0.0
    var count: Int = 0
    for (element in this) {
        sum += element
        count += 1
        checkAverageCountOverflow(count)
    }
    return if (count == 0) Double.NaN else sum / count
}
