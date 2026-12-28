package kotlin.collections

@kotlin.internal.InlineOnly
public inline fun <K, V> Map<out K, V>.count(): Int {
    return this.size
}

public inline fun <K, V> Map<out K, V>.count(predicate: (Map.Entry<K, V>) -> Boolean): Int {
    if (isEmpty()) return 0
    var count = 0
    for (entry in this.entries) {
        if (predicate(entry)) count++
    }
    return count
}
