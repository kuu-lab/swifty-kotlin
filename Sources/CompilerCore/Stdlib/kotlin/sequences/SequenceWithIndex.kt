package kotlin.sequences

public fun <T> Sequence<T>.withIndex(): Sequence<IndexedValue<T>> {
    val source = this
    return object : Sequence<IndexedValue<T>> {
        override fun iterator(): Iterator<IndexedValue<T>> = object : Iterator<IndexedValue<T>> {
            val sourceIterator = source.iterator()
            var index = 0

            override fun hasNext(): Boolean = sourceIterator.hasNext()

            override fun next(): IndexedValue<T> {
                val current = index
                index += 1
                if (current < 0) throw ArithmeticException("Index overflow has happened.")
                return IndexedValue(current, sourceIterator.next())
            }
        }
    }
}
