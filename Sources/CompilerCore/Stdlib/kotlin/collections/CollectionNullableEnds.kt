@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

public fun <T> Iterable<T>.firstOrNull(): T? {
    if (this is List<*>) return (this as List<T>).firstOrNull()
    val iterator = this.iterator()
    if (!iterator.hasNext()) return null
    return iterator.next()
}

public fun <T> List<T>.firstOrNull(): T? = if (this.isEmpty()) null else this[0]

public fun <T> Iterable<T>.lastOrNull(): T? {
    if (this is List<*>) return (this as List<T>).lastOrNull()
    val iterator = this.iterator()
    if (!iterator.hasNext()) return null
    var result = iterator.next()
    while (iterator.hasNext()) result = iterator.next()
    return result
}

public fun <T> List<T>.lastOrNull(): T? = if (this.isEmpty()) null else this[this.size - 1]
