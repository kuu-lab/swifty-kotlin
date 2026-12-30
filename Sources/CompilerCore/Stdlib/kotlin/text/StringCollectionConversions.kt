package kotlin.text

import kswiftk.internal.*
import kotlin.collections.ArrayList
import kotlin.collections.HashSet
import kotlin.collections.IndexedValue
import kotlin.collections.Iterable
import kotlin.collections.List
import kotlin.collections.MutableCollection
import kotlin.collections.MutableList
import kotlin.collections.MutableSet
import kotlin.collections.Set
import kotlin.collections.checkIndexOverflow
import kotlin.collections.emptyList
import kotlin.collections.listOf
import kotlin.collections.mutableListOf
import kotlin.collections.mutableSetOf
import kotlin.sequences.Sequence
import kotlin.sequences.emptySequence

// String is covered by these CharSequence extensions through the
// CharSequence implementation supplied by the compiler.

public fun CharSequence.toList(): List<Char> {
    return when (length) {
        0 -> emptyList()
        1 -> listOf(this[0])
        else -> this.toMutableList()
    }
}

public fun CharSequence.toMutableList(): MutableList<Char> {
    val result = ArrayList<Char>(this.length)
    var index = 0
    // CharSequence.iterator probes the live length before each get.
    while (index < this.length) {
        result.add(this[index])
        index++
    }
    return result
}

@SinceKotlin("1.4")
public fun String.toCharArray(startIndex: Int = 0, endIndex: Int = this.length): CharArray {
    if (startIndex < 0 || endIndex > this.length) throw IndexOutOfBoundsException()
    if (startIndex > endIndex) throw IllegalArgumentException()

    val result = CharArray(endIndex - startIndex)
    var index = startIndex
    while (index < endIndex) {
        result[index - startIndex] = this[index]
        index++
    }
    return result
}

// KUU-1397: upstream declares the destination-copying overload on String
// (kotlin.text, since 2.0 — there is no CharSequence.toCharArray in the
// Kotlin 2.3.10 API surface). Bounds handling mirrors
// AbstractList.checkBoundsIndexes like Kotlin/Native.
@SinceKotlin("2.0")
@IgnorableReturnValue
public fun String.toCharArray(
    destination: CharArray,
    destinationOffset: Int = 0,
    startIndex: Int = 0,
    endIndex: Int = this.length
): CharArray {
    if (startIndex < 0 || endIndex > this.length) throw IndexOutOfBoundsException()
    if (startIndex > endIndex) throw IllegalArgumentException()
    if (destinationOffset < 0 || destinationOffset > destination.size - (endIndex - startIndex)) {
        throw IndexOutOfBoundsException()
    }
    var index = startIndex
    while (index < endIndex) {
        destination[destinationOffset + index - startIndex] = this[index]
        index++
    }
    return destination
}

@Suppress("UNCHECKED_CAST")
public fun CharSequence.toTypedArray(): Array<Char> {
    val length = __kk_string_struct_get_length(this)
    val result = arrayOfNulls<Char>(length)
    var index = 0
    while (index < length) {
        result[index] = this[index]
        index++
    }
    return result as Array<Char>
}

public fun <C : MutableCollection<in Char>> CharSequence.toCollection(destination: C): C {
    var index = 0
    while (index < this.length) {
        destination.add(this[index])
        index++
    }
    return destination
}

public fun CharSequence.toHashSet(): HashSet<Char> =
    toCollection(HashSet<Char>(kotlin.collections.mapCapacity(length.coerceAtMost(128))))

public fun CharSequence.toSet(): Set<Char> = when (length) {
    0 -> emptySet()
    1 -> setOf(this[0])
    else -> toCollection(LinkedHashSet<Char>(kotlin.collections.mapCapacity(length.coerceAtMost(128))))
}

public fun CharSequence.toSortedSet(): java.util.SortedSet<Char> {
    val result = java.util.TreeSet<Char>()
    for (element in this) result.add(element)
    return result
}

public fun CharSequence.asIterable(): Iterable<Char> {
    if (this is String && isEmpty()) return emptyList()
    val source = this
    return object : Iterable<Char> {
        override fun iterator(): Iterator<Char> = source.iterator()
    }
}

public fun CharSequence.asSequence(): Sequence<Char> {
    if (this is String && isEmpty()) return emptySequence<Char>()
    val source = this
    return object : Sequence<Char> {
        override fun iterator(): Iterator<Char> = source.iterator()
    }
}

public fun CharSequence.withIndex(): Iterable<IndexedValue<Char>> {
    val source = this
    return object : Iterable<IndexedValue<Char>> {
        override fun iterator(): Iterator<IndexedValue<Char>> {
            val iterator = source.iterator()
            return object : Iterator<IndexedValue<Char>> {
                private var index = 0

                override fun hasNext(): Boolean = iterator.hasNext()

                override fun next(): IndexedValue<Char> {
                    val current = index
                    index++
                    return IndexedValue(checkIndexOverflow(current), iterator.next())
                }
            }
        }
    }
}
