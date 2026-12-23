package kotlin.collections

import kotlin.contracts.contract

@kotlin.internal.InlineOnly
inline fun <T> Array<T>.plusElement(element: T): Array<T> = plus(element)

public fun IntArray.sliceArray(indices: kotlin.ranges.IntRange): IntArray = null!!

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
