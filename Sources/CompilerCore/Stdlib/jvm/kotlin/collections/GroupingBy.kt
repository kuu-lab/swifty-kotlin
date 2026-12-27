@file:kotlin.jvm.JvmName("CollectionsKt")
package kotlin.collections

public fun <T, K> Iterable<T>.groupingBy(keySelector: (T) -> K): Grouping<T, K> {
    val source = this
    return object : Grouping<T, K> {
        override fun sourceIterator(): Iterator<T> = source.iterator()
        override fun keyOf(element: T): K = keySelector(element)
    }
}
