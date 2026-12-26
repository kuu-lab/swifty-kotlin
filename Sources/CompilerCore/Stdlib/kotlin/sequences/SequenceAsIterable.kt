@file:kotlin.jvm.JvmName("SequencesKt")
package kotlin.sequences

public fun <T> Sequence<T>.asIterable(): Iterable<T> {
    val source = this
    return object: Iterable<T> {
        override fun iterator(): Iterator<T> = source.iterator()
    }
}
