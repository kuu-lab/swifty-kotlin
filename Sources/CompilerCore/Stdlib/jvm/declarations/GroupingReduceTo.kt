package kotlin.collections

@Suppress("UNCHECKED_CAST")
public inline fun <S, T : S, K, M : MutableMap<in K, S>> Grouping<T, K>.reduceTo(
    destination: M,
    operation: (K, S, T) -> S
): M {
    val map: MutableMap<in K, S> = destination
    val iterator = this.sourceIterator()
    while (iterator.hasNext()) {
        val element = iterator.next()
        val key = this.keyOf(element)
        val current = map[key]
        val accumulator: S = if (current == null && !map.containsKey(key)) {
            element as S
        } else {
            operation(key, current as S, element)
        }
        map[key] = accumulator
    }
    return destination
}
