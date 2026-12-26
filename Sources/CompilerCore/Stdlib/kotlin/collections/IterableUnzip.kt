@file:kotlin.jvm.JvmName("CollectionsKt")
package kotlin.collections

public fun <T, R> Iterable<Pair<T, R>>.unzip(): Pair<List<T>, List<R>> {
    val first = mutableListOf<T>()
    val second = mutableListOf<R>()
    val iterator = iterator()
    while (iterator.hasNext()) {
        val pair = iterator.next()
        first.add(pair.first)
        second.add(pair.second)
    }
    return Pair(first, second)
}
