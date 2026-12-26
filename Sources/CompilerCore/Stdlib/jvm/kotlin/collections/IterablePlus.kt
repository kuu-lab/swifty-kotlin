@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

public operator fun <T> Collection<T>.plus(element: T): List<T> {
    val result = java.util.ArrayList<T>(size + 1)
    result.addAll(this)
    result.add(element)
    return result
}

public operator fun <T> Iterable<T>.plus(element: T): List<T> {
    val result = mutableListOf<T>()
    for (item in this) result.add(item)
    result.add(element)
    return result
}

public operator fun <T> Collection<T>.plus(elements: Iterable<T>): List<T> {
    val result = this.toMutableList()
    for (item in elements) result.add(item)
    return result
}

public operator fun <T> Iterable<T>.plus(elements: Iterable<T>): List<T> {
    val result = mutableListOf<T>()
    for (item in this) result.add(item)
    for (item in elements) result.add(item)
    return result
}

public operator fun <T> Collection<T>.plus(elements: Array<out T>): List<T> {
    val result = this.toMutableList()
    for (item in elements) result.add(item)
    return result
}

public operator fun <T> Iterable<T>.plus(elements: Array<out T>): List<T> {
    val result = mutableListOf<T>()
    for (item in this) result.add(item)
    for (item in elements) result.add(item)
    return result
}

public operator fun <T> Collection<T>.plus(elements: kotlin.sequences.Sequence<T>): List<T> {
    val result = this.toMutableList()
    for (item in elements) result.add(item)
    return result
}

public operator fun <T> Iterable<T>.plus(elements: kotlin.sequences.Sequence<T>): List<T> {
    val result = mutableListOf<T>()
    for (item in this) result.add(item)
    for (item in elements) result.add(item)
    return result
}
