@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

// Keep the previously shipped JVM descriptors for binaries compiled against the owned stdlib.

@kotlin.jvm.JvmName("max")
internal fun Iterable<Double>.legacyIterableMax(): Double = max()

@kotlin.jvm.JvmName("max")
internal fun Iterable<Float>.legacyIterableMax(): Float = max()

@kotlin.jvm.JvmName("max")
internal fun <T : Comparable<T>> Iterable<T>.legacyIterableMax(): T = max()

@kotlin.jvm.JvmName("min")
internal fun Iterable<Double>.legacyIterableMin(): Double = min()

@kotlin.jvm.JvmName("min")
internal fun Iterable<Float>.legacyIterableMin(): Float = min()

@kotlin.jvm.JvmName("min")
internal fun <T : Comparable<T>> Iterable<T>.legacyIterableMin(): T = min()

@kotlin.jvm.JvmName("maxBy")
internal fun <T, R : Comparable<R>> Iterable<T>.legacyIterableMaxBy(selector: (T) -> R): T = maxBy(selector)

@kotlin.jvm.JvmName("minBy")
internal fun <T, R : Comparable<R>> Iterable<T>.legacyIterableMinBy(selector: (T) -> R): T = minBy(selector)
