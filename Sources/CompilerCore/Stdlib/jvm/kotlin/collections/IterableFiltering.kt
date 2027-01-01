@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

fun <T: Any> Iterable<T?>.filterNotNull(): List<T> { val result = mutableListOf<T>(); for (item in this) if (item != null) result.add(item); return result }

inline fun <T> Iterable<T>.filter(predicate: (T) -> Boolean): List<T> { val result = mutableListOf<T>(); for (item in this) if (predicate(item)) result.add(item); return result }

inline fun <T> Iterable<T>.filterNot(predicate: (T) -> Boolean): List<T> {
    val result = mutableListOf<T>()
    for (item in this) if (!predicate(item)) result.add(item)
    return result
}

public fun <R> Iterable<*>.filterIsInstance(klass: java.lang.Class<R>): List<R> =
    filterIsInstanceTo(java.util.ArrayList<R>(), klass)

@Suppress("UNCHECKED_CAST")
public fun <C : MutableCollection<in R>, R> Iterable<*>.filterIsInstanceTo(
    destination: C,
    klass: java.lang.Class<R>
): C {
    for (element in this) {
        if (klass.isInstance(element)) destination.add(element as R)
    }
    return destination
}
