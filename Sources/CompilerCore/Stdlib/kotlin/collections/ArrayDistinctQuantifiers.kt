package kotlin.collections

@SinceKotlin("2.4")
@ExperimentalStdlibApi
public fun <T> Array<out T>.allDistinct(): Boolean {
    val length = size
    if (length < 2) return true
    val seen = HashSet<T>()
    var index = 0
    while (index < length) {
        if (!seen.add(this[index])) return false
        index++
    }
    return true
}

@SinceKotlin("2.4")
@ExperimentalStdlibApi
public inline fun <T, K> Array<out T>.allDistinctBy(selector: (T) -> K): Boolean {
    val length = size
    if (length < 2) return true
    val seen = HashSet<K>()
    var index = 0
    while (index < length) {
        if (!seen.add(selector(this[index]))) return false
        index++
    }
    return true
}
