@file:kotlin.jvm.JvmName("MapsKt")

package kotlin.collections

public inline fun <K, V, R> Map<out K, V>.map(transform: (Map.Entry<K, V>) -> R): List<R> {
    val result = java.util.ArrayList<R>(size)
    for (entry in this) {
        result.add(transform(entry))
    }
    return result
}

public inline fun <K, V> Map<out K, V>.filter(predicate: (Map.Entry<K, V>) -> Boolean): Map<K, V> {
    val result = mutableMapOf<K, V>()
    for (entry in this.entries) {
        if (predicate(entry)) result[entry.key] = entry.value
    }
    return result
}

public inline fun <K, V> Map<out K, V>.filterNot(
    predicate: (Map.Entry<@kotlin.jvm.JvmWildcard K, @kotlin.jvm.JvmWildcard V>) -> @kotlin.jvm.JvmSuppressWildcards Boolean
): Map<K, V> {
    val result = java.util.LinkedHashMap<K, V>()
    for (entry in this.entries) {
        if (!predicate(entry)) result.put(entry.key, entry.value)
    }
    return result
}

public inline fun <K, V> Map<out K, V>.filterKeys(predicate: (K) -> @kotlin.jvm.JvmSuppressWildcards Boolean): Map<K, V> {
    val result = java.util.LinkedHashMap<K, V>()
    for (entry in this.entries) {
        if (predicate(entry.key)) result.put(entry.key, entry.value)
    }
    return result
}

public inline fun <K, V> Map<out K, V>.filterValues(predicate: (V) -> @kotlin.jvm.JvmSuppressWildcards Boolean): Map<K, V> {
    val result = java.util.LinkedHashMap<K, V>()
    for (entry in this.entries) {
        if (predicate(entry.value)) result.put(entry.key, entry.value)
    }
    return result
}
