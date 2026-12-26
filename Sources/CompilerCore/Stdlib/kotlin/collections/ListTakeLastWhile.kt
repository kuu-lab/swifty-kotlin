@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

public inline fun <T> List<T>.takeLastWhile(predicate: (T) -> Boolean): List<T> {
    if (isEmpty()) return emptyList()
    val cursor = listIterator(size)
    while (cursor.hasPrevious()) {
        if (!predicate(cursor.previous())) {
            cursor.next()
            val remaining = size - cursor.nextIndex()
            if (remaining == 0) return emptyList()
            val suffix = java.util.ArrayList<T>(remaining)
            while (cursor.hasNext()) suffix.add(cursor.next())
            return suffix
        }
    }
    return toList()
}
