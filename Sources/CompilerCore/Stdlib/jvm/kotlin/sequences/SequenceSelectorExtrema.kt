@file:kotlin.jvm.JvmName("SequencesKt")
package kotlin.sequences

@kotlin.jvm.JvmName("maxByOrThrow")
public inline fun <T, R : Comparable<R>> Sequence<T>.maxBy(selector: (T) -> R): T {
    val iterator = iterator()
    if (!iterator.hasNext()) throw NoSuchElementException()
    var best = iterator.next()
    if (!iterator.hasNext()) return best
    var bestKey = selector(best)
    do {
        val candidate = iterator.next()
        val key = selector(candidate)
        if (bestKey < key) {
            best = candidate
            bestKey = key
        }
    } while (iterator.hasNext())
    return best
}

@kotlin.jvm.JvmName("minByOrThrow")
public inline fun <T, R : Comparable<R>> Sequence<T>.minBy(selector: (T) -> R): T {
    val iterator = iterator()
    if (!iterator.hasNext()) throw NoSuchElementException()
    var best = iterator.next()
    if (!iterator.hasNext()) return best
    var bestKey = selector(best)
    do {
        val candidate = iterator.next()
        val key = selector(candidate)
        if (key < bestKey) {
            best = candidate
            bestKey = key
        }
    } while (iterator.hasNext())
    return best
}

public inline fun <T, R : Comparable<R>> Sequence<T>.maxByOrNull(selector: (T) -> R): T? {
    val iterator = iterator()
    if (!iterator.hasNext()) return null
    var best = iterator.next()
    if (!iterator.hasNext()) return best
    var bestKey = selector(best)
    do {
        val candidate = iterator.next()
        val key = selector(candidate)
        if (bestKey < key) {
            best = candidate
            bestKey = key
        }
    } while (iterator.hasNext())
    return best
}

public inline fun <T, R : Comparable<R>> Sequence<T>.minByOrNull(selector: (T) -> R): T? {
    val iterator = iterator()
    if (!iterator.hasNext()) return null
    var best = iterator.next()
    if (!iterator.hasNext()) return best
    var bestKey = selector(best)
    do {
        val candidate = iterator.next()
        val key = selector(candidate)
        if (key < bestKey) {
            best = candidate
            bestKey = key
        }
    } while (iterator.hasNext())
    return best
}
