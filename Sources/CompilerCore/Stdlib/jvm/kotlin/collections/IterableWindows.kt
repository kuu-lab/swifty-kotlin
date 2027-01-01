@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

import kotlin.sequences.checkWindowSizeStep
import kotlin.sequences.chunked
import kotlin.sequences.toList
import kotlin.sequences.windowed

fun <T> Iterable<T>.chunked(size: Int): List<List<T>> = this.asSequence().chunked(size).toList()
fun <T, R> Iterable<T>.chunked(size: Int, transform: (List<T>) -> R): List<R> = this.asSequence().chunked(size, transform).toList()
fun <T> Iterable<T>.windowed(size: Int, step: Int = 1, partialWindows: Boolean = false): List<List<T>> = this.asSequence().windowed(size, step, partialWindows).toList()

private class IndexedWindow<T>(private val source: List<T>) : AbstractList<T>(), java.util.RandomAccess {
    private var offset = 0
    private var length = 0

    override val size: Int get() = length

    fun move(start: Int, end: Int) {
        val currentSize = source.size
        if (end > currentSize) {
            throw IndexOutOfBoundsException("fromIndex: $start, toIndex: $end, size: $currentSize")
        }
        offset = start
        length = end - start
    }

    override fun get(index: Int): T {
        if (index < 0 || index >= length) throw IndexOutOfBoundsException("index: $index, size: $length")
        return source[offset + index]
    }
}

public fun <T, R> Iterable<T>.windowed(
    size: Int,
    step: Int = 1,
    partialWindows: Boolean = false,
    transform: (List<T>) -> R
): List<R> {
    checkWindowSizeStep(size, step)
    val result = java.util.ArrayList<R>()
    if (this is List<T> && this is java.util.RandomAccess) {
        val count = this.size
        val window = IndexedWindow<T>(this)
        var start = 0
        while (start < count) {
            val remaining = count - start
            if (!partialWindows && remaining < size) break
            val end = if (remaining < size) count else start + size
            window.move(start, end)
            result.add(transform(window))
            if (step >= remaining) break
            start += step
        }
        return result
    }

    val cursor = iterator()
    if (!cursor.hasNext()) return result
    val buffer = ArrayDeque<T>()
    val elements = buffer as List<T>
    var exhausted = false
    while (true) {
        while (!exhausted && buffer.size < size) {
            if (cursor.hasNext()) buffer.addLast(cursor.next())
            else exhausted = true
        }
        if (buffer.isEmpty() || (!partialWindows && buffer.size < size)) break
        result.add(transform(elements))
        var advance = step
        while (advance > 0 && !buffer.isEmpty()) {
            buffer.removeFirst()
            advance--
        }
        while (advance > 0 && !exhausted) {
            if (cursor.hasNext()) cursor.next()
            else exhausted = true
            advance--
        }
    }
    return result
}
