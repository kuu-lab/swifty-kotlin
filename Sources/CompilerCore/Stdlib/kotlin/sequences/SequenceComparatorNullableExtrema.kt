@file:kotlin.jvm.JvmName("SequencesKt")

package kotlin.sequences

public fun <T> Sequence<T>.minWithOrNull(comparator: Comparator<in T>): T? {
    val iterator = iterator()
    if (!iterator.hasNext()) return null
    var best = iterator.next()
    while (iterator.hasNext()) {
        val elem = iterator.next()
        if (comparator.compare(best, elem) > 0) best = elem
    }
    return best
}

public fun <T> Sequence<T>.maxWithOrNull(comparator: Comparator<in T>): T? {
    val iterator = iterator()
    if (!iterator.hasNext()) return null
    var best = iterator.next()
    while (iterator.hasNext()) {
        val elem = iterator.next()
        if (comparator.compare(best, elem) < 0) best = elem
    }
    return best
}
