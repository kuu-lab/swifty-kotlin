@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

import kotlin.jvm.internal.__jvmCopyList

// Official Kotlin consumers select this Collection receiver overload.
public fun <T> Collection<T>.toMutableList(): MutableList<T> = __jvmCopyList(this)

public fun <T> Iterable<T>.toMutableList(): MutableList<T> {
    if (this is Collection<*>) return __jvmCopyList(this as Collection<T>)
    val result = mutableListOf<T>()
    for (element in this) result.add(element)
    return result
}
public fun <T> Iterable<T>.toList(): List<T> {
    if (this is Collection<*>) {
        val count = this.size
        if (count == 0) return emptyList<T>()
        if (count == 1) {
            val element = if (this is List<*>) this[0] as T else this.iterator().next()
            return listOf(element)
        }
    }
    val result = this.toMutableList()
    if (this is Collection<*>) return result
    if (result.size == 0) return emptyList<T>()
    if (result.size == 1) return listOf(result[0])
    return result
}
