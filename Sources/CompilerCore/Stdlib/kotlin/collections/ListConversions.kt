package kotlin.collections

public fun <T> List<T>?.orEmpty(): List<T> = this ?: emptyList<T>()

public fun <T> List<T>.toSet(): Set<T> {
    val count = size
    if (count == 0) return emptySet()
    if (count == 1) return setOf(this[0])
    val result = mutableSetOf<T>()
    for (element in this) result.add(element)
    return result
}

@Suppress("UNCHECKED_CAST")
public fun <K, V> List<Pair<K, V>>.toMap(): Map<K, V> {
    if (size == 0) return emptyMap()
    if (size == 1) return mapOf(this[0])
    val result = mutableMapOf<K, V>()
    for (entry in this) result[entry.first] = entry.second
    return result as Map<K, V>
}

// Extension properties with generic receivers are not accepted by the bundled
// parser. Zero-argument functions participate in property-style member lookup.
public fun <T> List<T>.lastIndex(): Int = size - 1

public fun <T> List<T>.indices(): IntRange = 0..lastIndex()
