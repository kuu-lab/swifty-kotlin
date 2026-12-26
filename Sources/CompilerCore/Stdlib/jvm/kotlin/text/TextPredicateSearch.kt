@file:kotlin.jvm.JvmName("StringsKt")
package kotlin.text

@SinceKotlin("1.7")
@kotlin.jvm.JvmName("minByOrThrow")
@Suppress("CONFLICTING_OVERLOADS")
public inline fun <R : Comparable<@kotlin.jvm.JvmWildcard R>> CharSequence.minBy(selector: (Char) -> R): Char {
    if (length == 0) throw NoSuchElementException()
    var result = this[0]
    val end = length
    if (end == 1) return result
    var best = selector(result)
    for (i in 1 until end) {
        val element = this[i]
        val value = selector(element)
        if (best.compareTo(value) > 0) {
            result = element
            best = value
        }
    }
    return result
}

@SinceKotlin("1.4")
public inline fun <R : Comparable<@kotlin.jvm.JvmWildcard R>> CharSequence.minByOrNull(selector: (Char) -> R): Char? {
    if (length == 0) return null
    var result = this[0]
    val end = length
    if (end == 1) return result
    var best = selector(result)
    for (i in 1 until end) {
        val element = this[i]
        val value = selector(element)
        if (best.compareTo(value) > 0) {
            result = element
            best = value
        }
    }
    return result
}

@SinceKotlin("1.7")
@kotlin.jvm.JvmName("maxByOrThrow")
@Suppress("CONFLICTING_OVERLOADS")
public inline fun <R : Comparable<@kotlin.jvm.JvmWildcard R>> CharSequence.maxBy(selector: (Char) -> R): Char {
    if (length == 0) throw NoSuchElementException()
    var result = this[0]
    val end = length
    if (end == 1) return result
    var best = selector(result)
    for (i in 1 until end) {
        val element = this[i]
        val value = selector(element)
        if (best.compareTo(value) < 0) {
            result = element
            best = value
        }
    }
    return result
}

@SinceKotlin("1.4")
public inline fun <R : Comparable<@kotlin.jvm.JvmWildcard R>> CharSequence.maxByOrNull(selector: (Char) -> R): Char? {
    if (length == 0) return null
    var result = this[0]
    val end = length
    if (end == 1) return result
    var best = selector(result)
    for (i in 1 until end) {
        val element = this[i]
        val value = selector(element)
        if (best.compareTo(value) < 0) {
            result = element
            best = value
        }
    }
    return result
}

inline fun CharSequence.first(predicate: (Char) -> Boolean): Char { for (c in this) if (predicate(c)) return c; throw NoSuchElementException("Char sequence contains no character matching the predicate.") }

inline fun CharSequence.firstOrNull(predicate: (Char) -> Boolean): Char? { for (c in this) if (predicate(c)) return c; return null }

@SinceKotlin("1.4")
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
@kotlin.internal.InlineOnly
public inline fun <R> CharSequence.minOfWith(comparator: Comparator<in R>, selector: (Char) -> R): R {
    if (length == 0) throw NoSuchElementException()
    var result = selector(this[0])
    val end = length
    for (i in 1 until end) {
        val value = selector(this[i])
        if (comparator.compare(result, value) > 0) result = value
    }
    return result
}

@SinceKotlin("1.4")
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
@kotlin.internal.InlineOnly
public inline fun <R> CharSequence.minOfWithOrNull(comparator: Comparator<in R>, selector: (Char) -> R): R? {
    if (length == 0) return null
    var result = selector(this[0])
    val end = length
    for (i in 1 until end) {
        val value = selector(this[i])
        if (comparator.compare(result, value) > 0) result = value
    }
    return result
}

@SinceKotlin("1.4")
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
@kotlin.internal.InlineOnly
public inline fun <R> CharSequence.maxOfWith(comparator: Comparator<in R>, selector: (Char) -> R): R {
    if (length == 0) throw NoSuchElementException()
    var result = selector(this[0])
    val end = length
    for (i in 1 until end) {
        val value = selector(this[i])
        if (comparator.compare(result, value) < 0) result = value
    }
    return result
}

@SinceKotlin("1.4")
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
@kotlin.internal.InlineOnly
public inline fun <R> CharSequence.maxOfWithOrNull(comparator: Comparator<in R>, selector: (Char) -> R): R? {
    if (length == 0) return null
    var result = selector(this[0])
    val end = length
    for (i in 1 until end) {
        val value = selector(this[i])
        if (comparator.compare(result, value) < 0) result = value
    }
    return result
}

inline fun CharSequence.last(predicate: (Char) -> Boolean): Char { var i = this.length - 1; while (i >= 0) { val c = this[i]; if (predicate(c)) return c; i-- }; throw NoSuchElementException("Char sequence contains no character matching the predicate.") }

inline fun CharSequence.lastOrNull(predicate: (Char) -> Boolean): Char? { var i = this.length - 1; while (i >= 0) { val c = this[i]; if (predicate(c)) return c; i-- }; return null }

@SinceKotlin("1.4")
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
@kotlin.internal.InlineOnly
public inline fun CharSequence.minOf(selector: (Char) -> Double): Double {
    if (length == 0) throw NoSuchElementException()
    var result = selector(this[0])
    val end = length
    for (i in 1 until end) {
        val value = selector(this[i])
        result = minOf(result, value)
    }
    return result
}

@SinceKotlin("1.4")
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
@kotlin.internal.InlineOnly
public inline fun CharSequence.minOf(selector: (Char) -> Float): Float {
    if (length == 0) throw NoSuchElementException()
    var result = selector(this[0])
    val end = length
    for (i in 1 until end) {
        val value = selector(this[i])
        result = minOf(result, value)
    }
    return result
}

@SinceKotlin("1.4")
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
@kotlin.internal.InlineOnly
public inline fun <R : Comparable<@kotlin.jvm.JvmWildcard R>> CharSequence.minOf(selector: (Char) -> R): R {
    if (length == 0) throw NoSuchElementException()
    var result = selector(this[0])
    val end = length
    for (i in 1 until end) {
        val value = selector(this[i])
        if (result.compareTo(value) > 0) result = value
    }
    return result
}

@SinceKotlin("1.4")
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
@kotlin.internal.InlineOnly
public inline fun CharSequence.minOfOrNull(selector: (Char) -> Double): Double? {
    if (length == 0) return null
    var result = selector(this[0])
    val end = length
    for (i in 1 until end) {
        val value = selector(this[i])
        result = minOf(result, value)
    }
    return result
}

@SinceKotlin("1.4")
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
@kotlin.internal.InlineOnly
public inline fun CharSequence.minOfOrNull(selector: (Char) -> Float): Float? {
    if (length == 0) return null
    var result = selector(this[0])
    val end = length
    for (i in 1 until end) {
        val value = selector(this[i])
        result = minOf(result, value)
    }
    return result
}

@SinceKotlin("1.4")
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
@kotlin.internal.InlineOnly
public inline fun <R : Comparable<@kotlin.jvm.JvmWildcard R>> CharSequence.minOfOrNull(selector: (Char) -> R): R? {
    if (length == 0) return null
    var result = selector(this[0])
    val end = length
    for (i in 1 until end) {
        val value = selector(this[i])
        if (result.compareTo(value) > 0) result = value
    }
    return result
}

@SinceKotlin("1.4")
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
@kotlin.internal.InlineOnly
public inline fun CharSequence.maxOf(selector: (Char) -> Double): Double {
    if (length == 0) throw NoSuchElementException()
    var result = selector(this[0])
    val end = length
    for (i in 1 until end) {
        val value = selector(this[i])
        result = maxOf(result, value)
    }
    return result
}

@SinceKotlin("1.4")
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
@kotlin.internal.InlineOnly
public inline fun CharSequence.maxOf(selector: (Char) -> Float): Float {
    if (length == 0) throw NoSuchElementException()
    var result = selector(this[0])
    val end = length
    for (i in 1 until end) {
        val value = selector(this[i])
        result = maxOf(result, value)
    }
    return result
}

@SinceKotlin("1.4")
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
@kotlin.internal.InlineOnly
public inline fun <R : Comparable<@kotlin.jvm.JvmWildcard R>> CharSequence.maxOf(selector: (Char) -> R): R {
    if (length == 0) throw NoSuchElementException()
    var result = selector(this[0])
    val end = length
    for (i in 1 until end) {
        val value = selector(this[i])
        if (result.compareTo(value) < 0) result = value
    }
    return result
}

@SinceKotlin("1.4")
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
@kotlin.internal.InlineOnly
public inline fun CharSequence.maxOfOrNull(selector: (Char) -> Double): Double? {
    if (length == 0) return null
    var result = selector(this[0])
    val end = length
    for (i in 1 until end) {
        val value = selector(this[i])
        result = maxOf(result, value)
    }
    return result
}

@SinceKotlin("1.4")
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
@kotlin.internal.InlineOnly
public inline fun CharSequence.maxOfOrNull(selector: (Char) -> Float): Float? {
    if (length == 0) return null
    var result = selector(this[0])
    val end = length
    for (i in 1 until end) {
        val value = selector(this[i])
        result = maxOf(result, value)
    }
    return result
}

@SinceKotlin("1.4")
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
@kotlin.internal.InlineOnly
public inline fun <R : Comparable<@kotlin.jvm.JvmWildcard R>> CharSequence.maxOfOrNull(selector: (Char) -> R): R? {
    if (length == 0) return null
    var result = selector(this[0])
    val end = length
    for (i in 1 until end) {
        val value = selector(this[i])
        if (result.compareTo(value) < 0) result = value
    }
    return result
}

inline fun CharSequence.indexOfFirst(predicate: (Char) -> Boolean): Int { val size = this.length; var i = 0; while (i < size) { if (predicate(this[i])) return i; i++ }; return -1 }

inline fun CharSequence.indexOfLast(predicate: (Char) -> Boolean): Int { var i = this.length - 1; while (i >= 0) { if (predicate(this[i])) return i; i-- }; return -1 }

inline fun CharSequence.single(predicate: (Char) -> Boolean): Char { var found = false; var result = ' '; for (c in this) { if (predicate(c)) { if (found) { throw IllegalArgumentException("Char sequence contains more than one matching element.") }; found = true; result = c } }; if (!found) { throw NoSuchElementException("Char sequence contains no character matching the predicate.") }; return result }

inline fun CharSequence.singleOrNull(predicate: (Char) -> Boolean): Char? { var found = false; var result = ' '; for (c in this) { if (predicate(c)) { if (found) { return null }; found = true; result = c } }; if (!found) { return null }; return result }

@SinceKotlin("1.5")
@kotlin.internal.InlineOnly
public inline fun <R : Any> CharSequence.firstNotNullOf(transform: (Char) -> R?): R {
    return firstNotNullOfOrNull(transform) ?: throw NoSuchElementException("No element of the char sequence was transformed to a non-null value.")
}

@SinceKotlin("1.5")
@kotlin.internal.InlineOnly
public inline fun <R : Any> CharSequence.firstNotNullOfOrNull(transform: (Char) -> R?): R? {
    for (element in this) {
        val result = transform(element)
        if (result != null) return result
    }
    return null
}
