@file:kotlin.jvm.JvmName("ArraysKt")

package kotlin.collections

public inline fun <T, K> Array<out T>.distinctBy(selector: (T) -> K): List<T> =
    asIterable().distinctBy(selector)
