@file:kotlin.jvm.JvmName("SequencesKt")
package kotlin.sequences

public operator fun <T> Sequence<T>.contains(element: T): Boolean {
    for (candidate in this) if (candidate == element) return true
    return false
}

public fun <@kotlin.internal.OnlyInputTypes T> Sequence<T>.indexOf(element: T): Int {
    var index = 0
    for (item in this) {
        if (index < 0) throw ArithmeticException("Index overflow has happened.")
        if (element == item) return index
        index++
    }
    return -1
}

public fun <@kotlin.internal.OnlyInputTypes T> Sequence<T>.lastIndexOf(element: T): Int {
    var lastIndex = -1
    var index = 0
    for (item in this) {
        if (index < 0) throw ArithmeticException("Index overflow has happened.")
        if (element == item) lastIndex = index
        index++
    }
    return lastIndex
}
