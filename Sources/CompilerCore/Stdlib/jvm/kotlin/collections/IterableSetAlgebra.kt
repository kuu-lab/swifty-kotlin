@file:kotlin.jvm.JvmName("CollectionsKt")


package kotlin.collections

public infix fun <T> Iterable<T>.intersect(other: Iterable<T>): Set<T> {
    val membership = if (other is Collection<*>) other as Collection<T> else other.toList()
    val result = mutableSetOf<T>()
    for (element in this) {
        if (membership.contains(element)) result.add(element)
    }
    return result
}

public infix fun <T> Iterable<T>.union(other: Iterable<T>): Set<T> {
    val result = toMutableSet()
    for (element in other) result.add(element)
    return result
}

public infix fun <T> Iterable<T>.subtract(other: Iterable<T>): Set<T> {
    val membership = if (other is Collection<*>) other as Collection<T> else other.toList()
    val result = mutableSetOf<T>()
    for (element in this) {
        if (!membership.contains(element)) result.add(element)
    }
    return result
}
