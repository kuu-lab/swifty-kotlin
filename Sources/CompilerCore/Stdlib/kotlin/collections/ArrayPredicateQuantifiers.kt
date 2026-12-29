package kotlin.collections

public inline fun <T> Array<out T>.any(predicate: (T) -> @kotlin.jvm.JvmSuppressWildcards Boolean): Boolean {
    var i = 0
    val sz = this.size
    while (i < sz) {
        if (predicate(this[i])) return true
        i++
    }
    return false
}

public inline fun <T> Array<out T>.all(predicate: (T) -> @kotlin.jvm.JvmSuppressWildcards Boolean): Boolean =
    !any<T> { element -> !predicate(element) }

public inline fun <T> Array<out T>.none(predicate: (T) -> @kotlin.jvm.JvmSuppressWildcards Boolean): Boolean =
    !any<T>(predicate)
