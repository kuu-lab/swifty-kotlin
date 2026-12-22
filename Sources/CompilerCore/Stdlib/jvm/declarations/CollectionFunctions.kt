package kotlin.collections
inline fun <T, R: Comparable<R>> Iterable<T>.sortedBy(crossinline selector: (T) -> R?): List<T> = null!!
inline fun <T, R: Comparable<R>> Iterable<T>.sortedByDescending(crossinline selector: (T) -> R?): List<T> = null!!
fun <T> Iterable<T>.sortedWith(comparator: Comparator<in T>): List<T> = null!!
