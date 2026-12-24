package kotlin.sequences

public fun <T, R> Sequence<T>.runningFold(initial: R, operation: (R, T) -> R): Sequence<R> = null!!
fun <T> emptySequence(): Sequence<T> = null!!
fun <T> sequenceOf(element: T): Sequence<T> = null!!
fun <T> sequenceOf(vararg elements: T): Sequence<T> = null!!
fun <T: Any> generateSequence(nextFunction: () -> T?): Sequence<T> = null!!
fun <T: Any> generateSequence(seed: T?, nextFunction: (T) -> T?): Sequence<T> = null!!
fun <T: Any> generateSequence(seedFunction: () -> T?, nextFunction: (T) -> T?): Sequence<T> = null!!
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
fun <T, R> Sequence<T>.flatMap(transform: (T) -> Sequence<R>): Sequence<R> = null!!
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
@kotlin.jvm.JvmName("flatMapIterable")
fun <T, R> Sequence<T>.flatMap(transform: (T) -> Iterable<R>): Sequence<R> = null!!
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
@kotlin.jvm.JvmName("flatMapIndexedSequence")
fun <T, R> Sequence<T>.flatMapIndexed(transform: (Int, T) -> Sequence<R>): Sequence<R> = null!!
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
@kotlin.jvm.JvmName("flatMapIndexedIterable")
fun <T, R> Sequence<T>.flatMapIndexed(transform: (Int, T) -> Iterable<R>): Sequence<R> = null!!
@kotlin.jvm.JvmName("flattenSequenceOfIterable")
fun <T> Sequence<Iterable<T>>.flatten(): Sequence<T> = null!!
fun <T> Sequence<Sequence<T>>.flatten(): Sequence<T> = null!!
inline fun <T, R: Comparable<R>> Sequence<T>.sortedBy(crossinline selector: (T) -> R?): Sequence<T> = null!!
inline fun <T, R: Comparable<R>> Sequence<T>.sortedByDescending(crossinline selector: (T) -> R?): Sequence<T> = null!!
fun <K, V> Sequence<Pair<K, V>>.toMap(): Map<K, V> = null!!
