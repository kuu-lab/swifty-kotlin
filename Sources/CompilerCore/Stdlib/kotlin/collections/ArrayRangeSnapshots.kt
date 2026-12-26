package kotlin.collections

// JVM `Array.slice` is `copyOfRange(start, endInclusive + 1).asList()`:
// it materializes a copy (not a view) and its bounds errors come from the
// copyOfRange checks.
public fun <T> Array<out T>.slice(indices: IntRange): List<T> {
    if (indices.isEmpty()) return emptyList()
    @Suppress("UNCHECKED_CAST")
    return (this as Array<T>).copyOfRange(indices.start, indices.endInclusive + 1).asList()
}

@Suppress("UNCHECKED_CAST")
public fun <T> Array<T>.sliceArray(indices: IntRange): Array<T> {
    if (indices.start > indices.endInclusive) return copyOfRange(0, 0)
    val result = copyOfRange(indices.start, indices.endInclusive + 1)
    return result as Array<T>
}
