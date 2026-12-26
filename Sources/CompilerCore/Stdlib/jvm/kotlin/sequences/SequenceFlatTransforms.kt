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

@kotlin.jvm.JvmName("flatMapIndexedIterable")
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
