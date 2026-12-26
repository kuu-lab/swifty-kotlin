@file:kotlin.jvm.JvmName("ArraysKt")
package kotlin.collections

public fun <T, R> Array<out Pair<T, R>>.unzip(): Pair<List<T>, List<R>> = asIterable().unzip()
