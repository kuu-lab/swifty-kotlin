package kotlin.collections

import kotlin.jvm.internal.markers.KMappedMarker

public abstract class AbstractCollection<out E> protected constructor() :
    java.util.AbstractCollection<@UnsafeVariance E>(), KMappedMarker {
    abstract override val size: Int
    abstract override fun iterator(): Iterator<E>

    public open fun add(element: @UnsafeVariance E): Boolean = readOnly()
    public open fun remove(element: @UnsafeVariance E): Boolean = readOnly()
    public open fun addAll(elements: Collection<@UnsafeVariance E>): Boolean = readOnly()
    public open fun removeAll(elements: Collection<@UnsafeVariance E>): Boolean = readOnly()
    public open fun retainAll(elements: Collection<@UnsafeVariance E>): Boolean = readOnly()
    public open fun clear(): Unit = readOnly()

    private fun readOnly(): Nothing = throw UnsupportedOperationException("Operation is not supported for read-only collection")
}
