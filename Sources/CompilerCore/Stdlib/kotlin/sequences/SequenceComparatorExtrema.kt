package kotlin.sequences

@SinceKotlin("1.7")
@kotlin.jvm.JvmName("minWithOrThrow")
@Suppress("CONFLICTING_OVERLOADS")
public fun <T> Sequence<T>.minWith(comparator: Comparator<in T>): T {
    val iterator = iterator()
    if (!iterator.hasNext()) throw NoSuchElementException()
    var best = iterator.next()
    while (iterator.hasNext()) {
        val elem = iterator.next()
        if (comparator.compare(best, elem) > 0) best = elem
    }
    return best
}

@SinceKotlin("1.7")
@kotlin.jvm.JvmName("maxWithOrThrow")
@Suppress("CONFLICTING_OVERLOADS")
public fun <T> Sequence<T>.maxWith(comparator: Comparator<in T>): T {
    val iterator = iterator()
    if (!iterator.hasNext()) throw NoSuchElementException()
    var best = iterator.next()
    while (iterator.hasNext()) {
        val elem = iterator.next()
        if (comparator.compare(best, elem) < 0) best = elem
    }
    return best
}
