@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

@IgnorableReturnValue
public inline fun <T, R : Any, C : MutableCollection<in R>> Iterable<T>.mapIndexedNotNullTo(
    destination: C,
    transform: (Int, T) -> R?
): C {
    var index = 0
    for (element in this) {
        if (index < 0) throw ArithmeticException("Index overflow has happened.")
        val transformed = transform(index, element)
        if (transformed != null) destination.add(transformed)
        index += 1
    }
    return destination
}

@IgnorableReturnValue
public inline fun <T, R, C : MutableCollection<in R>> Iterable<T>.mapIndexedTo(
    destination: C,
    transform: (Int, T) -> R
): C {
    var index = 0
    for (element in this) {
        if (index < 0) throw ArithmeticException("Index overflow has happened.")
        destination.add(transform(index, element))
        index += 1
    }
    return destination
}

@IgnorableReturnValue
public inline fun <T, R : Any, C : MutableCollection<in R>> Iterable<T>.mapNotNullTo(
    destination: C,
    transform: (T) -> R?
): C {
    for (element in this) {
        val transformed = transform(element)
        if (transformed != null) destination.add(transformed)
    }
    return destination
}
