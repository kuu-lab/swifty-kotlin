@file:kotlin.jvm.JvmName("SequencesKt")
package kotlin.sequences

public fun <T : Any> Sequence<T?>.filterNotNull(): Sequence<T> {
    val source = this
    return object : Sequence<T> {
        override fun iterator(): Iterator<T> = object : Iterator<T> {
            val sourceIterator = source.iterator()
            var nextState = -2
            var nextItem: T? = null

            fun compute() {
                if (nextState == 0 || nextState == -1) return
                while (sourceIterator.hasNext()) {
                    val item = sourceIterator.next()
                    if (item != null) {
                        nextItem = item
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

            override fun next(): T {
                if (!hasNext()) throw NoSuchElementException()
                nextState = -2
                val result = nextItem as T
                nextItem = null
                return result
            }
        }
    }
}

public fun <T : Any> Sequence<T?>.requireNoNulls(): Sequence<T> {
    val source = this
    return object : Sequence<T> {
        override fun iterator(): Iterator<T> = object : Iterator<T> {
            val sourceIterator = source.iterator()

            override fun hasNext(): Boolean = sourceIterator.hasNext()

            override fun next(): T {
                val item = sourceIterator.next()
                if (item == null) throw IllegalArgumentException("null element found in sequence")
                return item as T
            }
        }
    }
}
