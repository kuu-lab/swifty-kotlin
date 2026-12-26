package kotlin.collections

public fun <K, V> MutableMap<in K, in V>.putAll(pairs: Iterable<Pair<K, V>>): Unit {
    for (pair in pairs) put(pair.first, pair.second)
}

public fun <K, V> MutableMap<in K, in V>.putAll(pairs: Sequence<Pair<K, V>>): Unit {
    for (pair in pairs) put(pair.first, pair.second)
}

public fun <K, V> MutableMap<in K, in V>.putAll(pairs: Array<out Pair<K, V>>): Unit {
    for (pair in pairs) put(pair.first, pair.second)
}
