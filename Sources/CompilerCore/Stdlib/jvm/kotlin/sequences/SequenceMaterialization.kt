@file:kotlin.jvm.JvmName("SequencesKt")
package kotlin.sequences

public fun <T> Sequence<T>.toMutableList(): MutableList<T> {
    val result = mutableListOf<T>()
    for (element in this) result.add(element)
    return result
}
public fun <T> Sequence<T>.toList(): List<T> = this.toMutableList().toList()
public fun <T> Sequence<T>.toMutableSet(): MutableSet<T> {
    val result = mutableSetOf<T>()
    for (element in this) result.add(element)
    return result
}
public fun <T> Sequence<T>.toSet(): Set<T> {
    val result = this.toMutableSet()
    if (result.size == 0) return emptySet<T>()
    if (result.size == 1) return setOf(result.iterator().next())
    return result
}
