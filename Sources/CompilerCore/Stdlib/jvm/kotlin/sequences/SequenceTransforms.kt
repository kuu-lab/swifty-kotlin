@file:kotlin.jvm.JvmName("SequencesKt")
package kotlin.sequences


public fun <T> Sequence<T>.onEach(action: (T) -> Unit): Sequence<T> {
    val source = this
    return object : Sequence<T> {
        override fun iterator(): Iterator<T> = object : Iterator<T> {
            val sourceIterator = source.iterator()
            override fun hasNext(): Boolean = sourceIterator.hasNext()
            override fun next(): T {
                val item = sourceIterator.next()
                action(item)
                return item
            }
        }
    }
}

public fun <T> Sequence<T>.onEachIndexed(action: (Int, T) -> Unit): Sequence<T> {
    val source = this
    return object : Sequence<T> {
        override fun iterator(): Iterator<T> = object : Iterator<T> {
            val sourceIterator = source.iterator()
            var index = 0
            override fun hasNext(): Boolean = sourceIterator.hasNext()
            override fun next(): T {
                val currentIndex = index
                index = index + 1
                val item = sourceIterator.next()
                action(currentIndex, item)
                return item
            }
        }
    }
}


@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
public fun <T, R> Sequence<T>.flatMap(transform: (T) -> Sequence<R>): Sequence<R> {
    val source = this
    return object : Sequence<R> {
        override fun iterator(): Iterator<R> = object : Iterator<R> {
            val sourceIterator = source.iterator()
            var currentIterator: Iterator<R> = emptySequence<R>().iterator()

            fun ensureNext() {
                while (!currentIterator.hasNext()) {
                    if (!sourceIterator.hasNext()) return
                    currentIterator = transform(sourceIterator.next()).iterator()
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

@kotlin.jvm.JvmName("flatMapIterable")
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
public fun <T, R> Sequence<T>.flatMap(transform: (T) -> Iterable<R>): Sequence<R> {
    val source = this
    return object : Sequence<R> {
        override fun iterator(): Iterator<R> = object : Iterator<R> {
            val sourceIterator = source.iterator()
            var currentIterator: Iterator<R> = emptySequence<R>().iterator()

            fun ensureNext() {
                while (!currentIterator.hasNext()) {
                    if (!sourceIterator.hasNext()) return
                    currentIterator = transform(sourceIterator.next()).iterator()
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

public fun <T> Sequence<Sequence<T>>.flatten(): Sequence<T> {
    val source = this
    return object : Sequence<T> {
        override fun iterator(): Iterator<T> = object : Iterator<T> {
            val sourceIterator = source.iterator()
            var currentIterator: Iterator<T> = emptySequence<T>().iterator()

            fun ensureNext() {
                while (!currentIterator.hasNext()) {
                    if (!sourceIterator.hasNext()) return
                    currentIterator = sourceIterator.next().iterator()
                }
            }

            override fun hasNext(): Boolean {
                ensureNext()
                return currentIterator.hasNext()
            }

            override fun next(): T {
                ensureNext()
                if (!currentIterator.hasNext()) throw NoSuchElementException()
                return currentIterator.next()
            }
        }
    }
}

@kotlin.jvm.JvmName("flattenSequenceOfIterable")
public fun <T> Sequence<Iterable<T>>.flatten(): Sequence<T> {
    val source = this
    return object : Sequence<T> {
        override fun iterator(): Iterator<T> = object : Iterator<T> {
            val sourceIterator = source.iterator()
            var currentIterator: Iterator<T> = emptySequence<T>().iterator()

            fun ensureNext() {
                while (!currentIterator.hasNext()) {
                    if (!sourceIterator.hasNext()) return
                    currentIterator = sourceIterator.next().iterator()
                }
            }

            override fun hasNext(): Boolean {
                ensureNext()
                return currentIterator.hasNext()
            }

            override fun next(): T {
                ensureNext()
                if (!currentIterator.hasNext()) throw NoSuchElementException()
                return currentIterator.next()
            }
        }
    }
}
