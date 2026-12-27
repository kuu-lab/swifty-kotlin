@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

@IgnorableReturnValue
public inline fun <T, R, C : MutableCollection<in R>> Iterable<T>.flatMapTo(
    destination: C,
    transform: (T) -> Iterable<R>
): C {
    for (element in this) {
        val nestedIterator = transform(element).iterator()
        while (nestedIterator.hasNext()) destination.add(nestedIterator.next())
    }
    return destination
}

@SinceKotlin("1.4")
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
@kotlin.jvm.JvmName("flatMapSequenceTo")
@IgnorableReturnValue
public inline fun <T, R, C : MutableCollection<in R>> Iterable<T>.flatMapTo(
    destination: C,
    transform: (T) -> Sequence<R>
): C {
    for (element in this) {
        val nestedIterator = transform(element).iterator()
        while (nestedIterator.hasNext()) destination.add(nestedIterator.next())
    }
    return destination
}
