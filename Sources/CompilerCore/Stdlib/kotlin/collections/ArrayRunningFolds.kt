@file:kotlin.jvm.JvmName("ArraysKt")

package kotlin.collections

public inline fun <T, R> Array<out T>.scan(initial: R, operation: (R, T) -> R): List<R> =
    runningFold(initial, operation)

public inline fun <T, R> Array<out T>.scanIndexed(initial: R, operation: (Int, R, T) -> R): List<R> {
    if (size == 0) return listOf(initial)
    val result = mutableListOf<R>()
    var accumulator = initial
    result.add(accumulator)
    var index = 0
    while (index < size) {
        accumulator = operation(index, accumulator, this[index])
        result.add(accumulator)
        index++
    }
    return result
}

public inline fun <T, R> Array<out T>.runningFold(initial: R, operation: (R, T) -> R): List<R> {
    if (size == 0) return listOf(initial)
    val result = mutableListOf<R>()
    var accumulator = initial
    result.add(accumulator)
    for (element in this) {
        accumulator = operation(accumulator, element)
        result.add(accumulator)
    }
    return result
}

public inline fun <T, R> Array<out T>.runningFoldIndexed(
    initial: R,
    operation: (Int, R, T) -> R
): List<R> = scanIndexed(initial, operation)
