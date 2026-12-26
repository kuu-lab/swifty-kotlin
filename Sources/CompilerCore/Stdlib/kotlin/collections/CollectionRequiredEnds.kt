@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

public fun <T> Iterable<T>.first(): T {
    if (this is List<*>) return (this as List<T>).first()
    val iterator = this.iterator()
    if (!iterator.hasNext()) throw NoSuchElementException("Collection is empty.")
    return iterator.next()
}

public fun <T> List<T>.first(): T {
    if (this.isEmpty()) throw NoSuchElementException("List is empty.")
    return this[0]
}

public fun <T> Iterable<T>.last(): T {
    if (this is List<*>) return (this as List<T>).last()
    val iterator = this.iterator()
    if (!iterator.hasNext()) throw NoSuchElementException("Collection is empty.")
    var result = iterator.next()
    while (iterator.hasNext()) result = iterator.next()
    return result
}

public fun <T> List<T>.last(): T {
    if (this.isEmpty()) throw NoSuchElementException("List is empty.")
    return this[this.size - 1]
}
