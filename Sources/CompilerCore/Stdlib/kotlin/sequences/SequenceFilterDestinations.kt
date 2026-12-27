@file:kotlin.jvm.JvmName("SequencesKt")

package kotlin.sequences

public inline fun <T, C : MutableCollection<in T>> Sequence<T>.filterTo(
    destination: C,
    predicate: (T) -> Boolean
): C {
    val iterator = this.iterator()
    while (iterator.hasNext()) {
        val element = iterator.next()
        if (predicate(element)) destination.add(element)
    }
    return destination
}

public inline fun <T, C : MutableCollection<in T>> Sequence<T>.filterNotTo(
    destination: C,
    predicate: (T) -> Boolean
): C {
    val iterator = this.iterator()
    while (iterator.hasNext()) {
        val element = iterator.next()
        if (!predicate(element)) destination.add(element)
    }
    return destination
}

public fun <C : MutableCollection<in T>, T : Any> Sequence<T?>.filterNotNullTo(
    destination: C
): C {
    val iterator = this.iterator()
    while (iterator.hasNext()) {
        val element = iterator.next()
        if (element != null) destination.add(element)
    }
    return destination
}
