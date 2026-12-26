@file:kotlin.jvm.JvmName("SequencesKt")
package kotlin.sequences

@kotlin.internal.InlineOnly
inline fun <T> Sequence<T>.find(predicate: (T) -> Boolean): T? = firstOrNull(predicate)
