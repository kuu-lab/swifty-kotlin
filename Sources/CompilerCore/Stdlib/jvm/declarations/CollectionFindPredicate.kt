package kotlin.collections

public inline fun <T> Iterable<T>.find(predicate: (T) -> Boolean): T? {
    for (element in this) if (predicate(element)) return element
    return null
}
