@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

public fun <T> Iterable<T>.reversed(): List<T> {
    val original: Iterable<T> = this
    if (this is Collection<*> && this.size <= 1) return original.toList()
    val result = this.toMutableList()
    result.reverse()
    return result
}
