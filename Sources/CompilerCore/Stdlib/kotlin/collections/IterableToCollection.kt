@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

@IgnorableReturnValue
public fun <T, C : MutableCollection<in T>> Iterable<T>.toCollection(destination: C): C {
    for (element in this) destination.add(element)
    return destination
}
