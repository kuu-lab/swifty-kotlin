package kotlin.sequences

@IgnorableReturnValue
public inline fun <T, R, C : MutableCollection<in R>> Sequence<T>.mapTo(
    destination: C,
    transform: (T) -> R
): C {
    val iterator = this.iterator()
    while (iterator.hasNext()) destination.add(transform(iterator.next()))
    return destination
}

@IgnorableReturnValue
public inline fun <T, R : Any, C : MutableCollection<in R>> Sequence<T>.mapNotNullTo(
    destination: C,
    transform: (T) -> R?
): C {
    val iterator = this.iterator()
    while (iterator.hasNext()) {
        val item = transform(iterator.next())
        if (item != null) destination.add(item)
    }
    return destination
}
