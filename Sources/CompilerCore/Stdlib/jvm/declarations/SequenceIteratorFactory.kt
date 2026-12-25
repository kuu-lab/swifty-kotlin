package kotlin.sequences

// Consumers inline this ordinary body against either our or stock stdlib.
// Do not reference the producer-only published implementation class here.
@kotlin.internal.InlineOnly
public inline fun <T> Sequence(crossinline iterator: () -> Iterator<T>): Sequence<T> {
    val iteratorProducer = { iterator() }
    return object : Sequence<T> {
        override fun iterator(): Iterator<T> = iteratorProducer()
    }
}
