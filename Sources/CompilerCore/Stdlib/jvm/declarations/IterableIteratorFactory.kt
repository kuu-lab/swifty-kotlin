package kotlin.collections

// Consumers inline this ordinary body against either our or stock stdlib.
// Do not reference the producer-only published implementation class here.
@kotlin.internal.InlineOnly
public inline fun <T> Iterable(crossinline iterator: () -> Iterator<T>): Iterable<T> {
    val iteratorProducer = { iterator() }
    return object : Iterable<T> {
        override fun iterator(): Iterator<T> = iteratorProducer()
    }
}
