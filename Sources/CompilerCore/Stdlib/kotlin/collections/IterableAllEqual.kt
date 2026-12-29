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
    val first = elements.next()
    if (!elements.hasNext()) return true

    val firstKey: K? = selector(first)
    while (elements.hasNext()) {
        val key = selector(elements.next())
        if (firstKey != key) return false
    }
    return true
}
