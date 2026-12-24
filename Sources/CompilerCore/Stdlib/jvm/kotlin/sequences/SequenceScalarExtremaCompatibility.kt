@file:kotlin.jvm.JvmName("SequencesKt")
package kotlin.sequences

// Preserve existing owned JVM methods for Java and previously compiled callers.

@kotlin.jvm.JvmName("min")
internal fun Sequence<Double>.legacySequenceMin(): Double = min()

@kotlin.jvm.JvmName("min")
internal fun Sequence<Float>.legacySequenceMin(): Float = min()

@kotlin.jvm.JvmName("min")
internal fun <T: Comparable<T>> Sequence<T>.legacySequenceMin(): T = min()

@kotlin.jvm.JvmName("max")
internal fun Sequence<Double>.legacySequenceMax(): Double = max()

@kotlin.jvm.JvmName("max")
internal fun Sequence<Float>.legacySequenceMax(): Float = max()

@kotlin.jvm.JvmName("max")
internal fun <T: Comparable<T>> Sequence<T>.legacySequenceMax(): T = max()
