@file:kotlin.jvm.JvmName("SequencesKt")

package kotlin.sequences

public operator fun <T> Sequence<T>.minus(element: T): Sequence<T> {
    val source = this
    return object : Sequence<T> {
        override fun iterator(): Iterator<T> {
            var removed = false
            return source.filter { item ->
                if (!removed && item == element) {
                    removed = true
                    false
                } else {
                    true
                }
            }.iterator()
        }
    }
}

public operator fun <T> Sequence<T>.minus(elements: Array<out T>): Sequence<T> {
    if (elements.isEmpty()) return this
    val source = this
    return object : Sequence<T> {
        override fun iterator(): Iterator<T> = source.filterNot { item ->
            elements.contains(item)
        }.iterator()
    }
}

public operator fun <T> Sequence<T>.minus(elements: Iterable<T>): Sequence<T> {
    val source = this
    return object : Sequence<T> {
        override fun iterator(): Iterator<T> {
            @Suppress("UNCHECKED_CAST")
            val removal = if (elements is Collection<*>) elements as Collection<T> else elements.toList()
            if (removal.isEmpty()) return source.iterator()
            return source.filterNot { item -> removal.contains(item) }.iterator()
        }
    }
}

public operator fun <T> Sequence<T>.minus(elements: Sequence<T>): Sequence<T> {
    val source = this
    return object : Sequence<T> {
        override fun iterator(): Iterator<T> {
            val removal = elements.toList()
            if (removal.isEmpty()) return source.iterator()
            return source.filterNot { item -> removal.contains(item) }.iterator()
        }
    }
}
