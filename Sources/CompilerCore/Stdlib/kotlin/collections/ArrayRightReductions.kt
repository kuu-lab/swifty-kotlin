@file:kotlin.jvm.JvmName("ArraysKt")

package kotlin.collections

public inline fun <T, R> Array<out T>.foldRight(initial: R, operation: (T, R) -> R): R {
    var accumulator = initial
    var index = size - 1
    while (index >= 0) {
        accumulator = operation(this[index], accumulator)
        index--
    }
    return accumulator
}

public inline fun <S, T : S> Array<out T>.reduceRight(operation: (T, S) -> S): S {
    if (size == 0) throw UnsupportedOperationException("Empty array can't be reduced.")
    var accumulator: S = this[size - 1]
    var index = size - 2
    while (index >= 0) {
        accumulator = operation(this[index], accumulator)
        index--
    }
    return accumulator
}

public inline fun <S, T : S> Array<out T>.reduceRightIndexed(operation: (Int, T, S) -> S): S {
    if (size == 0) throw UnsupportedOperationException("Empty array can't be reduced.")
    var accumulator: S = this[size - 1]
    var index = size - 2
    while (index >= 0) {
        accumulator = operation(index, this[index], accumulator)
        index--
    }
    return accumulator
}
