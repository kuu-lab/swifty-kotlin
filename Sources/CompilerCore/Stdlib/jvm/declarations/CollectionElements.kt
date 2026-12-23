@file:kotlin.jvm.JvmName("CollectionsKt")
package kotlin.collections

public fun <T> Collection<T>.random(): T = null!!
public fun <T> Collection<T>.random(random: kotlin.random.Random): T = null!!

operator fun <T> List<T>.component1(): T = null!!
operator fun <T> List<T>.component2(): T = null!!
operator fun <T> List<T>.component3(): T = null!!
operator fun <T> List<T>.component4(): T = null!!
operator fun <T> List<T>.component5(): T = null!!

fun <T> Iterable<T>.first(): T = null!!
fun <T> List<T>.first(): T = null!!
fun <T> Iterable<T>.last(): T = null!!
fun <T> List<T>.last(): T = null!!
fun <T> Iterable<T>.firstOrNull(): T? = null!!
inline fun <T> Iterable<T>.firstOrNull(predicate: (T) -> Boolean): T? {
    for (element in this) if (predicate(element)) return element
    return null
}
fun <T> List<T>.firstOrNull(): T? = null!!
fun <T> List<T>.getOrNull(index: Int): T? = null!!
operator fun <T> Iterable<T>.contains(element: T): Boolean = null!!
fun Collection<Boolean>.toBooleanArray(): BooleanArray = null!!
fun Collection<Int>.toIntArray(): IntArray = null!!
fun <T> Iterable<T>.lastOrNull(): T? = null!!
fun <T> List<T>.lastOrNull(): T? = null!!
infix fun <T> Iterable<T>.intersect(other: Iterable<T>): Set<T> = null!!
infix fun <T> Iterable<T>.union(other: Iterable<T>): Set<T> = null!!
infix fun <T> Iterable<T>.subtract(other: Iterable<T>): Set<T> = null!!
inline fun <T> Iterable<T>.lastOrNull(predicate: (T) -> Boolean): T? {
    var last: T? = null
    for (element in this) if (predicate(element)) last = element
    return last
}
inline fun <T> List<T>.lastOrNull(predicate: (T) -> Boolean): T? {
    var index = this.size - 1
    while (index >= 0) {
        val element = this[index]
        if (predicate(element)) return element
        index--
    }
    return null
}
inline fun <T> Iterable<T>.findLast(predicate: (T) -> Boolean): T? {
    var last: T? = null
    for (element in this) if (predicate(element)) last = element
    return last
}
inline fun <T> List<T>.findLast(predicate: (T) -> Boolean): T? {
    var index = this.size - 1
    while (index >= 0) {
        val element = this[index]
        if (predicate(element)) return element
        index--
    }
    return null
}
fun <T> Iterable<T>.single(): T = null!!
fun <T> List<T>.single(): T = null!!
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
fun <T> Iterable<T>.singleOrNull(): T? = null!!
fun <T> List<T>.singleOrNull(): T? = null!!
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
fun <T> Iterable<T>.elementAt(index: Int): T = null!!
fun <T> Iterable<T>.elementAtOrElse(index: Int, defaultValue: (Int) -> T): T = null!!
fun <T> Iterable<T>.elementAtOrNull(index: Int): T? = null!!

fun <T> List<T>.slice(indices: IntRange): List<T> = null!!
fun <T> List<T>.slice(indices: Iterable<Int>): List<T> = null!!
