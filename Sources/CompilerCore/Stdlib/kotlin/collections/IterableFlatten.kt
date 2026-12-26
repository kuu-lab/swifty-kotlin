@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

public fun <T> Iterable<Iterable<T>>.flatten(): List<T> {
    val result = mutableListOf<T>()
    for (element in this) {
        for (nestedElement in element) result.add(nestedElement)
    }
    return result
}
