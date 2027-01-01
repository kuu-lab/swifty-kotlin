package kotlin.collections

import kotlin.jvm.internal.__jvmCopySet
import kotlin.jvm.internal.__jvmArrayList
import kotlin.jvm.internal.__jvmRemoveAllCollection
import kotlin.jvm.internal.__jvmNewSet
import kotlin.jvm.internal.__jvmSingletonSet

public fun <T> emptySet(): Set<T> = RepositoryEmptySet as Set<T>
public fun <T> setOf(element: T): Set<T> = __jvmSingletonSet(element)
public fun <T> setOf(vararg elements: T): Set<T> {
    if (elements.size == 0) return emptySet<T>()
    if (elements.size == 1) return setOf(elements[0])
    val result = __jvmNewSet<T>()
    for (element in elements) result.add(element)
    return result
}
public fun <T : Any> setOfNotNull(element: T?): Set<T> =
    if (element != null) setOf(element) else emptySet()

public fun <T : Any> setOfNotNull(vararg elements: T?): Set<T> {
    val result = __jvmNewSet<T>()
    for (element in elements) {
        if (element != null) result.add(element)
    }
    return result
}
public fun <T> mutableSetOf(vararg elements: T): MutableSet<T> {
    val result = __jvmNewSet<T>()
    for (element in elements) result.add(element)
    return result
}

public inline fun <T> hashSetOf(): java.util.HashSet<T> = java.util.HashSet<T>()
public fun <T> hashSetOf(vararg elements: T): java.util.HashSet<T> {
    val result = java.util.HashSet<T>(mapCapacity(elements.size))
    for (element in elements) result.add(element)
    return result
}

// Official JVM consumers link this overload on SetsKt with an Object[] ABI.
public fun <T> linkedSetOf(vararg elements: T): java.util.LinkedHashSet<T> {
    val result = java.util.LinkedHashSet<T>(elements.size)
    for (element in elements) result.add(element)
    return result
}

public operator fun <T> Set<T>.plus(element: T): Set<T> {
    val result = __jvmCopySet(this)
    result.add(element)
    return result
}
public operator fun <T> Set<T>.plus(elements: Iterable<T>): Set<T> {
    val result = __jvmCopySet(this)
    for (item in elements) result.add(item)
    return result
}
public operator fun <T> Set<T>.minus(element: T): Set<T> {
    val result = __jvmCopySet(this)
    result.remove(element)
    return result
}
public operator fun <T> Set<T>.minus(elements: Iterable<T>): Set<T> {
    val removed = if (elements is Collection<*>) elements as Collection<T> else elements.toList()
    if (removed.isEmpty()) return this.toSet()
    val result = __jvmCopySet(this)
    __jvmRemoveAllCollection(result, removed)
    return result
}

public operator fun <T> Set<T>.plus(elements: Array<out T>): Set<T> {
    val result = __jvmCopySet(this)
    for (item in elements) result.add(item)
    return result
}
public operator fun <T> Set<T>.minus(elements: Array<out T>): Set<T> {
    val result = __jvmCopySet(this)
    if (elements.size != 0) __jvmRemoveAllCollection(result, __jvmArrayList(elements))
    return result
}

public operator fun <T> Set<T>.plus(elements: kotlin.sequences.Sequence<T>): Set<T> {
    val result = __jvmCopySet(this)
    for (item in elements) result.add(item)
    return result
}
public operator fun <T> Set<T>.minus(elements: kotlin.sequences.Sequence<T>): Set<T> {
    val result = __jvmCopySet(this)
    val removed = elements.toList()
    if (!removed.isEmpty()) __jvmRemoveAllCollection(result, removed)
    return result
}

public fun <T> sortedSetOf(vararg elements: T): java.util.TreeSet<T> {
    val result = java.util.TreeSet<T>()
    for (element in elements) result.add(element)
    return result
}

public fun <T> sortedSetOf(comparator: Comparator<in T>, vararg elements: T): java.util.TreeSet<T> {
    val result = java.util.TreeSet<T>(comparator)
    for (element in elements) result.add(element)
    return result
}
