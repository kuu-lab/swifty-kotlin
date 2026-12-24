package kotlin.sequences

@IgnorableReturnValue
public inline fun <T, R, C : MutableCollection<in R>> Sequence<T>.flatMapTo(
    destination: C,
    transform: (T) -> Sequence<@kotlin.jvm.JvmWildcard R>
): C {
    val iterator = this.iterator()
    while (iterator.hasNext()) {
        val nested = transform(iterator.next()).iterator()
        while (nested.hasNext()) destination.add(nested.next())
    }
    return destination
}
