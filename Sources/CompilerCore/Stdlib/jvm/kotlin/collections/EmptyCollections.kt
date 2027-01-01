package kotlin.collections

import kotlin.jvm.internal.markers.KMappedMarker

private fun readOnlyCollection(): Unit = throw UnsupportedOperationException("Operation is not supported for read-only collection")

internal object RepositoryEmptyList: java.util.AbstractList<Any?>(), KMappedMarker, java.io.Serializable, java.util.RandomAccess {
    private fun readResolve(): Any = RepositoryEmptyList
    override val size: Int get() = 0
    fun size(): Int = 0
    override fun get(index: Int): Any? = throw IndexOutOfBoundsException("Empty list doesn't contain element at index $index.")
    override fun iterator(): Iterator<Any?> = RepositoryEmptyIterator
    override fun listIterator(): java.util.ListIterator<Any?> = RepositoryEmptyIterator
    override fun listIterator(index: Int): java.util.ListIterator<Any?> {
        if (index != 0) throw IndexOutOfBoundsException("Index: $index")
        return RepositoryEmptyIterator
    }
    fun subList(fromIndex: Int, toIndex: Int): List<Any?> {
        if (fromIndex != 0 || toIndex != 0) throw IndexOutOfBoundsException("fromIndex: $fromIndex, toIndex: $toIndex")
        return this as List<Any?>
    }
    fun add(element: Any?): Boolean { readOnlyCollection(); return false }
    override fun add(index: Int, element: Any?) { readOnlyCollection() }
    override fun set(index: Int, element: Any?): Any? { readOnlyCollection(); return null }
    fun remove(element: Any?): Boolean { readOnlyCollection(); return false }
    @kotlin.jvm.JvmName("remove")
    fun removeAt(index: Int): Any? { readOnlyCollection(); return null }
    fun addAll(elements: Collection<*>): Boolean { readOnlyCollection(); return false }
    fun addAll(index: Int, elements: Collection<*>): Boolean { readOnlyCollection(); return false }
    fun removeAll(elements: Collection<*>): Boolean { readOnlyCollection(); return false }
    fun retainAll(elements: Collection<*>): Boolean { readOnlyCollection(); return false }
    override fun clear() { readOnlyCollection() }
}

internal object RepositoryEmptySet: java.util.AbstractSet<Any?>(), KMappedMarker, java.io.Serializable {
    private fun readResolve(): Any = RepositoryEmptySet
    override val size: Int get() = 0
    fun size(): Int = 0
    fun iterator(): Iterator<Any?> = RepositoryEmptyIterator
    fun add(element: Any?): Boolean { readOnlyCollection(); return false }
    fun remove(element: Any?): Boolean { readOnlyCollection(); return false }
    fun addAll(elements: Collection<*>): Boolean { readOnlyCollection(); return false }
    fun removeAll(elements: Collection<*>): Boolean { readOnlyCollection(); return false }
    fun retainAll(elements: Collection<*>): Boolean { readOnlyCollection(); return false }
    fun clear() { readOnlyCollection() }
}

internal object RepositoryEmptyMap: java.util.AbstractMap<Any?, Any?>(), KMappedMarker, java.io.Serializable {
    private fun readResolve(): Any = RepositoryEmptyMap
    override val size: Int get() = 0
    // Map's JVM ABI uses size/keySet/values rather than Kotlin property getters.
    fun size(): Int = 0
    override val keys: Set<Any?> get() = RepositoryEmptySet as Set<Any?>
    override val values: Collection<Any?> get() = RepositoryEmptyList as Collection<Any?>
    override fun entrySet(): Set<Any?> = RepositoryEmptySet as Set<Any?>
    override fun keySet(): Set<Any?> = RepositoryEmptySet as Set<Any?>
    override fun values(): Collection<Any?> = RepositoryEmptyList as Collection<Any?>
    fun put(key: Any?, value: Any?): Any? { readOnlyCollection(); return null }
    fun remove(key: Any?): Any? { readOnlyCollection(); return null }
    fun putAll(values: Map<*, *>) { readOnlyCollection() }
    fun clear() { readOnlyCollection() }
}

private object RepositoryEmptyIterator: java.util.ListIterator<Any?>, KMappedMarker {
    override fun hasNext(): Boolean = false
    override fun hasPrevious(): Boolean = false
    override fun next(): Any? = throw NoSuchElementException()
    override fun previous(): Any? = throw NoSuchElementException()
    override fun nextIndex(): Int = 0
    override fun previousIndex(): Int = -1
    override fun add(element: Any?) { readOnlyCollection() }
    override fun set(element: Any?) { readOnlyCollection() }
    override fun remove() { readOnlyCollection() }
}
