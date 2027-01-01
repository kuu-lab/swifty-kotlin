@file:kotlin.jvm.JvmName("MapsKt")

package kotlin.collections

public fun <K, V> Iterable<Pair<K, V>>.toMap(): Map<K, V> {
    if (this is Collection<*>) {
        if (this.size == 0) return emptyMap<K, V>()
        if (this.size == 1) {
            val pair = if (this is List<*>) this[0] as Pair<K, V> else this.iterator().next()
            return mapOf(pair)
        }
    }
    val result = mutableMapOf<K, V>()
    var lastPair: Pair<K, V>? = null
    for (pair in this) { result[pair.first] = pair.second; lastPair = pair }
    if (this is Collection<*>) return result
    if (result.size == 0) return emptyMap<K, V>()
    if (result.size == 1) return mapOf(Pair(result.keys.iterator().next(), lastPair!!.second))
    return result
}

public fun <K, V, M : MutableMap<in K, in V>> Array<out Pair<K, V>>.toMap(destination: M): M {
    for (pair in this) destination.put(pair.first, pair.second)
    return destination
}

public fun <K, V, M : MutableMap<in K, in V>> Iterable<Pair<K, V>>.toMap(destination: M): M {
    for (pair in this) destination.put(pair.first, pair.second)
    return destination
}

public fun <K, V, C : MutableMap<in K, in V>> Map<out K, V>.toMap(destination: C): C {
    destination.putAll(this)
    return destination
}

public fun <K, V, M : MutableMap<in K, in V>> Sequence<Pair<K, V>>.toMap(destination: M): M {
    for (pair in this) destination.put(pair.first, pair.second)
    return destination
}
