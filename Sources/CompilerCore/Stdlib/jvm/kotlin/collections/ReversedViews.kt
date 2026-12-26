@file:kotlin.jvm.JvmName("CollectionsKt")
package kotlin.collections

// The view implements the Java List contract through AbstractList; the
// JVM represents Kotlin's MutableList with that same interface.
@Suppress("UNCHECKED_CAST")
@kotlin.jvm.JvmName("asReversedMutable")
public fun <T> MutableList<T>.asReversed(): MutableList<T> = MutableReversedListView(this) as MutableList<T>

private class MutableReversedListView<T>(private val source: MutableList<T>) : java.util.AbstractList<T>() {
    override val size: Int get() = source.size
    fun size(): Int = size

    override fun get(index: Int): T = source[elementIndex(index)]

    override fun set(index: Int, element: T): T = source.set(elementIndex(index), element)

    override fun add(index: Int, element: T) {
        source.add(positionIndex(index), element)
    }

    override fun iterator(): Iterator<T> = listIterator()

    override fun listIterator(): java.util.ListIterator<T> = listIterator(0)

    override fun listIterator(index: Int): java.util.ListIterator<T> =
        ReverseListIterator(source, positionIndex(index))

    private fun positionIndex(index: Int): Int {
        val count = size
        if (index < 0 || index > count) {
            throw IndexOutOfBoundsException("Position index $index must be in range [0..$count].")
        }
        return count - index
    }

    @kotlin.jvm.JvmName("remove")
    fun removeAt(index: Int): T = source.removeAt(elementIndex(index))

    override fun clear() {
        source.clear()
    }

    private fun elementIndex(index: Int): Int {
        val count = size
        if (index < 0 || index >= count) {
            throw IndexOutOfBoundsException("Element index $index must be in range [0..${count - 1}].")
        }
        return count - 1 - index
    }
}

private class ReverseListIterator<T>(private val source: MutableList<T>, index: Int) : java.util.ListIterator<T> {
    private val delegate: MutableListIterator<T> = source.listIterator(index)

    override fun hasNext(): Boolean = delegate.hasPrevious()
    override fun hasPrevious(): Boolean = delegate.hasNext()
    override fun next(): T = delegate.previous()
    override fun previous(): T = delegate.next()
    override fun nextIndex(): Int = source.size - 1 - delegate.previousIndex()
    override fun previousIndex(): Int = source.size - 1 - delegate.nextIndex()
    override fun remove() = delegate.remove()
    override fun set(element: T) = delegate.set(element)
    override fun add(element: T) {
        delegate.add(element)
        delegate.previous()
    }
}
