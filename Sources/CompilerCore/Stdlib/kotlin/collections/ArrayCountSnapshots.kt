package kotlin.collections

public fun <T> Array<out T>.take(n: Int): List<T> {
    require(n >= 0) { "Requested element count $n is less than zero." }
    val count = if (n < size) n else size
    if (count == 0) return emptyList()
    if (count == 1) return listOf(this[0])
    @Suppress("UNCHECKED_CAST")
    return (this as Array<T>).copyOfRange(0, count).asList()
}

public fun <T> Array<out T>.takeLast(n: Int): List<T> {
    require(n >= 0) { "Requested element count $n is less than zero." }
    val length = size
    val count = if (n < length) n else length
    if (count == 0) return emptyList()
    if (count == 1) return listOf(this[length - 1])
    @Suppress("UNCHECKED_CAST")
    return (this as Array<T>).copyOfRange(length - count, length).asList()
}

public fun <T> Array<out T>.drop(n: Int): List<T> {
    require(n >= 0) { "Requested element count $n is less than zero." }
    return takeLast((size - n).coerceAtLeast(0))
}

public fun <T> Array<out T>.dropLast(n: Int): List<T> {
    require(n >= 0) { "Requested element count $n is less than zero." }
    return take((size - n).coerceAtLeast(0))
}
