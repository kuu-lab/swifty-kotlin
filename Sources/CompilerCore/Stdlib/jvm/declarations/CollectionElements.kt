@file:kotlin.jvm.JvmName("CollectionsKt")
package kotlin.collections

public fun <T> Collection<T>.random(): T = null!!
public fun <T> Collection<T>.random(random: kotlin.random.Random): T = null!!

operator fun <T> List<T>.component1(): T = null!!
operator fun <T> List<T>.component2(): T = null!!
operator fun <T> List<T>.component3(): T = null!!
operator fun <T> List<T>.component4(): T = null!!
operator fun <T> List<T>.component5(): T = null!!

fun <T> List<T>.getOrNull(index: Int): T? = null!!
// Inline predicate extensions need their real bodies for caller-side expansion.
inline fun <T> Iterable<T>.single(predicate: (T) -> Boolean): T {
    var single: T? = null
    var found = false
    for (element in this) {
        if (predicate(element)) {
            if (found) throw IllegalArgumentException("Collection contains more than one matching element.")
            single = element
            found = true
        }
    }
    if (!found) throw NoSuchElementException("Collection contains no element matching the predicate.")
    @Suppress("UNCHECKED_CAST")
    return single as T
}
inline fun <T> Iterable<T>.singleOrNull(predicate: (T) -> Boolean): T? {
    var single: T? = null
    var found = false
    for (element in this) {
        if (predicate(element)) {
            if (found) return null
            single = element
            found = true
        }
    }
    return if (found) single else null
}

fun <T> List<T>.slice(indices: IntRange): List<T> = null!!
