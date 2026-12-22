package kotlin.collections

public operator fun <K, V> Map<out K, V>.plus(pairs: Iterable<Pair<K, V>>): Map<K, V> {
    if (isEmpty()) return pairs.toMap()
    val result = toMutableMap()
    for (pair in pairs) result.put(pair.first, pair.second)
    return result
}

public operator fun <K, V> Map<out K, V>.plus(pairs: Array<out Pair<K, V>>): Map<K, V> {
    if (isEmpty()) return pairs.toMap()
    val result = toMutableMap()
    for (pair in pairs) result.put(pair.first, pair.second)
    return result
}

public operator fun <K, V> Map<out K, V>.plus(pairs: Sequence<Pair<K, V>>): Map<K, V> {
    val result = toMutableMap()
    for (pair in pairs) result.put(pair.first, pair.second)
    return if (result.size <= 1) result.toMap() else result
}
