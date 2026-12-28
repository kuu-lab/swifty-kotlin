package kotlin.collections

public fun <T> Array<out T>.reversed(): List<T> {
    if (size == 0) return emptyList()
    val list = toMutableList()
    list.reverse()
    return list
}
