package kotlin.collections

// Keep the JVM generic Signature of these public overloads compatible with
// Kotlin/JVM, including covariant Pair arguments nested inside the container.
public operator fun <K, V> Map<out K, V>.plus(pairs: Iterable<@kotlin.jvm.JvmWildcard Pair<K, V>>): Map<K, V> {
    if (isEmpty()) return pairs.toMap()
    val result = toMutableMap()
    for (pair in pairs) result.put(pair.first, pair.second)
    return result
}

public operator fun <K, V> Map<out K, V>.plus(pairs: Array<out @kotlin.jvm.JvmSuppressWildcards(false) Pair<K, V>>): Map<K, V> {
    if (isEmpty()) return pairs.toMap()
    val result = toMutableMap()
    for (pair in pairs) result.put(pair.first, pair.second)
    return result
}

public operator fun <K, V> Map<out K, V>.plus(pairs: Sequence<@kotlin.jvm.JvmWildcard Pair<K, V>>): Map<K, V> {
    val result = toMutableMap()
    for (pair in pairs) result.put(pair.first, pair.second)
    return if (result.size <= 1) result.toMap() else result
}
