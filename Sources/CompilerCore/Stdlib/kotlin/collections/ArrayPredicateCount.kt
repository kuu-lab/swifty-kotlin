package kotlin.collections

public inline fun <T> Array<out T>.count(predicate: (T) -> @kotlin.jvm.JvmSuppressWildcards Boolean): Int {
    var count = 0
    var i = 0
    val sz = this.size
    while (i < sz) {
        if (predicate(this[i])) count++
        i++
    }
    return count
}
