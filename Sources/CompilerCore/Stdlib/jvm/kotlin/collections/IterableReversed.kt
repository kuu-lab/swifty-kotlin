@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

private fun <T> reverseInPlace(list: MutableList<T>) {
    var left = 0
    var right = list.size - 1
    while (left < right) {
        val saved = list[left]
        list[left] = list[right]
        list[right] = saved
        left++; right--
    }
}
public fun <T> Iterable<T>.reversed(): List<T> {
    val original: Iterable<T> = this
    if (this is Collection<*> && this.size <= 1) return original.toList()
    val result = this.toMutableList()
    reverseInPlace(result)
    return result
}
