package kotlin.collections

@SinceKotlin("2.4")
@ExperimentalStdlibApi
public fun <T> Iterable<T>.allDistinct(): Boolean {
    val elements = iterator()
    if (!elements.hasNext()) return true
    val first = elements.next()
    if (!elements.hasNext()) return true

    val seen = HashSet<T>()
    seen.add(first)
    do {
        if (!seen.add(elements.next())) return false
    } while (elements.hasNext())
    return true
}

@SinceKotlin("2.4")
@ExperimentalStdlibApi
public inline fun <T, K> Iterable<T>.allDistinctBy(selector: (T) -> K): Boolean {
    val elements = iterator()
    if (!elements.hasNext()) return true
    var element = elements.next()
    if (!elements.hasNext()) return true

    val seen = HashSet<K>()
    while (true) {
        if (!seen.add(selector(element))) return false
        if (!elements.hasNext()) break
        element = elements.next()
    }
    return true
}
