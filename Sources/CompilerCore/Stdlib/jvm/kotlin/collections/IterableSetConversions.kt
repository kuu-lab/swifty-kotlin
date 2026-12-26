@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

import kotlin.jvm.internal.__jvmCopySet

public fun <T> Iterable<T>.toMutableSet(): MutableSet<T> {
    if (this is Collection<*>) return __jvmCopySet(this as Collection<T>)
    val result = mutableSetOf<T>()
    for (element in this) result.add(element)
    return result
}
public fun <T> Iterable<T>.toHashSet(): java.util.HashSet<T> {
    val size = if (this is Collection<*>) this.size else 12
    val result = java.util.HashSet<T>(mapCapacity(size))
    for (item in this) result.add(item)
    return result
}
public fun <T> Iterable<T>.toSet(): Set<T> {
    if (this is Collection<*>) {
        if (this.size == 0) return emptySet<T>()
        if (this.size == 1) {
            val element = if (this is List<*>) this[0] as T else this.iterator().next()
            return setOf(element)
        }
    }
    val result = this.toMutableSet()
    if (this is Collection<*>) return result
    if (result.size == 0) return emptySet<T>()
    if (result.size == 1) return setOf(result.iterator().next())
    return result
}

public fun <T> Iterable<T>.distinct(): List<T> = this.toMutableSet().toList()
