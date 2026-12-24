@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

public fun <C : MutableCollection<in T>, T : Any> Iterable<T?>.filterNotNullTo(
    destination: C
): C {
    for (element in this) {
        if (element != null) destination.add(element)
    }
    return destination
}
