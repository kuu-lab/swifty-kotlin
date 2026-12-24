@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

public fun <T> Iterable<T>.single(): T {
    if (this is List<*>) return (this as List<T>).single()
    val iterator = iterator()
    if (!iterator.hasNext()) throw NoSuchElementException("Collection is empty.")
    val result = iterator.next()
    if (iterator.hasNext()) throw IllegalArgumentException("Collection has more than one element.")
    return result
}

public fun <T> List<T>.single(): T {
    if (this.size == 1) return this[0]
    if (this.size == 0) throw NoSuchElementException("Collection is empty.")
    throw IllegalArgumentException("Collection has more than one element.")
}

public fun <T> Iterable<T>.singleOrNull(): T? {
    if (this is List<*>) return (this as List<T>).singleOrNull()
    val iterator = iterator()
    if (!iterator.hasNext()) return null
    val result = iterator.next()
    if (iterator.hasNext()) return null
    return result
}

public fun <T> List<T>.singleOrNull(): T? = if (this.size == 1) this[0] else null
