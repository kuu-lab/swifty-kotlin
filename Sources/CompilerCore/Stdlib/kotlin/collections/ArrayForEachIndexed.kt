@file:kotlin.jvm.JvmName("ArraysKt")

package kotlin.collections

public inline fun <T> Array<out T>.forEachIndexed(action: (Int, T) -> Unit) {
    var index = 0
    for (element in this) action(index++, element)
}
