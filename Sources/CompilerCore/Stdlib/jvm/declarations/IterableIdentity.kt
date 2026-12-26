@file:kotlin.jvm.JvmName("CollectionsKt")
package kotlin.collections

@kotlin.internal.InlineOnly
inline fun <T> Iterable<T>.asIterable(): Iterable<T> = this
