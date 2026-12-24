@file:kotlin.jvm.JvmName("SequencesKt")
package kotlin.sequences

// Retain the two legacy public JVM descriptors for already compiled owned-runtime clients.

@kotlin.jvm.JvmName("maxBy")
internal fun <T, R : Comparable<R>> Sequence<T>.legacySequenceMaxBy(selector: (T) -> R): T = maxBy(selector)

@kotlin.jvm.JvmName("minBy")
internal fun <T, R : Comparable<R>> Sequence<T>.legacySequenceMinBy(selector: (T) -> R): T = minBy(selector)
