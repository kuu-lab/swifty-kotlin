package kotlin.collections

import kotlin.contracts.ExperimentalContracts
import kotlin.contracts.InvocationKind
import kotlin.contracts.contract

@SinceKotlin("2.4")
@kotlin.internal.InlineOnly
@ExperimentalStdlibApi
@OptIn(ExperimentalContracts::class)
public inline fun <K, V> Map<K, V>.getOrElseIfNull(key: K, defaultValue: () -> V): V {
    contract { callsInPlace(defaultValue, InvocationKind.AT_MOST_ONCE) }
    val value = this[key]
    if (value != null) return value
    return defaultValue()
}

@SinceKotlin("2.4")
@kotlin.internal.InlineOnly
@ExperimentalStdlibApi
@OptIn(ExperimentalContracts::class)
public inline fun <K, V> Map<K, V>.getOrElseIfMissing(key: K, defaultValue: () -> V): V {
    contract { callsInPlace(defaultValue, InvocationKind.AT_MOST_ONCE) }
    val value = this[key]
    if (value == null && !containsKey(key)) return defaultValue()
    @Suppress("UNCHECKED_CAST")
    return value as V
}

@SinceKotlin("2.4")
@kotlin.internal.InlineOnly
@ExperimentalStdlibApi
@OptIn(ExperimentalContracts::class)
@Suppress("LEAKED_IN_PLACE_LAMBDA", "WRONG_INVOCATION_KIND")
public inline fun <K, V> MutableMap<K, V>.getOrPutIfNull(key: K, crossinline defaultValue: () -> V): V {
    contract { callsInPlace(defaultValue, InvocationKind.AT_MOST_ONCE) }
    val value = this[key]
    if (value != null) return value
    val answer = defaultValue()
    this[key] = answer
    return answer
}

@SinceKotlin("2.4")
@kotlin.internal.InlineOnly
@ExperimentalStdlibApi
@OptIn(ExperimentalContracts::class)
public inline fun <K, V> MutableMap<K, V>.getOrPutIfMissing(key: K, crossinline defaultValue: () -> V): V {
    contract { callsInPlace(defaultValue, InvocationKind.AT_MOST_ONCE) }
    val value = this[key]
    if (value == null && !containsKey(key)) {
        val answer = defaultValue()
        this[key] = answer
        return answer
    }
    @Suppress("UNCHECKED_CAST")
    return value as V
}
