package kotlin.sequences

@IgnorableReturnValue
public fun <T, C : MutableCollection<in T>> Sequence<T>.toCollection(destination: C): C {
    val iterator = this.iterator()
    while (iterator.hasNext()) destination.add(iterator.next())
    return destination
}
