@file:kotlin.jvm.JvmName("CollectionsKt")


package kotlin.collections

public infix fun <T> Iterable<T>.intersect(other: Iterable<T>): Set<T> {
    val result = toMutableSet()
    result.retainAll(other)
    return result
}

public infix fun <T> Iterable<T>.union(other: Iterable<T>): Set<T> {
    val result = toMutableSet()
    for (element in other) result.add(element)
    return result
}

public infix fun <T> Iterable<T>.subtract(other: Iterable<T>): Set<T> {
    val result = toMutableSet()
    for (element in other) result.remove(element)
    return result
}
