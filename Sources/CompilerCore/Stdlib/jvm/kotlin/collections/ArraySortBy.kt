@file:kotlin.jvm.JvmName("ArraysKt")

package kotlin.collections

import kotlin.comparisons.compareValues

public inline fun <T, R : Comparable<R>> Array<out T>.sortBy(crossinline selector: (T) -> R?) {
    @Suppress("UNCHECKED_CAST")
    val array = this as Array<T>
    java.util.Arrays.sort<T>(array, 0, array.size, object : java.util.Comparator<T> {
        override fun compare(first: T, second: T): Int {
            return compareValues(selector(first), selector(second))
        }
    })
}

public inline fun <T, R : Comparable<R>> Array<out T>.sortedByDescending(crossinline selector: (T) -> R?): List<T> {
    if (isEmpty()) return asList()
    @Suppress("UNCHECKED_CAST")
    val result = java.util.Arrays.copyOf(this, size) as Array<T>
    java.util.Arrays.sort<T>(result, 0, result.size, object : java.util.Comparator<T> {
        override fun compare(first: T, second: T): Int {
            return compareValues(selector(second), selector(first))
        }
    })
    return result.asList()
}
