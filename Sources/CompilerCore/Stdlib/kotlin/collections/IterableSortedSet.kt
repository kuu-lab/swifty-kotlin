@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

public fun <T : Comparable<T>> Iterable<T>.toSortedSet(): java.util.SortedSet<T> {
    val result = java.util.TreeSet<T>()
    for (element in this) result.add(element)
    return result
}

public fun <T> Iterable<T>.toSortedSet(comparator: Comparator<in T>): java.util.SortedSet<T> {
    val result = java.util.TreeSet<T>(comparator)
    for (element in this) result.add(element)
    return result
}
