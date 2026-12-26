@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

public inline fun <T, C : MutableCollection<in T>> Iterable<T>.filterIndexedTo(
    destination: C,
    predicate: (Int, T) -> Boolean
): C {
    var index = 0
    for (element in this) {
        if (predicate(index, element)) destination.add(element)
        index++
    }
    return destination
}

public inline fun <T, C : MutableCollection<in T>> Iterable<T>.filterNotTo(
    destination: C,
    predicate: (T) -> Boolean
): C {
    for (element in this) {
        if (!predicate(element)) destination.add(element)
    }
    return destination
}

public inline fun <T, C : MutableCollection<in T>> Iterable<T>.filterTo(
    destination: C,
    predicate: (T) -> Boolean
): C {
    for (element in this) {
        if (predicate(element)) destination.add(element)
    }
    return destination
}
