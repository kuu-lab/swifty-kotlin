package kotlin.sequences

import kotlin.collections.stableSortBySelector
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

// Keep the selector as an ordinary function value, not an extra SAM wrapper.
// The shared stable selector sort already handles nullable keys and preserves
// the order of equal elements. Each iterator must sort the current source.
@PublishedApi
internal fun <T, R : Comparable<R>> Sequence<T>.sortedSequenceBySelector(
    descending: Boolean,
    selector: (T) -> R?
): Sequence<T> {
    val source = this
    return object : Sequence<T> {
        override fun iterator(): Iterator<T> {
            val result = source.toMutableList()
            result.stableSortBySelector(selector, descending)
            return result.iterator()
        }
    }
}

public inline fun <T, R : Comparable<R>> Sequence<T>.sortedBy(crossinline selector: (T) -> R?): Sequence<T> =
    sortedSequenceBySelector(false) { value -> selector(value) }

public inline fun <T, R : Comparable<R>> Sequence<T>.sortedByDescending(crossinline selector: (T) -> R?): Sequence<T> =
    sortedSequenceBySelector(true) { value -> selector(value) }

public fun <T : Comparable<T>> Sequence<T>.sortedDescending(): Sequence<T> =
    sortedSequenceWith(reverseOrder())

public fun <T> Sequence<T>.sortedWith(comparator: Comparator<in T>): Sequence<T> =
    sortedSequenceWith(comparator)
