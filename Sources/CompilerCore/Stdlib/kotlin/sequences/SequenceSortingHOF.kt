package kotlin.sequences

import kotlin.comparisons.naturalOrder
import kotlin.comparisons.reverseOrder
import kotlin.internal.mergeSortWith

// MIGRATION-SEQ-005
// Kept in a separate file with package kotlin.sequences to avoid FQ-name collisions
// with the List sorting extensions in kotlin.collections/ListSortingHOF.kt.
//
// Migration source:
//   Sources/Runtime/RuntimeSequence.swift

// Sequence sorting is stateful but lazy: a fresh sorted buffer is created
// when each iterator is requested, not when the sequence is constructed.
private fun <T> Sequence<T>.sortedSequenceWith(comparator: Comparator<in T>): Sequence<T> {
    val source = this
    return object : Sequence<T> {
        override fun iterator(): Iterator<T> {
            val result = source.toMutableList()
            result.mergeSortWith(comparator)
            return result.iterator()
        }
    }
}

public fun <T : Comparable<T>> Sequence<T>.sorted(): Sequence<T> =
    sortedSequenceWith(naturalOrder())

public fun <T, R : Comparable<R>> Sequence<T>.sortedBy(selector: (T) -> R): Sequence<T> {
    val decorated = mutableListOf<Pair<R, T>>()
    for (element in this) {
        decorated.add(Pair(selector(element), element))
    }
    decorated.mergeSortWith(Comparator<Pair<R, T>> { a, b -> a.first.compareTo(b.first) })
    val result = mutableListOf<T>()
    for (pair in decorated) {
        result.add(pair.second)
    }
    return result.asSequence()
}

public fun <T, R : Comparable<R>> Sequence<T>.sortedByDescending(selector: (T) -> R): Sequence<T> {
    val decorated = mutableListOf<Pair<R, T>>()
    for (element in this) {
        decorated.add(Pair(selector(element), element))
    }
    decorated.mergeSortWith(Comparator<Pair<R, T>> { a, b -> b.first.compareTo(a.first) })
    val result = mutableListOf<T>()
    for (pair in decorated) {
        result.add(pair.second)
    }
    return result.asSequence()
}

public fun <T : Comparable<T>> Sequence<T>.sortedDescending(): Sequence<T> =
    sortedSequenceWith(reverseOrder())

public fun <T> Sequence<T>.sortedWith(comparator: Comparator<in T>): Sequence<T> =
    sortedSequenceWith(comparator)
