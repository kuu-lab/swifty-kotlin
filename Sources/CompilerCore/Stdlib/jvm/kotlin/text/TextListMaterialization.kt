@file:kotlin.jvm.JvmName("StringsKt")
package kotlin.text

import java.util.ArrayList

public fun CharSequence.withIndex(): Iterable<IndexedValue<Char>> {
    val source = this
    return kotlin.collections.IndexingIterable(object : Iterable<Char> {
        override fun iterator(): Iterator<Char> = source.iterator()
    })
}

inline fun CharSequence.toList(): List<Char> {
    return when (length) {
        0 -> emptyList()
        1 -> listOf(this[0])
        else -> {
            val result = ArrayList<Char>(length)
            for (c in this) result.add(c)
            result
        }
    }
}

@SinceKotlin("1.2")
fun CharSequence.zipWithNext(): List<Pair<Char, Char>> {
    return zipWithNext { a, b -> Pair(a, b) }
}

inline fun <R> CharSequence.zipWithNext(transform: (Char, Char) -> R): List<R> {
    val size = length - 1
    if (size < 1) return emptyList()
    val result = ArrayList<R>(size)
    var index = 0
    while (index < size) {
        result.add(transform(this[index], this[index + 1]))
        index++
    }
    return result
}

public fun CharSequence.toMutableList(): MutableList<Char> = toCollection(ArrayList<Char>(length))
