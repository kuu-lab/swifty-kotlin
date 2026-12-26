@file:kotlin.jvm.JvmName("StringsKt")
package kotlin.text

import java.util.LinkedHashSet

public fun CharSequence.toSortedSet(): java.util.SortedSet<Char> = toCollection(java.util.TreeSet<Char>())

inline fun CharSequence.toSet(): Set<Char> {
    return when (length) {
        0 -> emptySet()
        1 -> setOf(this[0])
        else -> {
            // Stock Kotlin caps speculative sizing; the loop still reads the
            // entire sequence in order.
            val observedLength = length
            val expectedSize = if (observedLength < 128) observedLength else 128
            val capacity = when {
                expectedSize < 0 -> expectedSize
                expectedSize < 3 -> expectedSize + 1
                else -> expectedSize * 4 / 3 + 1
            }
            val result = LinkedHashSet<Char>(capacity)
            for (c in this) result.add(c)
            result
        }
    }
}

public fun CharSequence.toHashSet(): java.util.HashSet<Char> {
    val observedLength = length
    val expectedSize = if (observedLength < 128) observedLength else 128
    val capacity = when {
        expectedSize < 0 -> expectedSize
        expectedSize < 3 -> expectedSize + 1
        else -> expectedSize * 4 / 3 + 1
    }
    return toCollection(java.util.HashSet<Char>(capacity))
}
