package kotlin.collections

public inline fun <T> Iterable<T>.filterIndexed(
    predicate: (index: Int, T) -> @kotlin.jvm.JvmSuppressWildcards Boolean
): List<T> {
    val result = mutableListOf<T>()
    val iterator = this.iterator()
    var index = 0
    while (iterator.hasNext()) {
        val element = iterator.next()
        val current = index
        index += 1
        if (current < 0) throw ArithmeticException("Index overflow has happened.")
        if (predicate(current, element)) result.add(element)
    }
    return result
}
