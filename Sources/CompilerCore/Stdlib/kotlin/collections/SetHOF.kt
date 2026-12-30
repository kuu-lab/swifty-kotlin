package kotlin.collections

import kotlin.comparisons.naturalOrder
import kotlin.comparisons.reverseOrder
import kotlin.internal.mergeSortWith

inline fun <T> Set<T>.filter(predicate: (T) -> Boolean): List<T> {
    val result = mutableListOf<T>()
    for (element in this) {
        if (predicate(element)) result.add(element)
    }
    return result
}

inline fun <T, R> Set<T>.map(transform: (T) -> R): List<R> {
    val result = mutableListOf<R>()
    for (element in this) {
        result.add(transform(element))
    }
    return result
}

inline fun <T, R> Set<T>.flatMap(transform: (T) -> Iterable<R>): List<R> {
    val result = mutableListOf<R>()
    for (element in this) {
        result.addAll(transform(element))
    }
    return result
}

inline fun <T> Set<T>.forEach(action: (T) -> Unit) {
    for (element in this) {
        action(element)
    }
}

inline fun <T> Set<T>.count(predicate: (T) -> Boolean): Int {
    if (isEmpty()) return 0
    var count = 0
    for (element in this) {
        if (predicate(element)) {
            count++
            if (count < 0) throw ArithmeticException("Count overflow has happened.")
        }
    }
    return count
}

public fun <T> Set<T>.none(): Boolean = isEmpty()

inline fun <T> Set<T>.any(predicate: (T) -> Boolean): Boolean {
    if (isEmpty()) return false
    for (element in this) {
        if (predicate(element)) return true
    }
    return false
}

inline fun <T> Set<T>.all(predicate: (T) -> Boolean): Boolean {
    if (isEmpty()) return true
    for (element in this) {
        if (!predicate(element)) return false
    }
    return true
}

inline fun <T> Set<T>.none(predicate: (T) -> Boolean): Boolean {
    if (isEmpty()) return true
    for (element in this) {
        if (predicate(element)) return false
    }
    return true
}

public inline fun <T, R> Set<T>.fold(initial: R, operation: (R, T) -> R): R {
    var accumulator = initial
    for (element in this) {
        accumulator = operation(accumulator, element)
    }
    return accumulator
}

public inline fun <T, R> Set<T>.foldIndexed(initial: R, operation: (Int, R, T) -> R): R {
    var accumulator = initial
    var index = 0
    for (element in this) {
        accumulator = operation(index, accumulator, element)
        index += 1
    }
    return accumulator
}

public inline fun <T> Set<T>.filterNot(predicate: (T) -> Boolean): List<T> {
    val result = mutableListOf<T>()
    for (element in this) {
        if (!predicate(element)) result.add(element)
    }
    return result
}

public inline fun <T, R : Any> Set<T>.mapNotNull(transform: (T) -> R?): List<R> {
    val result = mutableListOf<R>()
    for (element in this) {
        val transformed = transform(element)
        if (transformed != null) result.add(transformed)
    }
    return result
}

public fun <T> Set<T>.first(): T {
    for (element in this) {
        return element
    }
    throw NoSuchElementException("Collection is empty.")
}

public fun <T> Set<T>.firstOrNull(): T? {
    for (element in this) {
        return element
    }
    return null
}

public fun <T> Set<T>.lastOrNull(): T? {
    var result: T? = null
    for (element in this) {
        result = element
    }
    return result
}

public fun <T> Set<T>.singleOrNull(): T? {
    val iterator = iterator()
    if (!iterator.hasNext()) return null
    val single = iterator.next()
    if (iterator.hasNext()) return null
    return single
}

public fun <@kotlin.internal.OnlyInputTypes T> Set<T>.containsAll(elements: Collection<out T>): Boolean {
    for (element in elements) {
        if (!this.contains(element)) return false
    }
    return true
}

public operator fun <T> Set<T>.minus(element: T): Set<T> {
    val result = mutableSetOf<T>()
    var removed = false
    for (item in this) {
        if (!removed && item == element) {
            removed = true
        } else {
            result.add(item)
        }
    }
    return result
}

@Suppress("UNCHECKED_CAST")
public operator fun <T> Set<T>.minus(elements: Iterable<T>): Set<T> {
    val other: Collection<T> = if (elements is Collection<*>) elements as Collection<T> else elements.toList()
    if (other.isEmpty()) return toSet()
    if (other is Set<*>) {
        val result = LinkedHashSet<T>()
        for (item in this) {
            if (!other.contains(item)) result.add(item)
        }
        return result
    }
    val result = LinkedHashSet<T>(mapCapacity(size))
    for (item in this) {
        result.add(item)
    }
    result.removeAll(other)
    return result
}

public operator fun <T> Set<T>.minus(elements: Sequence<T>): Set<T> {
    val result = mutableSetOf<T>()
    for (item in this) {
        result.add(item)
    }
    for (element in elements) {
        result.remove(element)
    }
    return result
}

public operator fun <T> Set<T>.minus(elements: Array<out T>): Set<T> {
    val result = mutableSetOf<T>()
    for (item in this) {
        result.add(item)
    }
    for (element in elements) {
        result.remove(element)
    }
    return result
}

public inline fun <T> Set<T>.minusElement(element: T): Set<T> = minus(element)

public inline fun <T> Set<T>?.orEmpty(): Set<T> = this ?: emptySet()

public operator fun <T> Set<T>.plus(element: T): Set<T> {
    val result = mutableSetOf<T>()
    for (item in this) {
        result.add(item)
    }
    result.add(element)
    return result
}

public operator fun <T> Set<T>.plus(elements: Iterable<T>): Set<T> {
    if (elements is Collection<*> && elements.isEmpty()) return toSet()

    val result = mutableSetOf<T>()
    for (item in this) {
        result.add(item)
    }
    for (element in elements) {
        result.add(element)
    }
    return result
}

public operator fun <T> Set<T>.plus(elements: Sequence<T>): Set<T> {
    val result = mutableSetOf<T>()
    for (item in this) {
        result.add(item)
    }
    for (element in elements) {
        result.add(element)
    }
    return result
}

public operator fun <T> Set<T>.plus(elements: Array<out T>): Set<T> {
    val result = mutableSetOf<T>()
    for (item in this) {
        result.add(item)
    }
    for (element in elements) {
        result.add(element)
    }
    return result
}

public inline fun <T> Set<T>.plusElement(element: T): Set<T> = plus(element)

public infix fun <T> Set<T>.intersect(other: Iterable<T>): Set<T> {
    val membership = if (other is Collection<*>) other as Collection<T> else other.toList()
    val result = mutableSetOf<T>()
    for (element in this) {
        if (membership.contains(element)) result.add(element)
    }
    return result
}

public infix fun <T> Set<T>.union(other: Iterable<T>): Set<T> {
    val result = mutableSetOf<T>()
    for (element in this) {
        result.add(element)
    }
    for (element in other) {
        result.add(element)
    }
    return result
}

public infix fun <T> Set<T>.subtract(other: Iterable<T>): Set<T> {
    val membership = if (other is Collection<*>) other as Collection<T> else other.toList()
    val result = mutableSetOf<T>()
    for (element in this) {
        if (!membership.contains(element)) result.add(element)
    }
    return result
}

public fun <T : Comparable<T>> Set<T>.sorted(): List<T> {
    val result = this.toMutableList()
    result.mergeSortWith(naturalOrder())
    return result
}

public fun <T : Comparable<T>> Set<T>.sortedDescending(): List<T> {
    val result = this.toMutableList()
    result.mergeSortWith(reverseOrder())
    return result
}

public fun <T> Set<T>.toSet(): Set<T> {
    val count = size
    if (count == 0) return emptySet()
    if (count == 1) return setOf(iterator().next())
    val result = LinkedHashSet<T>(mapCapacity(size))
    for (element in this) {
        result.add(element)
    }
    return result
}
