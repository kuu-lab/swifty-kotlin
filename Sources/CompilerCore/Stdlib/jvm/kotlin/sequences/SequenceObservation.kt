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
