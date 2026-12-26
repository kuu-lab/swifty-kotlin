package kotlin.sequences

public inline fun <T> Sequence<T>.forEachIndexed(
    action: (index: Int, T) -> @kotlin.jvm.JvmSuppressWildcards Unit
): Unit {
    val iterator = this.iterator()
    var index = 0
    while (iterator.hasNext()) {
        val element = iterator.next()
        val current = index
        index += 1
        if (current < 0) throw ArithmeticException("Index overflow has happened.")
        action(current, element)
    }
}
