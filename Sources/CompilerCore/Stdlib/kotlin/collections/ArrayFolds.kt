package kotlin.collections

public inline fun <T, R> Array<out T>.fold(initial: R, operation: (R, T) -> R): R =
    foldIndexed<T, R>(initial) { _, accumulator, element -> operation(accumulator, element) }
