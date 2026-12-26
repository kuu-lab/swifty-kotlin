@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

import kotlin.jvm.internal.__jvmArrayList
import kotlin.jvm.internal.__jvmRemoveAllCollection

public fun <T> MutableCollection<in T>.removeAll(elements: Iterable<T>): Boolean {
    val removed = if (elements is Collection<*>) elements as Collection<T> else elements.toList()
    return __jvmRemoveAllCollection(this, removed)
}

public fun <T> MutableCollection<in T>.removeAll(elements: Array<out T>): Boolean {
    if (elements.size == 0) return false
    return __jvmRemoveAllCollection(this, __jvmArrayList(elements))
}

public fun <T> MutableCollection<in T>.removeAll(elements: kotlin.sequences.Sequence<T>): Boolean {
    val removed = elements.toList()
    return !removed.isEmpty() && __jvmRemoveAllCollection(this, removed)
}

public fun <T> MutableCollection<in T>.retainAll(elements: Iterable<T>): Boolean {
    val retained = if (elements is Collection<*>) elements as Collection<T> else elements.toList()
    return this.retainAll(retained)
}

public fun <T> MutableCollection<in T>.retainAll(elements: Array<out T>): Boolean {
    if (elements.size != 0) return this.retainAll(__jvmArrayList(elements))
    return retainNothing()
}

public fun <T> MutableCollection<in T>.retainAll(elements: kotlin.sequences.Sequence<T>): Boolean {
    val retained = elements.toList()
    if (!retained.isEmpty()) return this.retainAll(retained)
    return retainNothing()
}

private fun MutableCollection<*>.retainNothing(): Boolean {
    val result = !isEmpty()
    clear()
    return result
}
