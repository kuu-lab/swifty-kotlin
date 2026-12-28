package kotlin.collections

// NOTE: This List<T> extension returns a snapshot copy. MutableList.subList is
// declared as an external member and is routed to kk_list_subList, which
// provides a live view for runtime-backed mutable lists.

public fun <T> List<T>.take(n: Int): List<T> {
    require(n >= 0) { "Requested element count $n is less than zero." }
    if (n == 0) return emptyList()
    if (n >= size) return toList()
    if (n == 1) return listOf(first())
    val result = mutableListOf<T>()
    var i = 0
    while (i < n) {
        result.add(this[i])
        i++
    }
    return result
}

public fun <T> List<T>.takeLast(n: Int): List<T> {
    require(n >= 0) { "Requested element count $n is less than zero." }
    if (n == 0) return emptyList()
    if (n >= size) return toList()
    if (n == 1) return listOf(last())
    val result = mutableListOf<T>()
    var i = size - n
    while (i < size) {
        result.add(this[i])
        i++
    }
    return result
}

public inline fun <T> List<T>.takeWhile(predicate: (T) -> Boolean): List<T> {
    val result = mutableListOf<T>()
    for (element in this) {
        if (!predicate(element)) break
        result.add(element)
    }
    return result
}

public fun <T> List<T>.drop(n: Int): List<T> {
    require(n >= 0) { "Requested element count $n is less than zero." }
    if (n >= size) return emptyList()
    if (n == 0) return toList()
    return subList(n, size)
}

public fun <T> List<T>.dropLast(n: Int): List<T> {
    require(n >= 0) { "Requested element count $n is less than zero." }
    if (n >= size) return emptyList()
    if (n == 0) return toList()
    return subList(0, size - n)
}

public inline fun <T> List<T>.dropWhile(predicate: (T) -> Boolean): List<T> {
    var yielding = false
    val result = mutableListOf<T>()
    for (element in this) {
        if (yielding) {
            result.add(element)
        } else if (!predicate(element)) {
            result.add(element)
            yielding = true
        }
    }
    return result
}

public inline fun <T> List<T>.dropLastWhile(predicate: (T) -> Boolean): List<T> {
    if (!isEmpty()) {
        val iterator = listIterator(size)
        while (iterator.hasPrevious()) {
            if (!predicate(iterator.previous())) {
                return take(iterator.nextIndex() + 1)
            }
        }
    }
    return emptyList()
}

// KSP-1001: Keep the stdlib IntRange overload alongside the Iterable overload.
// The List<Int> argument below remains an unambiguous match for Iterable<Int>.
// The stdlib snapshots `subList(start, endInclusive + 1)` with toList(),
// preserving the bounds-error contract without exposing the live view.
public fun <T> List<T>.slice(indices: IntRange): List<T> {
    if (indices.isEmpty()) return emptyList()
    return this.subList(indices.start, indices.endInclusive + 1).toList()
}

public fun <T> List<T>.slice(indices: Iterable<Int>): List<T> {
    if (indices.collectionSizeOrDefault(10) == 0) return emptyList()
    val result = mutableListOf<T>()
    for (index in indices) {
        result.add(this[index])
    }
    return result
}

public fun <T> List<T>.subList(fromIndex: Int, toIndex: Int): List<T> {
    if (fromIndex < 0 || toIndex > size) {
        throw IndexOutOfBoundsException("fromIndex: $fromIndex, toIndex: $toIndex, size: $size")
    }
    if (fromIndex > toIndex) {
        throw IllegalArgumentException("fromIndex: $fromIndex > toIndex: $toIndex")
    }
    val result = mutableListOf<T>()
    var i = fromIndex
    while (i < toIndex) {
        result.add(this[i])
        i++
    }
    return result
}
