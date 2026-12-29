package kotlin.collections

public inline fun <T> Iterable<T>.filterIndexed(
    predicate: (index: Int, T) -> @kotlin.jvm.JvmSuppressWildcards Boolean
): List<T> = filterIndexedTo<T, MutableList<T>>(mutableListOf<T>(), predicate)
