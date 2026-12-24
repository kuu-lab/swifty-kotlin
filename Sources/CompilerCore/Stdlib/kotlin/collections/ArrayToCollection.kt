@file:kotlin.jvm.JvmName("ArraysKt")

package kotlin.collections

public fun <T, C : MutableCollection<in T>> Array<out T>.toCollection(destination: C): C =
    asIterable().toCollection(destination)
