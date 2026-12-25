@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

public fun <T> Iterable<T>.withIndex(): Iterable<IndexedValue<T>> = IndexingIterable(this)

public fun <T> Iterable<Iterable<T>>.flatten(): List<T> {
    val result = mutableListOf<T>()
    for (element in this) {
        for (nestedElement in element) result.add(nestedElement)
    }
    return result
}

public fun <T> Iterable<T>.asSequence(): kotlin.sequences.Sequence<T> {
    val source = this
    return object: kotlin.sequences.Sequence<T> {
        override fun iterator(): Iterator<T> = source.iterator()
    }
}
