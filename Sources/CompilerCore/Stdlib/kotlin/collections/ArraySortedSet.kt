@file:kotlin.jvm.JvmName("ArraysKt")

package kotlin.collections

public fun <T : Comparable<T>> Array<out T>.toSortedSet(): java.util.SortedSet<T> =
    asIterable().toSortedSet()

public fun <T> Array<out T>.toSortedSet(comparator: Comparator<in T>): java.util.SortedSet<T> =
    asIterable().toSortedSet(comparator)
