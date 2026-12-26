@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

fun <T> Iterable<T>.any(): Boolean {
    if (this is Collection<*>) return !(this as Collection<*>).isEmpty()
    return iterator().hasNext()
}

inline fun <T> Iterable<T>.any(predicate: (T) -> Boolean): Boolean {
    if (this is Collection<*> && (this as Collection<*>).isEmpty()) return false
    for (element in this) if (predicate(element)) return true
    return false
}

inline fun <T> Iterable<T>.all(predicate: (T) -> Boolean): Boolean {
    if (this is Collection<*> && (this as Collection<*>).isEmpty()) return true
    for (element in this) if (!predicate(element)) return false
    return true
}

fun <T> Iterable<T>.none(): Boolean {
    if (this is Collection<*>) return (this as Collection<*>).isEmpty()
    return !iterator().hasNext()
}

inline fun <T> Iterable<T>.none(predicate: (T) -> Boolean): Boolean {
    if (this is Collection<*> && (this as Collection<*>).isEmpty()) return true
    for (element in this) if (predicate(element)) return false
    return true
}
