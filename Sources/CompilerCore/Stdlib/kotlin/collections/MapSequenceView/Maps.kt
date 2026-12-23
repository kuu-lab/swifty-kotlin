package kotlin.collections

public fun <K, V> Map<out K, V>.asSequence(): Sequence<Map.Entry<K, V>> {
    val source = entries
    return object : Sequence<Map.Entry<K, V>> {
        override fun iterator(): Iterator<Map.Entry<K, V>> = source.iterator()
    }
}
