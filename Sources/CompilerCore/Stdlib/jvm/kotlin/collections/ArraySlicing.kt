@file:kotlin.jvm.JvmName("ArraysKt")

package kotlin.collections

public fun IntArray.sliceArray(indices: kotlin.ranges.IntRange): IntArray =
    if (indices.start > indices.endInclusive) IntArray(0)
    else copyOfRange(indices.start, indices.endInclusive + 1)

public fun ByteArray.sliceArray(indices: kotlin.ranges.IntRange): ByteArray =
    if (indices.start > indices.endInclusive) ByteArray(0)
    else copyOfRange(indices.start, indices.endInclusive + 1)

public fun ShortArray.sliceArray(indices: kotlin.ranges.IntRange): ShortArray =
    if (indices.start > indices.endInclusive) ShortArray(0)
    else copyOfRange(indices.start, indices.endInclusive + 1)

public fun LongArray.sliceArray(indices: kotlin.ranges.IntRange): LongArray =
    if (indices.start > indices.endInclusive) LongArray(0)
    else copyOfRange(indices.start, indices.endInclusive + 1)

public fun CharArray.sliceArray(indices: kotlin.ranges.IntRange): CharArray =
    if (indices.start > indices.endInclusive) CharArray(0)
    else copyOfRange(indices.start, indices.endInclusive + 1)

public fun BooleanArray.sliceArray(indices: kotlin.ranges.IntRange): BooleanArray =
    if (indices.start > indices.endInclusive) BooleanArray(0)
    else copyOfRange(indices.start, indices.endInclusive + 1)

public fun FloatArray.sliceArray(indices: kotlin.ranges.IntRange): FloatArray =
    if (indices.start > indices.endInclusive) FloatArray(0)
    else copyOfRange(indices.start, indices.endInclusive + 1)

public fun DoubleArray.sliceArray(indices: kotlin.ranges.IntRange): DoubleArray =
    if (indices.start > indices.endInclusive) DoubleArray(0)
    else copyOfRange(indices.start, indices.endInclusive + 1)
