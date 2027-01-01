@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

import kotlin.comparisons.compareValues

public inline fun <T, K : Comparable<K>> List<T>.binarySearchBy(
    key: K?,
    fromIndex: Int = 0,
    toIndex: Int = size,
    crossinline selector: (T) -> K?
): Int = binarySearch(fromIndex, toIndex) { compareValues(selector(it), key) }

public fun <T> List<T>.binarySearch(
    fromIndex: Int = 0, toIndex: Int = size, comparison: (T) -> Int
): Int {
    val listSize = size
    if (fromIndex > toIndex) throw IllegalArgumentException("fromIndex ($fromIndex) is greater than toIndex ($toIndex).")
    if (fromIndex < 0) throw IndexOutOfBoundsException("fromIndex ($fromIndex) is less than zero.")
    if (toIndex > listSize) throw IndexOutOfBoundsException("toIndex ($toIndex) is greater than size ($listSize).")
    var low = fromIndex
    var high = toIndex - 1
    while (low <= high) {
        val middle = (low + high) ushr 1
        val order = comparison(this[middle])
        if (order < 0) low = middle + 1
        else if (order > 0) high = middle - 1
        else return middle
    }
    return -low - 1
}

public fun <T> List<T>.binarySearch(
    element: T,
    comparator: Comparator<in T>,
    fromIndex: Int = 0,
    toIndex: Int = size
): Int = binarySearch(fromIndex, toIndex) { comparator.compare(it, element) }
