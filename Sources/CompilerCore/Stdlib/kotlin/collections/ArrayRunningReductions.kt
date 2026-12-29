@file:kotlin.jvm.JvmName("ArraysKt")

package kotlin.collections

public inline fun <S, T : S> Array<out T>.runningReduce(operation: (S, T) -> S): List<S> =
    runningReduceIndexed<S, T> { _, accumulator, element -> operation(accumulator, element) }

public inline fun <S, T : S> Array<out T>.runningReduceIndexed(operation: (Int, S, T) -> S): List<S> {
    if (size == 0) return emptyList()
    val result = mutableListOf<S>()
    var accumulator: S = this[0]
    result.add(accumulator)
    var index = 1
    while (index < size) {
        accumulator = operation(index, accumulator, this[index])
        result.add(accumulator)
        index++
    }
    return result
}
