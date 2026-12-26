@file:kotlin.jvm.JvmName("ArraysKt")

package kotlin.collections

public inline fun <T, R, C : MutableCollection<in R>> Array<out T>.mapTo(
    destination: C, transform: (T) -> R
): C {
    for (element in this) destination.add(transform(element))
    return destination
}

public inline fun <T, C : MutableCollection<in T>> Array<out T>.filterTo(
    destination: C, predicate: (T) -> Boolean
): C {
    for (element in this) if (predicate(element)) destination.add(element)
    return destination
}
