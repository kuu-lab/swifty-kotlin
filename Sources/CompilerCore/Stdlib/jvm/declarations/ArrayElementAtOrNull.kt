@file:kotlin.jvm.JvmName("ArraysKt")
package kotlin.collections

// The official InlineOnly alias has the same bounds contract as getOrNull.
// Keep the check inline so every primitive type works without a new JVM member.

@kotlin.internal.InlineOnly
inline fun <T> Array<out T>.elementAtOrNull(index: Int): T? =
    if (index >= 0 && index < size) this[index] else null

@kotlin.internal.InlineOnly
inline fun ByteArray.elementAtOrNull(index: Int): Byte? =
    if (index >= 0 && index < size) this[index] else null

@kotlin.internal.InlineOnly
inline fun ShortArray.elementAtOrNull(index: Int): Short? =
    if (index >= 0 && index < size) this[index] else null

@kotlin.internal.InlineOnly
inline fun IntArray.elementAtOrNull(index: Int): Int? =
    if (index >= 0 && index < size) this[index] else null

@kotlin.internal.InlineOnly
inline fun LongArray.elementAtOrNull(index: Int): Long? =
    if (index >= 0 && index < size) this[index] else null

@kotlin.internal.InlineOnly
inline fun FloatArray.elementAtOrNull(index: Int): Float? =
    if (index >= 0 && index < size) this[index] else null

@kotlin.internal.InlineOnly
inline fun DoubleArray.elementAtOrNull(index: Int): Double? =
    if (index >= 0 && index < size) this[index] else null

@kotlin.internal.InlineOnly
inline fun BooleanArray.elementAtOrNull(index: Int): Boolean? =
    if (index >= 0 && index < size) this[index] else null

@kotlin.internal.InlineOnly
inline fun CharArray.elementAtOrNull(index: Int): Char? =
    if (index >= 0 && index < size) this[index] else null
