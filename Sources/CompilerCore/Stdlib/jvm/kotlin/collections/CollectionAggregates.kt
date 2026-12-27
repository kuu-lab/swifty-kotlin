@file:kotlin.jvm.JvmName("CollectionsKt")
package kotlin.collections

@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
public inline fun <T, R : Comparable<R>> Iterable<T>.maxOf(selector: (T) -> R): R {
    val iterator = iterator()
    if (!iterator.hasNext()) throw NoSuchElementException()
    var result = selector(iterator.next())
    while (iterator.hasNext()) {
        val value = selector(iterator.next())
        if (result < value) result = value
    }
    return result
}
