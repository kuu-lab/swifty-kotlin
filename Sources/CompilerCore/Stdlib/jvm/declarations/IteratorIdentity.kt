@file:kotlin.jvm.JvmName("CollectionsKt")
package kotlin.collections

@kotlin.internal.InlineOnly
inline operator fun <T> Iterator<T>.iterator(): Iterator<T> = this
