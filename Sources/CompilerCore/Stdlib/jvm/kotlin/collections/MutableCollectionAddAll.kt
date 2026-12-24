@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

import kotlin.jvm.internal.__jvmAddAllCollection
import kotlin.jvm.internal.__jvmArrayList

fun <T> MutableCollection<in T>.addAll(elements: Iterable<T>): Boolean {
    if (elements is Collection<*>) return __jvmAddAllCollection(this, elements as Collection<T>)
    var changed = false
    for (element in elements) if (this.add(element)) changed = true
    return changed
}

public fun <T> MutableCollection<in T>.addAll(elements: Array<out T>): Boolean = __jvmAddAllCollection(this, __jvmArrayList(elements))

public fun <T> MutableCollection<in T>.addAll(elements: kotlin.sequences.Sequence<T>): Boolean {
    var changed = false
    for (element in elements) if (this.add(element)) changed = true
    return changed
}
