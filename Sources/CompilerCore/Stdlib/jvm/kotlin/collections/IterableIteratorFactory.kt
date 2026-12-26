@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

// Keep the escaping wrapper named: external Kotlin/JVM bytecode inlining
// cannot currently regenerate our anonymous-object subclass constructor.
@PublishedApi
internal class IterableFromIterator<T>(private val supplier: () -> Iterator<T>) : Iterable<T> {
    override fun iterator(): Iterator<T> = supplier()
}

@kotlin.internal.InlineOnly
public inline fun <T> Iterable(crossinline iterator: () -> Iterator<T>): Iterable<T> =
    IterableFromIterator { iterator() }
