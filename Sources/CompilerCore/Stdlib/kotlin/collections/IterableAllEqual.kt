@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

@SinceKotlin("2.4")
@ExperimentalStdlibApi
public fun <T> Iterable<T>.allEqual(): Boolean {
    val elements = iterator()
    if (!elements.hasNext()) return true
    val first = elements.next()
    while (elements.hasNext()) {
        if (first != elements.next()) return false
    }
    return true
}

@SinceKotlin("2.4")
@ExperimentalStdlibApi
public inline fun <T, K> Iterable<T>.allEqualBy(selector: (T) -> K): Boolean {
    val elements = iterator()
    if (!elements.hasNext()) return true
    var element = elements.next()
    if (!elements.hasNext()) return true

    var firstKey: K? = null
    var isFirst = true
    while (true) {
        val key = selector(element)
        if (isFirst) {
            firstKey = key
            isFirst = false
        } else if (firstKey != key) {
            return false
        }
        if (!elements.hasNext()) break
        element = elements.next()
    }
    return true
}
