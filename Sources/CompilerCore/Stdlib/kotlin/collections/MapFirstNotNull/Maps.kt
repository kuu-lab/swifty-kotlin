package kotlin.collections

@SinceKotlin("1.5")
@kotlin.internal.InlineOnly
public inline fun <K, V, R : Any> Map<out K, V>.firstNotNullOf(
    transform: (Map.Entry<K, V>) -> R?
): R {
    for (entry in this.entries) {
        val result = transform(entry)
        if (result != null) return result
    }
    throw NoSuchElementException("No element of the map was transformed to a non-null value.")
}

@SinceKotlin("1.5")
@kotlin.internal.InlineOnly
public inline fun <K, V, R : Any> Map<out K, V>.firstNotNullOfOrNull(
    transform: (Map.Entry<K, V>) -> R?
): R? {
    for (entry in this.entries) {
        val result = transform(entry)
        if (result != null) return result
    }
    return null
}
