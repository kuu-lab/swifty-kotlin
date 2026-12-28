@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

public inline fun <T, R : Any> Iterable<T>.mapIndexedNotNull(transform: (Int, T) -> R?): List<R> {
    return mapIndexedNotNullTo<T, R, MutableList<R>>(mutableListOf<R>(), transform)
}

public inline fun <T, R> Iterable<T>.foldIndexed(initial: R, operation: (index: Int, acc: R, T) -> R): R {
    var index = 0
    var accumulator = initial
    for (element in this) {
        if (index < 0) throw ArithmeticException("Index overflow has happened.")
        accumulator = operation(index, accumulator, element)
        index += 1
    }
    return accumulator
}
