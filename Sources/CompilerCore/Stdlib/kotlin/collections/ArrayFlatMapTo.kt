package kotlin.collections

@IgnorableReturnValue
public inline fun <T, R, C : MutableCollection<in R>> Array<out T>.flatMapTo(
    destination: C, transform: (T) -> Iterable<@kotlin.jvm.JvmWildcard R>
): C {
    for (element in this) destination.addAll(transform(element))
    return destination
}
