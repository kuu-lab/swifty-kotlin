@file:kotlin.jvm.JvmName("SequencesKt")

package kotlin.sequences

// Keep the escaping wrapper named: external Kotlin/JVM bytecode inlining
// cannot currently regenerate our anonymous-object subclass constructor.
@PublishedApi
internal class SequenceFromIterator<T>(private val supplier: () -> Iterator<T>) : Sequence<T> {
    override fun iterator(): Iterator<T> = supplier()
}

@kotlin.internal.InlineOnly
public inline fun <T> Sequence(crossinline iterator: () -> Iterator<T>): Sequence<T> =
    SequenceFromIterator { iterator() }
