package java.util.concurrent

import java.util.Queue
import kotlin.internal.KsPlatformType
import kotlinx.atomicfu.locks.SynchronizedObject
import kotlinx.atomicfu.locks.synchronized

// KUU-3059: java.util.concurrent.ConcurrentLinkedQueue over a lock-guarded
// kotlin.collections.ArrayDeque. Iterators are snapshots taken under the
// guard; they are weakly consistent like the JVM ones but cannot observe
// in-flight mutation.

public class ConcurrentLinkedQueue<E> private constructor(
    private val storage: ArrayDeque<E>
) : Queue<E> {
    private val guard = SynchronizedObject()

    public constructor() : this(ArrayDeque<E>())

    public constructor(elements: Collection<E>) : this(ArrayDeque<E>(elements))

    override fun add(element: E): Boolean {
        if (element == null) throw NullPointerException()
        synchronized(guard) { storage.addLast(element) }
        return true
    }

    override fun offer(element: E): Boolean = add(element)

    override fun poll(): @KsPlatformType E = synchronized(guard) { storage.removeFirstOrNull() }

    override fun peek(): @KsPlatformType E = synchronized(guard) { storage.firstOrNull() }

    override fun element(): E = synchronized(guard) {
        if (storage.isEmpty()) throw NoSuchElementException()
        storage.first()
    }

    override fun remove(): E = synchronized(guard) {
        if (storage.isEmpty()) throw NoSuchElementException()
        storage.removeFirst()
    }

    override val size: Int
        get() = synchronized(guard) { storage.size }

    override fun isEmpty(): Boolean = synchronized(guard) { storage.isEmpty() }

    override fun contains(element: E): Boolean = synchronized(guard) { storage.contains(element) }

    override fun containsAll(elements: Collection<E>): Boolean = synchronized(guard) { storage.containsAll(elements) }

    override fun addAll(elements: Collection<E>): Boolean {
        var changed = false
        for (element in elements) {
            if (add(element)) changed = true
        }
        return changed
    }

    override fun remove(element: E): Boolean = synchronized(guard) { storage.remove(element) }

    override fun removeAll(elements: Collection<E>): Boolean = synchronized(guard) { storage.removeAll(elements) }

    override fun retainAll(elements: Collection<E>): Boolean = synchronized(guard) { storage.retainAll(elements) }

    override fun clear() {
        synchronized(guard) { storage.clear() }
    }

    override fun iterator(): MutableIterator<E> = synchronized(guard) { storage.toList().toMutableList().iterator() }

    public fun toArray(): Array<Any?> = synchronized(guard) { storage.toArray() }

    override fun toString(): String = synchronized(guard) { storage.toString() }
}
