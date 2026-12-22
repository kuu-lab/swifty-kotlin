@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

inline fun <T, R> Iterable<T>.map(transform: (T) -> R): List<R> { val result = mutableListOf<R>(); for (item in this) result.add(transform(item)); return result }

inline fun <T, R, C : MutableCollection<in R>> Iterable<T>.mapTo(destination: C, transform: (T) -> R): C {
    for (item in this) destination.add(transform(item))
    return destination
}

inline fun <T, R> Iterable<T>.mapIndexed(transform: (Int, T) -> R): List<R> { val result = mutableListOf<R>(); var index = 0; for (item in this) { result.add(transform(index, item)); index++ }; return result }

inline fun <T, R: Any> Iterable<T>.mapNotNull(transform: (T) -> R?): List<R> { val result = mutableListOf<R>(); for (item in this) { val mapped = transform(item); if (mapped != null) result.add(mapped) }; return result }
