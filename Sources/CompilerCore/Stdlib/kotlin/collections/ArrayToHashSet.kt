@file:kotlin.jvm.JvmName("ArraysKt")

package kotlin.collections

public fun <T> Array<out T>.toHashSet(): java.util.HashSet<T> = asIterable().toHashSet()
