@file:kotlin.jvm.JvmName("ArraysKt")
package kotlin.collections

@kotlin.internal.InlineOnly
inline fun <T> Array<out T>.findLast(predicate: (T) -> Boolean): T? {
    var index = size - 1
    while (index >= 0) {
        val element = this[index]
        if (predicate(element)) return element
        index--
    }
    return null
}
