@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

inline fun <T> Iterable<T>.partition(predicate: (T) -> Boolean): Pair<List<T>, List<T>> { val yes = mutableListOf<T>(); val no = mutableListOf<T>(); for (item in this) { if (predicate(item)) yes.add(item) else no.add(item) }; return Pair(yes, no) }
inline fun <T, R> Iterable<T>.flatMap(transform: (T) -> Iterable<R>): List<R> { val result = mutableListOf<R>(); for (item in this) { val iterator = transform(item).iterator(); while (iterator.hasNext()) result.add(iterator.next()) }; return result }
inline fun <T, K> Iterable<T>.distinctBy(selector: (T) -> K): List<T> { val result = mutableListOf<T>(); val seen = mutableSetOf<K>(); for (item in this) if (seen.add(selector(item))) result.add(item); return result }

@SinceKotlin("1.4")
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
@kotlin.jvm.JvmName("flatMapSequence")
public inline fun <T, R> Iterable<T>.flatMap(transform: (T) -> Sequence<R>): List<R> {
    val result = mutableListOf<R>()
    for (element in this) {
        val nestedIterator = transform(element).iterator()
        while (nestedIterator.hasNext()) result.add(nestedIterator.next())
    }
    return result
}
