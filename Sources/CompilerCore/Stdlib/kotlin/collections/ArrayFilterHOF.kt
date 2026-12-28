package kotlin.collections

public inline fun <T> Array<out T>.filter(predicate: (T) -> Boolean): List<T> {
    val result = mutableListOf<T>()
    var i = 0
    val sz = this.size
    while (i < sz) {
        val element = this[i]
        if (predicate(element)) result.add(element)
        i++
    }
    return result
}

public fun <T : Any> Array<T?>.filterNotNull(): List<T> {
    val result = mutableListOf<T>()
    var i = 0
    val sz = this.size
    while (i < sz) {
        val element = this[i]
        if (element != null) result.add(element)
        i++
    }
    return result
}
