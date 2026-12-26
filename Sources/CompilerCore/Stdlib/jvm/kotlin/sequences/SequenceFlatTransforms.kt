@file:kotlin.jvm.JvmName("SequencesKt")
package kotlin.sequences

@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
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

@kotlin.jvm.JvmName("flatMapIterable")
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
                if (current != null && current.hasNext()) {
                    ready = true
                    return true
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

@kotlin.jvm.JvmName("flattenSequenceOfIterable")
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
