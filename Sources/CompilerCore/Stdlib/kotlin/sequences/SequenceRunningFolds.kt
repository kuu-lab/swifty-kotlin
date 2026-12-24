package kotlin.sequences

@SinceKotlin("1.4")
public fun <T, R> Sequence<T>.scan(initial: R, operation: (acc: R, T) -> R): Sequence<R> =
    runningFoldLazily<T, R>(initial, indexed = false) { _, accumulator, value -> operation(accumulator, value) }

@SinceKotlin("1.4")
public fun <T, R> Sequence<T>.scanIndexed(initial: R, operation: (index: Int, acc: R, T) -> R): Sequence<R> =
    runningFoldLazily<T, R>(initial, indexed = true, operation = operation)

@SinceKotlin("1.4")
public fun <T, R> Sequence<T>.runningFold(initial: R, operation: (acc: R, T) -> R): Sequence<R> =
    runningFoldLazily<T, R>(initial, indexed = false) { _, accumulator, value -> operation(accumulator, value) }

@SinceKotlin("1.4")
public fun <T, R> Sequence<T>.runningFoldIndexed(initial: R, operation: (index: Int, acc: R, T) -> R): Sequence<R> =
    runningFoldLazily<T, R>(initial, indexed = true, operation = operation)

private fun <T, R> Sequence<T>.runningFoldLazily(
    initial: R,
    indexed: Boolean,
    operation: (Int, R, T) -> R,
): Sequence<R> {
    val source = this
    return object : Sequence<R> {
        override fun iterator(): Iterator<R> = object : Iterator<R> {
            private var upstream: Iterator<T>? = null
            private var accumulator: R = initial
            // The first value is the seed, which needs no upstream iterator.
            private var ready = true
            private var done = false
            private var failed = false
            private var index = 0

            override fun hasNext(): Boolean {
                if (ready) return true
                if (done) return false
                if (failed) throw IllegalStateException("Iterator has failed.")

                failed = true
                val existing = upstream
                val iterator: Iterator<T>
                if (existing == null) {
                    iterator = source.iterator()
                    upstream = iterator
                } else {
                    iterator = existing
                }
                if (!iterator.hasNext()) {
                    done = true
                    failed = false
                    return false
                }

                // The seeded Kotlin fold pulls its element before the index check.
                val value = iterator.next()
                val currentIndex = if (indexed) {
                    val current = index
                    index += 1
                    if (current < 0) throw ArithmeticException("Index overflow has happened.")
                    current
                } else 0
                accumulator = operation(currentIndex, accumulator, value)
                ready = true
                failed = false
                return true
            }

            override fun next(): R {
                if (!hasNext()) throw NoSuchElementException()
                ready = false
                return accumulator
            }
        }
    }
}
