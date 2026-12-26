@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

public operator fun <T> Iterable<T>.contains(element: T): Boolean {
    @Suppress("UNCHECKED_CAST")
    if (this is Collection<*>) return (this as Collection<T>).contains(element)
    for (value in this) if (value == element) return true
    return false
}

public fun <T> Iterable<T>.indexOf(element: T): Int {
    if (this is List<T>) return this.indexOf(element)
    var index = 0
    for (item in this) {
        if (index < 0) throw ArithmeticException("Index overflow has happened.")
        if (item == element) return index
        index++
    }
    return -1
}

public fun <@kotlin.internal.OnlyInputTypes T> Iterable<T>.lastIndexOf(element: T): Int {
    if (this is List<T>) return this.lastIndexOf(element)
    var lastIndex = -1
    var index = 0
    for (item in this) {
        if (index < 0) throw ArithmeticException("Index overflow has happened.")
        if (element == item) lastIndex = index
        index++
    }
    return lastIndex
}
