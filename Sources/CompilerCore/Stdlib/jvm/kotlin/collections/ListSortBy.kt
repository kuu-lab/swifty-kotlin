@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

import kotlin.comparisons.compareValues

public inline fun <T, R : Comparable<R>> MutableList<T>.sortBy(crossinline selector: (T) -> R?) {
    if (size <= 1) return
    this.sortWith(object : java.util.Comparator<T> {
        override fun compare(first: T, second: T): Int {
            return compareValues(selector(first), selector(second))
        }
    })
}

public inline fun <T, R : Comparable<R>> MutableList<T>.sortByDescending(crossinline selector: (T) -> R?) {
    if (size <= 1) return
    this.sortWith(object : java.util.Comparator<T> {
        override fun compare(first: T, second: T): Int {
            return kotlin.comparisons.compareValues(selector(second), selector(first))
        }
    })
}

public inline fun <T, R : Comparable<R>> Iterable<T>.sortedBy(crossinline selector: (T) -> R?): List<T> {
    val result = toMutableList()
    if (result.size <= 1) return result.toList()
    result.sortBy(selector)
    return result
}

public inline fun <T, R : Comparable<R>> Iterable<T>.sortedByDescending(crossinline selector: (T) -> R?): List<T> {
    val result = toMutableList()
    if (result.size <= 1) return result.toList()
    result.sortByDescending(selector)
    return result
}
