package kotlin.sequences

public fun <T> Sequence<T>.toSortedSet(comparator: Comparator<in T>): java.util.SortedSet<T> {
    val result = java.util.TreeSet<T>(comparator)
    val destination: MutableCollection<T> = result
    val iterator = this.iterator()
    while (iterator.hasNext()) destination.add(iterator.next())
    return result
}
