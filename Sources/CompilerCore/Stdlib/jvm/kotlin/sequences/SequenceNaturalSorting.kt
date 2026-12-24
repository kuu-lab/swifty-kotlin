@file:kotlin.jvm.JvmName("SequencesKt")
package kotlin.sequences

public fun <T: Comparable<T>> Sequence<T>.sorted(): Sequence<T> {
    val source = this
    return object: Sequence<T> { override fun iterator(): Iterator<T> = source.asIterable().sorted().iterator() }
}
public fun <T: Comparable<T>> Sequence<T>.sortedDescending(): Sequence<T> {
    val source = this
    return object: Sequence<T> { override fun iterator(): Iterator<T> = source.asIterable().sortedDescending().iterator() }
}
