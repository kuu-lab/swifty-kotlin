@file:kotlin.jvm.JvmName("ArraysKt")

package kotlin.collections

@SinceKotlin("2.4")
@ExperimentalStdlibApi
public fun <T> Array<out T>.allEqual(): Boolean {
    val length = size
    if (length < 2) return true
    val first = this[0]
    var index = 1
    while (index < length) {
        if (first != this[index]) return false
        index++
    }
    return true
}

@SinceKotlin("2.4")
@ExperimentalStdlibApi
public inline fun <T, K> Array<out T>.allEqualBy(selector: (T) -> K): Boolean {
    val length = size
    if (length < 2) return true
    var firstKey: K? = null
    var index = 0
    while (index < length) {
        val key = selector(this[index])
        if (index == 0) {
            firstKey = key
        } else if (firstKey != key) {
            return false
        }
        index++
    }
    return true
}
