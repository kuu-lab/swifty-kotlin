@file:kotlin.jvm.JvmName("SequencesKt")
package kotlin.sequences







@kotlin.jvm.JvmName("flatMapIndexedSequence")
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
public fun <T, R> Sequence<T>.flatMapIndexed(transform: (Int, T) -> Sequence<R>): Sequence<R> {
    val source = this
    return object : Sequence<R> {
        override fun iterator(): Iterator<R> = object : Iterator<R> {
            val sourceIterator = source.iterator()
            var index = 0
            var currentIterator: Iterator<R> = emptySequence<R>().iterator()

            fun ensureNext() {
                while (!currentIterator.hasNext()) {
                    if (!sourceIterator.hasNext()) return
                    currentIterator = transform(index, sourceIterator.next()).iterator()
                    index = index + 1
                }
            }

            override fun hasNext(): Boolean {
                ensureNext()
                return currentIterator.hasNext()
            }

            override fun next(): R {
                ensureNext()
                if (!currentIterator.hasNext()) throw NoSuchElementException()
                return currentIterator.next()
            }
        }
    }
}

@kotlin.jvm.JvmName("flatMapIndexedIterable")
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
public fun <T, R> Sequence<T>.flatMapIndexed(transform: (Int, T) -> Iterable<R>): Sequence<R> {
    val source = this
    return object : Sequence<R> {
        override fun iterator(): Iterator<R> = object : Iterator<R> {
            val sourceIterator = source.iterator()
            var index = 0
            var currentIterator: Iterator<R> = emptySequence<R>().iterator()

            fun ensureNext() {
                while (!currentIterator.hasNext()) {
                    if (!sourceIterator.hasNext()) return
                    currentIterator = transform(index, sourceIterator.next()).iterator()
                    index = index + 1
                }
            }

            override fun hasNext(): Boolean {
                ensureNext()
                return currentIterator.hasNext()
            }

            override fun next(): R {
                ensureNext()
                if (!currentIterator.hasNext()) throw NoSuchElementException()
                return currentIterator.next()
            }
        }
    }
}
