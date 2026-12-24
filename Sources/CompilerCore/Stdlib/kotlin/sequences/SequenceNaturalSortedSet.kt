package kotlin.sequences

public fun <T : Comparable<@kotlin.jvm.JvmWildcard T>> Sequence<T>.toSortedSet(): java.util.SortedSet<T> {
    val result = java.util.TreeSet<T>()
    val destination: MutableCollection<T> = result
    val iterator = this.iterator()
    while (iterator.hasNext()) destination.add(iterator.next())
    return result
}
