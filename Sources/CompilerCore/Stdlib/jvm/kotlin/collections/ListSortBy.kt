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
    java.util.Collections.sort<T>(this, object : java.util.Comparator<T> {
        override fun compare(first: T, second: T): Int {
            val secondKey = selector(second)
            val firstKey = selector(first)
            if (firstKey == null) return if (secondKey == null) 0 else 1
            if (secondKey == null) return -1
            return secondKey.compareTo(firstKey)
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
