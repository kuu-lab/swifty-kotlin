@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

@IgnorableReturnValue
public inline fun <T, K, M : MutableMap<in K, in T>> Iterable<T>.associateByTo(
    destination: M,
    keySelector: (T) -> K
): M {
    for (element in this) destination.put(keySelector(element), element)
    return destination
}

@IgnorableReturnValue
public inline fun <T, K, V, M : MutableMap<in K, in V>> Iterable<T>.associateByTo(
    destination: M,
    keySelector: (T) -> K,
    valueTransform: (T) -> V
): M {
    for (element in this) destination.put(keySelector(element), valueTransform(element))
    return destination
}

@SinceKotlin("1.3")
@IgnorableReturnValue
public inline fun <K, V, M : MutableMap<in K, in V>> Iterable<K>.associateWithTo(
    destination: M,
    valueSelector: (K) -> V
): M {
    for (element in this) destination.put(element, valueSelector(element))
    return destination
}
