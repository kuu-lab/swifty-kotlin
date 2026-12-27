@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

public inline fun <T, C : MutableCollection<in T>> Iterable<T>.filterIndexedTo(
    destination: C,
    predicate: (Int, T) -> Boolean
): C {
    val iterator = this.iterator()
    var index = 0
    while (iterator.hasNext()) {
        val element = iterator.next()
        val current = index
        index += 1
        if (current < 0) throw ArithmeticException("Index overflow has happened.")
        if (predicate(current, element)) destination.add(element)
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
