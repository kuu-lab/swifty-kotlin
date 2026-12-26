package kotlin.sequences

@SinceKotlin("1.4")
public fun <S, T : S> Sequence<T>.runningReduce(operation: (acc: S, T) -> S): Sequence<S> =
    runningReduceLazily<S, T>(indexed = false) { _, accumulator, value -> operation(accumulator, value) }

@SinceKotlin("1.4")
public fun <S, T : S> Sequence<T>.runningReduceIndexed(operation: (index: Int, acc: S, T) -> S): Sequence<S> =
    runningReduceLazily<S, T>(indexed = true, operation = operation)

private fun <S, T : S> Sequence<T>.runningReduceLazily(
    indexed: Boolean,
    operation: (Int, S, T) -> S,
): Sequence<S> {
    val source = this
    return object : Sequence<S> {
        override fun iterator(): Iterator<S> = object : Iterator<S> {
            private var upstream: Iterator<T>? = null
            private var accumulator: S? = null
            private var started = false
            private var ready = false
            private var done = false
            private var failed = false
            private var index = 1

            @Suppress("UNCHECKED_CAST")
            override fun hasNext(): Boolean {
                if (ready) return true
                if (done) return false
                if (failed) throw IllegalStateException("Iterator has failed.")

                // Match the sequence builder: opening the upstream and computing
                // the next value are deferred until demand. If either throws,
                // this iterator cannot resume.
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

                val currentIndex = if (started && indexed) {
                    val current = index
                    index += 1
                    if (current < 0) throw ArithmeticException("Index overflow has happened.")
                    current
                } else 0
                val value = iterator.next()
                accumulator = if (started) operation(currentIndex, accumulator as S, value) else value
                started = true
                ready = true
                failed = false
                return true
            }

            @Suppress("UNCHECKED_CAST")
            override fun next(): S {
                if (!hasNext()) throw NoSuchElementException()
                ready = false
                return accumulator as S
            }
        }
    }
}
