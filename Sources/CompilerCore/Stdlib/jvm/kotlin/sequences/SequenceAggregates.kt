@file:kotlin.jvm.JvmName("SequencesKt")
package kotlin.sequences

inline fun <T> Sequence<T>.findLast(predicate: (T) -> Boolean): T? = lastOrNull(predicate)
