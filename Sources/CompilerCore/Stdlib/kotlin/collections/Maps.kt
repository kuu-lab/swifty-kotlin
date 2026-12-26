package kotlin.collections

public inline fun <K, V, R, M : MutableMap<in R, in V>> Map<out K, V>.mapKeysTo(
    destination: M,
    transform: (Map.Entry<K, V>) -> R
): M {
    for (entry in this.entries) {
        destination.put(transform(entry), entry.value)
    }
    return destination
}

public inline fun <K, V, R, M : MutableMap<in K, in R>> Map<out K, V>.mapValuesTo(
    destination: M,
    transform: (Map.Entry<K, V>) -> R
): M {
    for (entry in this.entries) {
        destination.put(entry.key, transform(entry))
    }
    return destination
}
