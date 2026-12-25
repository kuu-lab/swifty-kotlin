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

inline fun CharSequence.last(predicate: (Char) -> Boolean): Char { var i = this.length - 1; while (i >= 0) { val c = this[i]; if (predicate(c)) return c; i-- }; throw NoSuchElementException("Char sequence contains no character matching the predicate.") }

inline fun CharSequence.lastOrNull(predicate: (Char) -> Boolean): Char? { var i = this.length - 1; while (i >= 0) { val c = this[i]; if (predicate(c)) return c; i-- }; return null }

inline fun CharSequence.indexOfFirst(predicate: (Char) -> Boolean): Int { val size = this.length; var i = 0; while (i < size) { if (predicate(this[i])) return i; i++ }; return -1 }

inline fun CharSequence.indexOfLast(predicate: (Char) -> Boolean): Int { var i = this.length - 1; while (i >= 0) { if (predicate(this[i])) return i; i-- }; return -1 }

inline fun CharSequence.single(predicate: (Char) -> Boolean): Char { var found = false; var result = ' '; for (c in this) { if (predicate(c)) { if (found) { throw IllegalArgumentException("Char sequence contains more than one matching element.") }; found = true; result = c } }; if (!found) { throw NoSuchElementException("Char sequence contains no character matching the predicate.") }; return result }

inline fun CharSequence.singleOrNull(predicate: (Char) -> Boolean): Char? { var found = false; var result = ' '; for (c in this) { if (predicate(c)) { if (found) { return null }; found = true; result = c } }; if (!found) { return null }; return result }
