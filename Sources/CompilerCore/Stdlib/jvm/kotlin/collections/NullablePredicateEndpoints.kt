@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

public inline fun <T> Iterable<T>.firstOrNull(predicate: (T) -> Boolean): T? {
    for (element in this) if (predicate(element)) return element
    return null
}

public inline fun <T> Iterable<T>.lastOrNull(predicate: (T) -> Boolean): T? {
    var last: T? = null
    for (element in this) if (predicate(element)) last = element
    return last
}

public inline fun <T> List<T>.lastOrNull(predicate: (T) -> Boolean): T? {
    var index = this.size - 1
    while (index >= 0) {
        val element = this[index]
        if (predicate(element)) return element
        index--
    }
    return null
}

public inline fun <T> Iterable<T>.findLast(predicate: (T) -> Boolean): T? = lastOrNull(predicate)

public inline fun <T> List<T>.findLast(predicate: (T) -> Boolean): T? = lastOrNull(predicate)
