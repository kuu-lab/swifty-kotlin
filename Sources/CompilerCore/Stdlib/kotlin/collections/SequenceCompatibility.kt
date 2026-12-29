package kotlin.collections

import kotlin.sequences.groupByTo as sequenceGroupByTo
import kotlin.sequences.joinTo as sequenceJoinTo

@Suppress("UNCHECKED_CAST")
public fun <K, V> Sequence<Pair<K, V>>.toMap(): Map<K, V> {
    val result = mutableMapOf<K, V>()
    for (pair in this) result[pair.first] = pair.second
    if (result.size == 0) return emptyMap<K, V>()
    if (result.size == 1) {
        val entry = result.entries.iterator().next()
        return mapOf(Pair(entry.key, entry.value))
    }
    return result as Map<K, V>
}

@IgnorableReturnValue
@Suppress("UNCHECKED_CAST")
public fun <K, V, M : MutableMap<in K, in V>> Sequence<Pair<K, V>>.toMap(destination: M): M {
    val mutableDestination = destination as MutableMap<K, V>
    for (pair in this) mutableDestination[pair.first] = pair.second
    return destination
}

// Compatibility for callers that explicitly imported the old package.
@kotlin.internal.LowPriorityInOverloadResolution
@IgnorableReturnValue
public inline fun <T, K, M : MutableMap<in K, MutableList<T>>> Sequence<T>.groupByTo(
    destination: M,
    keySelector: (T) -> K
): M = this.sequenceGroupByTo(destination, keySelector)

@kotlin.internal.LowPriorityInOverloadResolution
@IgnorableReturnValue
public inline fun <T, K, V, M : MutableMap<in K, MutableList<V>>> Sequence<T>.groupByTo(
    destination: M,
    keySelector: (T) -> K,
    valueTransform: (T) -> V
): M = this.sequenceGroupByTo(destination, keySelector, valueTransform)

// Preserve explicit imports from the old kotlin.collections package.
// Ordinary default imports use canonical kotlin.sequences.joinTo.
@kotlin.internal.LowPriorityInOverloadResolution
@IgnorableReturnValue
public fun <T, A : Appendable> Sequence<T>.joinTo(
    buffer: A,
    separator: CharSequence = ", ",
    prefix: CharSequence = "",
    postfix: CharSequence = "",
    limit: Int = -1,
    truncated: CharSequence = "..."
): A = this.sequenceJoinTo(buffer, separator, prefix, postfix, limit, truncated)

@kotlin.internal.LowPriorityInOverloadResolution
@IgnorableReturnValue
public fun <T, A : Appendable> Sequence<T>.joinTo(
    buffer: A,
    separator: CharSequence = ", ",
    prefix: CharSequence = "",
    postfix: CharSequence = "",
    limit: Int = -1,
    truncated: CharSequence = "...",
    transform: (T) -> CharSequence
): A = this.sequenceJoinTo(buffer, separator, prefix, postfix, limit, truncated, transform)
