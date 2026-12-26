package kotlin.collections

public inline fun <T, R> Array<out T>.flatMap(transform: (T) -> Iterable<@kotlin.jvm.JvmWildcard R>): List<R> {
    val result = mutableListOf<R>()
    var i = 0
    val sz = this.size
    while (i < sz) {
        val nestedIterator = transform(this[i]).iterator()
        while (nestedIterator.hasNext()) result.add(nestedIterator.next())
        i++
    }
    return result
}
