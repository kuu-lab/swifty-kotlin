package kotlin.collections

@SinceKotlin("1.7")
@kotlin.jvm.JvmName("minOrThrow")
@Suppress("CONFLICTING_OVERLOADS")
public fun <T : Comparable<@kotlin.jvm.JvmWildcard T>> Array<out T>.min(): T {
    val length = size
    if (length == 0) throw NoSuchElementException()
    var best = this[0]
    var index = 1
    while (index < length) {
        val element = this[index]
        if (best > element) best = element
        index++
    }
    return best
}

@SinceKotlin("1.7")
@kotlin.jvm.JvmName("maxOrThrow")
@Suppress("CONFLICTING_OVERLOADS")
public fun <T : Comparable<@kotlin.jvm.JvmWildcard T>> Array<out T>.max(): T {
    val length = size
    if (length == 0) throw NoSuchElementException()
    var best = this[0]
    var index = 1
    while (index < length) {
        val element = this[index]
        if (best < element) best = element
        index++
    }
    return best
}

@SinceKotlin("1.7")
@kotlin.jvm.JvmName("maxByOrThrow")
public inline fun <T, R : Comparable<@kotlin.jvm.JvmWildcard R>> Array<out T>.maxBy(selector: (T) -> R): T {
    val sz = size
    if (sz == 0) throw NoSuchElementException()
    var bestElem = this[0]
    // Kotlin skips the selector when there is only one element.
    if (sz == 1) return bestElem
    var bestKey = selector(bestElem)
    var index = 1
    while (index < sz) {
        val elem = this[index]
        val key = selector(elem)
        if (bestKey < key) {
            bestElem = elem
            bestKey = key
        }
        index++
    }
    return bestElem
}
