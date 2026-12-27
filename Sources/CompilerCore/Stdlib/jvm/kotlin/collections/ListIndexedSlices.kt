@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

public fun <T> List<T>.slice(indices: IntRange): List<T> {
    if (indices.isEmpty()) return emptyList()
    return subList(indices.first, indices.last + 1).toList()
}

public fun <T> List<T>.takeLast(n: Int): List<T> {
    if (n < 0) throw IllegalArgumentException("Requested element count $n is less than zero.")
    if (n == 0) return emptyList<T>()
    val values = this.toList()
    val start = if (n >= values.size) 0 else values.size - n
    if (start == 0) return values
    val result = mutableListOf<T>()
    var index = start
    while (index < values.size) {
        result.add(values[index])
        index++
    }
    return result
}

public fun <T> List<T>.dropLast(n: Int): List<T> {
    if (n < 0) throw IllegalArgumentException("Requested element count $n is less than zero.")
    if (n == 0) return this.toList()
    return take((size - n).coerceAtLeast(0))
}

public fun <T> List<T>.getOrNull(index: Int): T? = if (index >= 0 && index < size) this[index] else null
