@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

public fun <T> List<T>.slice(indices: IntRange): List<T> {
    if (indices.isEmpty()) return emptyList()
    return subList(indices.first, indices.last + 1).toList()
}

public fun <T> List<T>.takeLast(n: Int): List<T> {
    if (n < 0) throw IllegalArgumentException("Requested element count $n is less than zero.")
    if (n == 0) return emptyList<T>()
    val count = size
    if (n >= count) return toList()
    if (n == 1) return listOf(last())
    val result = java.util.ArrayList<T>(n)
    if (this is java.util.RandomAccess) {
        for (index in count - n until count) result.add(this[index])
    } else {
        val cursor = listIterator(count - n)
        while (cursor.hasNext()) result.add(cursor.next())
    }
    return result
}

public fun <T> List<T>.dropLast(n: Int): List<T> {
    if (n < 0) throw IllegalArgumentException("Requested element count $n is less than zero.")
    if (n == 0) return this.toList()
    return take((size - n).coerceAtLeast(0))
}

public fun <T> List<T>.getOrNull(index: Int): T? = if (index >= 0 && index < size) this[index] else null
