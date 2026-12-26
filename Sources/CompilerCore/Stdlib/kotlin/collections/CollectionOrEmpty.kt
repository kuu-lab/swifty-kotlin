@file:kotlin.jvm.JvmName("CollectionsKt")
package kotlin.collections

@kotlin.internal.InlineOnly
public inline fun <T> Collection<T>?.orEmpty(): Collection<T> = this ?: emptyList<T>()
