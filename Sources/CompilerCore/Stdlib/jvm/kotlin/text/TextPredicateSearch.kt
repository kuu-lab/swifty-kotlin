@file:kotlin.jvm.JvmName("StringsKt")
package kotlin.text

inline fun CharSequence.first(predicate: (Char) -> Boolean): Char { for (c in this) if (predicate(c)) return c; throw NoSuchElementException("Char sequence contains no character matching the predicate.") }

inline fun CharSequence.firstOrNull(predicate: (Char) -> Boolean): Char? { for (c in this) if (predicate(c)) return c; return null }

inline fun CharSequence.last(predicate: (Char) -> Boolean): Char { var i = this.length - 1; while (i >= 0) { val c = this[i]; if (predicate(c)) return c; i-- }; throw NoSuchElementException("Char sequence contains no character matching the predicate.") }

inline fun CharSequence.lastOrNull(predicate: (Char) -> Boolean): Char? { var i = this.length - 1; while (i >= 0) { val c = this[i]; if (predicate(c)) return c; i-- }; return null }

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
