@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

fun <T: Any> Iterable<T?>.filterNotNull(): List<T> { val result = mutableListOf<T>(); for (item in this) if (item != null) result.add(item); return result }

inline fun <T> Iterable<T>.filter(predicate: (T) -> Boolean): List<T> { val result = mutableListOf<T>(); for (item in this) if (predicate(item)) result.add(item); return result }

inline fun <T> Iterable<T>.filterNot(predicate: (T) -> Boolean): List<T> {
    val result = mutableListOf<T>()
    for (item in this) if (!predicate(item)) result.add(item)
    return result
}
