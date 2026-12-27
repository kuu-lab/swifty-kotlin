@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

public operator fun <T> Iterable<T>.minus(element: T): List<T> {
    val result = java.util.ArrayList<T>(if (this is Collection<*>) this.size else 10)
    var removed = false
    for (item in this) {
        if (!removed && item == element) removed = true else result.add(item)
    }
    return result
}

public operator fun <T> Iterable<T>.minus(elements: Iterable<T>): List<T> {
    val removed = if (elements is Collection<*>) elements as Collection<T> else elements.toList()
    val result = mutableListOf<T>()
    for (item in this) if (!removed.contains(item)) result.add(item)
    return result
}

public operator fun <T> Iterable<T>.minus(elements: Array<out T>): List<T> {
    val result = mutableListOf<T>()
    for (item in this) {
        var removed = false
        for (element in elements) if (item == element) { removed = true; break }
        if (!removed) result.add(item)
    }
    return result
}

public operator fun <T> Iterable<T>.minus(elements: kotlin.sequences.Sequence<T>): List<T> {
    val removed = elements.toMutableList()
    val result = mutableListOf<T>()
    for (item in this) if (!removed.contains(item)) result.add(item)
    return result
}
