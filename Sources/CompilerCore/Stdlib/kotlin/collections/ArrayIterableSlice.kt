package kotlin.collections

public fun <T> Array<out T>.slice(indices: Iterable<Int>): List<T> {
    val capacity = if (indices is Collection<*>) indices.size else 10
    if (capacity == 0) return emptyList()
    val result = ArrayList<T>(capacity)
    val iterator = indices.iterator()
    while (iterator.hasNext()) result.add(this[iterator.next()])
    return result
}
