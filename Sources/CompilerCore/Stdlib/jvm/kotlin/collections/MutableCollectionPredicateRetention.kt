@file:kotlin.jvm.JvmName("CollectionsKt")
package kotlin.collections

public fun <T> MutableIterable<T>.retainAll(predicate: (T) -> Boolean): Boolean =
    removeAll { !predicate(it) }

public fun <T> MutableList<T>.retainAll(predicate: (T) -> Boolean): Boolean =
    removeAll { !predicate(it) }
