package kotlin.collections

public inline fun <T, R> Array<out T>.fold(initial: R, operation: (R, T) -> R): R {
    var acc = initial
    var i = 0
    val sz = this.size
    while (i < sz) {
        acc = operation(acc, this[i])
        i++
    }
    return acc
}
