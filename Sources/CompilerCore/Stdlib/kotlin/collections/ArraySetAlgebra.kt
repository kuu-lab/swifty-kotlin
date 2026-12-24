@file:kotlin.jvm.JvmName("ArraysKt")

package kotlin.collections

public infix fun <T> Array<out T>.intersect(other: Iterable<T>): Set<T> =
    asIterable().intersect(other)

public infix fun <T> Array<out T>.union(other: Iterable<T>): Set<T> =
    asIterable().union(other)

public infix fun <T> Array<out T>.subtract(other: Iterable<T>): Set<T> =
    asIterable().subtract(other)
