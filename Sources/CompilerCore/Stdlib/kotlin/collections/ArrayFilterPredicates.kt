package kotlin.collections

public inline fun <T> Array<out T>.filterIndexed(predicate: (Int, T) -> @kotlin.jvm.JvmSuppressWildcards Boolean): List<T> {
    val result = mutableListOf<T>()
    var i = 0
    val sz = this.size
    while (i < sz) {
        val element = this[i]
        if (predicate(i, element)) result.add(element)
        i++
    }
    return result
}

public inline fun <T> Array<out T>.filterNot(predicate: (T) -> @kotlin.jvm.JvmSuppressWildcards Boolean): List<T> {
    val result = mutableListOf<T>()
    var i = 0
    val sz = this.size
    while (i < sz) {
        val element = this[i]
        if (!predicate(element)) result.add(element)
        i++
    }
    return result
}
