@file:kotlin.jvm.JvmName("CollectionsKt")
package kotlin.collections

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
