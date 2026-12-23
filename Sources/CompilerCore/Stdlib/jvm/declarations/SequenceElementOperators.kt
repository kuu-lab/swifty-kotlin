@file:kotlin.jvm.JvmName("SequencesKt")
package kotlin.sequences

@kotlin.internal.InlineOnly
inline fun <T> Sequence<T>.plusElement(element: T): Sequence<T> = plus(element)

@kotlin.internal.InlineOnly
inline fun <T> Sequence<T>.minusElement(element: T): Sequence<T> = minus(element)
