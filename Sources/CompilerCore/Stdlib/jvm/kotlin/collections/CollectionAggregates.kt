@file:kotlin.jvm.JvmName("CollectionsKt")
package kotlin.collections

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
