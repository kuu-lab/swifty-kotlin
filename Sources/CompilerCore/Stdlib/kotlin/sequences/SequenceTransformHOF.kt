package kotlin.sequences

import kotlin.collections.IndexedValue

// MIGRATION-SEQ-002 / KSP-441

private class TransformingSequence<T, R>(
    private val source: Sequence<T>,
    private val transform: (T) -> R
) : Sequence<R> {
    override fun iterator(): Iterator<R> = object : Iterator<R> {
        private val sourceIterator = source.iterator()

        override fun hasNext(): Boolean = sourceIterator.hasNext()
        override fun next(): R = transform(sourceIterator.next())
    }
}

public fun <T, R> Sequence<T>.map(transform: (T) -> R): Sequence<R> {
    return TransformingSequence(this, transform)
}

public fun <T, R> Sequence<T>.mapIndexed(transform: (Int, T) -> R): Sequence<R> {
    val source = this
    return object : Sequence<R> {
        override fun iterator(): Iterator<R> = object : Iterator<R> {
            val sourceIterator = source.iterator()
            var index = 0
            override fun hasNext(): Boolean = sourceIterator.hasNext()
            override fun next(): R {
                // Upstream TransformingIndexedSequence.next() does not probe
                // hasNext() here: an extra source hasNext() per element is
                // observable through iterator side effects (KUU-3809). An
                // exhausted sourceIterator.next() throws NoSuchElementException
                // on its own.
                return transform(checkIndexOverflow(index++), sourceIterator.next())
            }
        }
    }
}

public fun <T, R : Any> Sequence<T>.mapNotNull(transform: (T) -> R?): Sequence<R> =
    TransformingSequence<T, R?>(this, transform).nonNullFilteringSequence<R>()

public fun <T> Sequence<T>.filter(predicate: (T) -> Boolean): Sequence<T> {
    return filterWithSendWhen(true, predicate)
}

public fun <T> Sequence<T>.filterNot(predicate: (T) -> Boolean): Sequence<T> {
    return filterWithSendWhen(false, predicate)
}

private fun <T> Sequence<T>.filterWithSendWhen(sendWhen: Boolean, predicate: (T) -> Boolean): Sequence<T> {
    val source = this
    return object : Sequence<T> {
        override fun iterator(): Iterator<T> = object : Iterator<T> {
            val sourceIterator = source.iterator()
            var nextState = -2
            var nextItem: T? = null

            override fun hasNext(): Boolean {
                if (nextState == -1) return false
                if (nextState == 0) return true
                while (sourceIterator.hasNext()) {
                    val item = sourceIterator.next()
                    if (predicate(item) == sendWhen) {
                        nextItem = item
                        nextState = 0
                        return true
                    }
                }
                nextState = -1
                return false
            }

            override fun next(): T {
                if (!hasNext()) throw NoSuchElementException()
                nextState = -2
                @Suppress("UNCHECKED_CAST")
                val result = nextItem as T
                nextItem = null
                return result
            }
        }
    }
}

public fun <T> Sequence<T>.filterIndexed(predicate: (Int, T) -> Boolean): Sequence<T> {
    val source = this
    return object : Sequence<T> {
        override fun iterator(): Iterator<T> = object : Iterator<T> {
            val sourceIterator = source.iterator()
            var index = 0
            var nextState = -2
            var nextItem: T? = null

            override fun hasNext(): Boolean {
                if (nextState == -1) return false
                if (nextState == 0) return true
                while (sourceIterator.hasNext()) {
                    val currentIndex = checkIndexOverflow(index++)
                    val item = sourceIterator.next()
                    if (predicate(currentIndex, item)) {
                        nextItem = item
                        nextState = 0
                        return true
                    }
                }
                nextState = -1
                return false
            }

            override fun next(): T {
                if (!hasNext()) throw NoSuchElementException()
                nextState = -2
                @Suppress("UNCHECKED_CAST")
                val result = nextItem as T
                nextItem = null
                return result
            }
        }
    }
}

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
                val currentIndex = checkIndexOverflow(index++)
                val item = sourceIterator.next()
                action(currentIndex, item)
                return item
            }
        }
    }
}

public fun <T, R : Any> Sequence<T>.mapIndexedNotNull(transform: (Int, T) -> R?): Sequence<R> {
    val source = this
    return object : Sequence<R> {
        override fun iterator(): Iterator<R> = object : Iterator<R> {
            val sourceIterator = source.iterator()
            var index = 0
            var nextState = -2
            var nextItem: R? = null

            fun compute() {
                if (nextState == 0 || nextState == -1) return
                while (sourceIterator.hasNext()) {
                    val currentIndex = checkIndexOverflow(index++)
                    val item = sourceIterator.next()
                    val transformed = transform(currentIndex, item)
                    if (transformed != null) {
                        nextItem = transformed
                        nextState = 0
                        return
                    }
                }
                nextState = -1
            }

            override fun hasNext(): Boolean {
                compute()
                return nextState == 0
            }

            override fun next(): R {
                if (!hasNext()) throw NoSuchElementException()
                nextState = -2
                @Suppress("UNCHECKED_CAST")
                val result = nextItem as R
                nextItem = null
                return result
            }
        }
    }
}

public fun <T, R> Sequence<T>.flatMap(transform: (T) -> Sequence<R>): Sequence<R> {
    val source = this
    return object : Sequence<R> {
        override fun iterator(): Iterator<R> = object : Iterator<R> {
            val sourceIterator = source.iterator()
            var currentIterator: Iterator<R>? = null
            var ready = false
            var done = false

            fun ensureNext(): Boolean {
                val current = currentIterator
                if (current != null) {
                    if (current.hasNext()) {
                        ready = true
                        return true
                    }
                }
                while (sourceIterator.hasNext()) {
                    val next = transform(sourceIterator.next()).iterator()
                    if (next.hasNext()) {
                        currentIterator = next
                        ready = true
                        return true
                    }
                }
                done = true
                currentIterator = null
                return false
            }

            override fun hasNext(): Boolean {
                if (done) return false
                if (ready) return true
                return ensureNext()
            }

            override fun next(): R {
                if (!hasNext()) throw NoSuchElementException()
                ready = false
                return currentIterator!!.next()
            }
        }
    }
}

@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
public fun <T, R> Sequence<T>.flatMap(transform: (T) -> Iterable<R>): Sequence<R> {
    val source = this
    return object : Sequence<R> {
        override fun iterator(): Iterator<R> = object : Iterator<R> {
            val sourceIterator = source.iterator()
            var currentIterator: Iterator<R>? = null
            var ready = false
            var done = false

            fun ensureNext(): Boolean {
                val current = currentIterator
                if (current != null) {
                    if (current.hasNext()) {
                        ready = true
                        return true
                    }
                }
                while (sourceIterator.hasNext()) {
                    val next = transform(sourceIterator.next()).iterator()
                    if (next.hasNext()) {
                        currentIterator = next
                        ready = true
                        return true
                    }
                }
                done = true
                currentIterator = null
                return false
            }

            override fun hasNext(): Boolean {
                if (done) return false
                if (ready) return true
                return ensureNext()
            }

            override fun next(): R {
                if (!hasNext()) throw NoSuchElementException()
                ready = false
                return currentIterator!!.next()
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
            var sourceIterator: Iterator<T>? = null
            var currentIterator: Iterator<R>? = null
            var index = 0
            var state = -2

            override fun hasNext(): Boolean {
                if (state == 0) return true
                if (state == -1) return false
                if (state == -3) throw IllegalStateException("Iterator has failed.")
                if (state == 1) {
                    if (currentIterator!!.hasNext()) {
                        state = 0
                        return true
                    }
                    currentIterator = null
                }
                state = -3
                if (sourceIterator == null) sourceIterator = source.iterator()
                val iterator = sourceIterator!!
                while (iterator.hasNext()) {
                    val element = iterator.next()
                    val currentIndex = index++
                    if (currentIndex < 0) throw ArithmeticException("Index overflow has happened.")
                    val inner = transform(currentIndex, element).iterator()
                    if (inner.hasNext()) {
                        currentIterator = inner
                        state = 0
                        return true
                    }
                }
                state = -1
                return false
            }

            override fun next(): R {
                if (!hasNext()) throw NoSuchElementException()
                state = 1
                return currentIterator!!.next()
            }
        }
    }
}

@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
public fun <T, R> Sequence<T>.flatMapIndexed(transform: (Int, T) -> Iterable<R>): Sequence<R> {
    val source = this
    return object : Sequence<R> {
        override fun iterator(): Iterator<R> = object : Iterator<R> {
            var sourceIterator: Iterator<T>? = null
            var currentIterator: Iterator<R>? = null
            var index = 0
            var state = -2

            override fun hasNext(): Boolean {
                if (state == 0) return true
                if (state == -1) return false
                if (state == -3) throw IllegalStateException("Iterator has failed.")
                if (state == 1) {
                    if (currentIterator!!.hasNext()) {
                        state = 0
                        return true
                    }
                    currentIterator = null
                }
                state = -3
                if (sourceIterator == null) sourceIterator = source.iterator()
                val iterator = sourceIterator!!
                while (iterator.hasNext()) {
                    val element = iterator.next()
                    val currentIndex = index++
                    if (currentIndex < 0) throw ArithmeticException("Index overflow has happened.")
                    val inner = transform(currentIndex, element).iterator()
                    if (inner.hasNext()) {
                        currentIterator = inner
                        state = 0
                        return true
                    }
                }
                state = -1
                return false
            }

            override fun next(): R {
                if (!hasNext()) throw NoSuchElementException()
                state = 1
                return currentIterator!!.next()
            }
        }
    }
}

public fun <T> Sequence<Sequence<T>>.flatten(): Sequence<T> {
    val source = this
    return object : Sequence<T> {
        override fun iterator(): Iterator<T> = object : Iterator<T> {
            val sourceIterator = source.iterator()
            var currentIterator: Iterator<T>? = null
            var ready = false
            var done = false

            fun ensureNext(): Boolean {
                val current = currentIterator
                if (current != null) {
                    if (current.hasNext()) {
                        ready = true
                        return true
                    }
                }
                while (sourceIterator.hasNext()) {
                    val next = sourceIterator.next().iterator()
                    if (next.hasNext()) {
                        currentIterator = next
                        ready = true
                        return true
                    }
                }
                done = true
                currentIterator = null
                return false
            }

            override fun hasNext(): Boolean {
                if (done) return false
                if (ready) return true
                return ensureNext()
            }

            override fun next(): T {
                if (!hasNext()) throw NoSuchElementException()
                ready = false
                return currentIterator!!.next()
            }
        }
    }
}

public fun <T> Sequence<Iterable<T>>.flatten(): Sequence<T> {
    val source = this
    return object : Sequence<T> {
        override fun iterator(): Iterator<T> = object : Iterator<T> {
            val sourceIterator = source.iterator()
            var currentIterator: Iterator<T>? = null
            var ready = false
            var done = false

            fun ensureNext(): Boolean {
                val current = currentIterator
                if (current != null) {
                    if (current.hasNext()) {
                        ready = true
                        return true
                    }
                }
                while (sourceIterator.hasNext()) {
                    val next = sourceIterator.next().iterator()
                    if (next.hasNext()) {
                        currentIterator = next
                        ready = true
                        return true
                    }
                }
                done = true
                currentIterator = null
                return false
            }

            override fun hasNext(): Boolean {
                if (done) return false
                if (ready) return true
                return ensureNext()
            }

            override fun next(): T {
                if (!hasNext()) throw NoSuchElementException()
                ready = false
                return currentIterator!!.next()
            }
        }
    }
}

public fun <T : Any> Sequence<T?>.filterNotNull(): Sequence<T> = nonNullFilteringSequence<T>()

private fun <T : Any> Sequence<T?>.nonNullFilteringSequence(): Sequence<T> {
    @Suppress("UNCHECKED_CAST")
    return filterWithSendWhen<T?>(false) { item -> item == null } as Sequence<T>
}

public fun <T : Any> Sequence<T?>.requireNoNulls(): Sequence<T> {
    val source = this
    return TransformingSequence<T?, T>(source) { item ->
        if (item == null) throw IllegalArgumentException("null element found in $source.")
        @Suppress("UNCHECKED_CAST")
        item as T
    }
}
