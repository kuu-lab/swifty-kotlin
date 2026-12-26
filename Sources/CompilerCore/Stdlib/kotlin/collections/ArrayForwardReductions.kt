@file:kotlin.jvm.JvmName("ArraysKt")

package kotlin.collections

public inline fun <S, T : S> Array<out T>.reduce(operation: (S, T) -> S): S {
    if (this.size == 0) throw UnsupportedOperationException("Empty array can't be reduced.")
    var acc: S = this[0]
    var i = 1
    val sz = this.size
    while (i < sz) {
        acc = operation(acc, this[i])
        i++
    }
    return acc
}

public inline fun <S, T : S> Array<out T>.reduceIndexed(operation: (Int, S, T) -> S): S {
    if (this.size == 0) throw UnsupportedOperationException("Empty array can't be reduced.")
    var acc: S = this[0]
    var i = 1
    val sz = this.size
    while (i < sz) {
        acc = operation(i, acc, this[i])
        i++
    }
    return acc
}

public inline fun <S, T : S> Array<out T>.reduceOrNull(operation: (S, T) -> S): S? {
    if (this.size == 0) return null
    var acc: S = this[0]
    var i = 1
    val sz = this.size
    while (i < sz) {
        acc = operation(acc, this[i])
        i++
    }
    return acc
}

public inline fun <S, T : S> Array<out T>.reduceIndexedOrNull(operation: (Int, S, T) -> S): S? {
    if (this.size == 0) return null
    var acc: S = this[0]
    var i = 1
    val sz = this.size
    while (i < sz) {
        acc = operation(i, acc, this[i])
        i++
    }
    return acc
}
