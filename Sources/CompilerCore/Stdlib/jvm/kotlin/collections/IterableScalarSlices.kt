@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

public fun <T> Iterable<T>.take(n: Int): List<T> {
    if (n < 0) throw IllegalArgumentException("Requested element count $n is less than zero.")
    if (n == 0) return emptyList<T>()
    if (this is Collection<*>) {
        if (n >= this.size) return toList()
        if (n == 1) return listOf(first())
    }
    val result = java.util.ArrayList<T>(n)
    var remaining = n
    for (element in this) {
        result.add(element)
        remaining--
        if (remaining == 0) break
    }
    if (result.size == 0) return emptyList<T>()
    if (result.size == 1) return listOf(result[0])
    return result
}

public fun <T> Iterable<T>.drop(n: Int): List<T> {
    if (n < 0) throw IllegalArgumentException("Requested element count $n is less than zero.")
    if (n == 0) return toList()
    val result: java.util.ArrayList<T>
    if (this is Collection<*>) {
        val resultSize = this.size - n
        if (resultSize <= 0) return emptyList<T>()
        if (resultSize == 1) return listOf(last())
        result = java.util.ArrayList<T>(resultSize)
        if (this is List<T>) {
            if (this is java.util.RandomAccess) {
                for (index in n until this.size) result.add(this[index])
            } else {
                val cursor = this.listIterator(n)
                while (cursor.hasNext()) result.add(cursor.next())
            }
            return result
        }
    } else {
        result = java.util.ArrayList<T>()
    }
    var remaining = n
    for (element in this) {
        if (remaining == 0) result.add(element) else remaining--
    }
    if (result.size == 0) return emptyList<T>()
    if (result.size == 1) return listOf(result[0])
    return result
}
