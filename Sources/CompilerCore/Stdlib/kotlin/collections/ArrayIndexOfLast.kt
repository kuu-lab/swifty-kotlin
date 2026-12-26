@file:kotlin.jvm.JvmName("ArraysKt")

package kotlin.collections

public inline fun <T> Array<out T>.indexOfLast(predicate: (T) -> Boolean): Int {
    var i = size - 1
    while (i >= 0) {
        if (predicate(this[i])) return i
        i--
    }
    return -1
}
