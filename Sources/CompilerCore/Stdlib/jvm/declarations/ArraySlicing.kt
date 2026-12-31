package kotlin.collections

import kotlin.contracts.contract

@kotlin.internal.InlineOnly
inline fun <T> Array<T>.plusElement(element: T): Array<T> = plus(element)

public fun IntArray.sliceArray(indices: kotlin.ranges.IntRange): IntArray = null!!
public fun ByteArray.sliceArray(indices: kotlin.ranges.IntRange): ByteArray = null!!
public fun ShortArray.sliceArray(indices: kotlin.ranges.IntRange): ShortArray = null!!
public fun LongArray.sliceArray(indices: kotlin.ranges.IntRange): LongArray = null!!
public fun CharArray.sliceArray(indices: kotlin.ranges.IntRange): CharArray = null!!
public fun BooleanArray.sliceArray(indices: kotlin.ranges.IntRange): BooleanArray = null!!
public fun FloatArray.sliceArray(indices: kotlin.ranges.IntRange): FloatArray = null!!
public fun DoubleArray.sliceArray(indices: kotlin.ranges.IntRange): DoubleArray = null!!

@kotlin.internal.InlineOnly
inline fun <reified T> Array<out T>?.orEmpty(): Array<out T> = this ?: emptyArray<T>()

@kotlin.internal.InlineOnly
public inline fun <T> Array<out T>?.isNullOrEmpty(): Boolean {
    contract {
        returns(false) implies (this != null)
    }
    val value = this
    if (value == null) return true
    return value.size == 0
}
