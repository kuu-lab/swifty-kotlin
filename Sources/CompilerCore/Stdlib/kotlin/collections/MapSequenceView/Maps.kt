package kotlin.collections

import kotlin.sequences.asSequence

public fun <K, V> Map<out K, V>.asSequence(): Sequence<Map.Entry<K, V>> =
    entries.asSequence()
