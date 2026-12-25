@file:kotlin.jvm.JvmName("CollectionsKt")
package kotlin.collections

import kotlin.contracts.InvocationKind
import kotlin.contracts.contract

@kotlin.internal.InlineOnly
inline fun <T> List<T>.getOrElse(index: Int, defaultValue: (Int) -> T): T {
    contract { callsInPlace(defaultValue, InvocationKind.AT_MOST_ONCE) }
    return if (index >= 0 && index < size) this[index] else defaultValue(index)
}

@kotlin.internal.InlineOnly
inline fun <T> List<T>.elementAtOrElse(index: Int, defaultValue: (Int) -> T): T {
    contract { callsInPlace(defaultValue, InvocationKind.AT_MOST_ONCE) }
    return if (index >= 0 && index < size) this[index] else defaultValue(index)
}
