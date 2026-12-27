package kotlin.sequences

@IgnorableReturnValue
public inline fun <T, R, C : MutableCollection<in R>> Sequence<T>.mapIndexedTo(
    destination: C,
    transform: (index: Int, T) -> R
): C {
    val iterator = this.iterator()
    var index = 0
    while (iterator.hasNext()) {
        val element = iterator.next()
        val current = index
        index += 1
        if (current < 0) throw ArithmeticException("Index overflow has happened.")
        destination.add(transform(current, element))
    }
    return destination
}

@IgnorableReturnValue
public inline fun <T, C : MutableCollection<in T>> Sequence<T>.filterIndexedTo(
    destination: C,
    predicate: (index: Int, T) -> @kotlin.jvm.JvmSuppressWildcards Boolean
): C {
    val iterator = this.iterator()
    var index = 0
    while (iterator.hasNext()) {
        val element = iterator.next()
        val current = index
        index += 1
        if (current < 0) throw ArithmeticException("Index overflow has happened.")
        if (predicate(current, element)) destination.add(element)
    }
    return destination
}

@IgnorableReturnValue
public inline fun <T, R : Any, C : MutableCollection<in R>> Sequence<T>.mapIndexedNotNullTo(
    destination: C,
    transform: (index: Int, T) -> R?
): C {
    val iterator = this.iterator()
    var index = 0
    while (iterator.hasNext()) {
        val element = iterator.next()
        val current = index
        index += 1
        if (current < 0) throw ArithmeticException("Index overflow has happened.")
        val item = transform(current, element)
        if (item != null) destination.add(item)
    }
    return destination
}
