@file:kotlin.jvm.JvmName("SequencesKt")
package kotlin.sequences

// Keep the old owned JVM entry point for Java clients compiled before the
// Sequence-returning overload acquired its official flatMapIndexedSequence name.
@PublishedApi
@kotlin.jvm.JvmName("flatMapIndexed")
internal fun <T, R> Sequence<T>.flatMapIndexedLegacySequence(
    transform: (Int, T) -> Sequence<R>
): Sequence<R> = flatMapIndexed(transform)
