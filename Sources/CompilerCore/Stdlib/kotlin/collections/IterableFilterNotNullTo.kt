@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

public fun <C : MutableCollection<in T>, T : Any> Iterable<T?>.filterNotNullTo(
    destination: C
): C = mapNotNullTo<T?, T, C>(destination) { it }
