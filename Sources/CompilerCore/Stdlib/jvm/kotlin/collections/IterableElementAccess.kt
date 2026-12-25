@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

public fun <T> Iterable<T>.elementAt(index: Int): T {
    if (this is List<*>) {
        if (index < 0 || index >= this.size) {
            throw IndexOutOfBoundsException("Index $index out of bounds for length ${this.size}")
        }
        return this[index] as T
    }
    return elementAtOrElse(index) {
        throw IndexOutOfBoundsException("Collection doesn't contain element at index $index.")
    }
}

public fun <T> Iterable<T>.elementAtOrElse(index: Int, defaultValue: (Int) -> T): T {
    if (this is List<*>) {
        if (index >= 0 && index < this.size) return this[index] as T
        return defaultValue(index)
    }
    if (index < 0) return defaultValue(index)
    val iterator = iterator()
    var count = 0
    while (iterator.hasNext()) {
        val element = iterator.next()
        if (index == count++) return element
    }
    return defaultValue(index)
}

public fun <T> Iterable<T>.elementAtOrNull(index: Int): T? {
    if (this is List<*>) {
        if (index >= 0 && index < this.size) return this[index] as T
        return null
    }
    if (index < 0) return null
    val iterator = iterator()
    var count = 0
    while (iterator.hasNext()) {
        val element = iterator.next()
        if (index == count++) return element
    }
    return null
}
