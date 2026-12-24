@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

public inline fun <T> Iterable<T>.takeWhile(predicate: (T) -> Boolean): List<T> {
    val result = mutableListOf<T>()
    for (element in this) {
        if (!predicate(element)) break
        result.add(element)
    }
    return result
}

public inline fun <T> Iterable<T>.dropWhile(predicate: (T) -> Boolean): List<T> {
    var dropping = true
    val result = mutableListOf<T>()
    for (element in this) {
        if (dropping && predicate(element)) continue
        dropping = false
        result.add(element)
    }
    return result
}

public inline fun <T> List<T>.dropLastWhile(predicate: (T) -> Boolean): List<T> {
    val cursor = listIterator(size)
    while (cursor.hasPrevious()) {
        if (!predicate(cursor.previous())) return take(cursor.nextIndex() + 1)
    }
    return emptyList()
}
