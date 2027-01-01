@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

public fun <T> Iterable<T>.withIndex(): Iterable<IndexedValue<T>> = IndexingIterable(this)
