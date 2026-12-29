package kotlin.collections

import kotlin.contracts.ExperimentalContracts
import kotlin.contracts.contract

@SinceKotlin("1.3")
@kotlin.internal.InlineOnly
@OptIn(ExperimentalContracts::class)
public inline fun <T> Array<out T>?.isNullOrEmpty(): Boolean {
    contract {
        returns(false) implies (this != null)
    }
    val value = this
    return value == null || value.size == 0
}
