package kotlin.sequences

public fun <T> Iterable<T>.asSequence(): Sequence<T> {
    val source = this
    return object : Sequence<T> {
        override fun iterator(): Iterator<T> = source.iterator()
    }
}

public fun <T> Iterator<T>.asSequence(): Sequence<T> {
    val source = this
    var used = false
    return object : Sequence<T> {
        override fun iterator(): Iterator<T> {
            if (used) throw IllegalStateException("Sequence can be consumed only once.")
            used = true
            return source
        }
    }
}

public fun <T> Sequence<T>.asSequence(): Sequence<T> = this

public fun <T> Sequence<T>.asIterable(): Iterable<T> {
    val source = this
    return object : Iterable<T> {
        override fun iterator(): Iterator<T> = source.iterator()
    }
}
