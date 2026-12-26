package kotlin.sequences

public fun <T> Sequence<T>.toHashSet(): HashSet<T> {
    val result = HashSet<T>()
    val destination: MutableCollection<T> = result
    val iterator = this.iterator()
    while (iterator.hasNext()) destination.add(iterator.next())
    return result
}
