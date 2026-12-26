package kotlin.sequences

@SinceKotlin("1.3")
@IgnorableReturnValue
public inline fun <K, V, M : MutableMap<in K, in V>> Sequence<K>.associateWithTo(
    destination: M,
    valueSelector: (K) -> V
): M {
    val iterator = this.iterator()
    while (iterator.hasNext()) {
        val element = iterator.next()
        destination.put(element, valueSelector(element))
    }
    return destination
}
