package kotlin.collections

private external fun <T, R> __kk_list_chunked_transform(
    receiver: Iterable<T>,
    size: Int,
    transform: (List<T>) -> R
): List<R>
private external fun <T, R> __kk_list_windowed_transform(
    receiver: Iterable<T>,
    size: Int,
    step: Int,
    partialWindows: Boolean,
    transform: (List<T>) -> R
): List<R>
private external fun <T, R> __kk_list_zip(
    receiver: Iterable<T>,
    other: Iterable<R>
): List<Pair<T, R>>
private external fun <T, R, V> __kk_list_zip_transform(
    receiver: Iterable<T>,
    other: Iterable<R>,
    transform: (T, R) -> V
): List<V>
private external fun <T, R> __kk_list_zipWithNextTransform(
    receiver: Iterable<T>,
    transform: (T, T) -> R
): List<R>

public fun <T> Iterable<T>.chunked(size: Int): List<List<T>> {
    require(size > 0) { "size $size must be greater than zero." }
    val chunks = ArrayList<List<T>>()
    var chunk = ArrayList<T>()
    val source = iterator()
    while (source.hasNext()) {
        chunk.add(source.next())
        if (chunk.size == size) {
            chunks.add(chunk)
            chunk = ArrayList<T>()
        }
    }
    if (chunk.isNotEmpty()) chunks.add(chunk)
    return chunks
}

public fun <T, R> Iterable<T>.chunked(size: Int, transform: (List<T>) -> R): List<R> {
    require(size > 0) { "size $size must be greater than zero." }
    return __kk_list_chunked_transform(this, size, transform)
}

public fun <T> Iterable<T>.windowed(
    size: Int,
    step: Int = 1,
    partialWindows: Boolean = false
): List<List<T>> {
    require(size > 0 && step > 0) { "Both size $size and step $step must be greater than zero." }
    val windows = ArrayList<List<T>>()
    val buffer = ArrayDeque<T>()
    var skip = 0
    val source = iterator()
    while (source.hasNext()) {
        val element = source.next()
        if (skip > 0) {
            skip--
        } else {
            buffer.addLast(element)
            if (buffer.size == size) {
                windows.add(copyIterableWindow(buffer))
                var remaining = step
                while (remaining > 0 && buffer.isNotEmpty()) {
                    buffer.removeFirst()
                    remaining--
                }
                skip = remaining
            }
        }
    }
    if (partialWindows) {
        while (buffer.isNotEmpty()) {
            windows.add(copyIterableWindow(buffer))
            var remaining = step
            while (remaining > 0 && buffer.isNotEmpty()) {
                buffer.removeFirst()
                remaining--
            }
        }
    }
    return windows
}

private fun <T> copyIterableWindow(buffer: ArrayDeque<T>): List<T> {
    val length = buffer.size
    val snapshot = ArrayList<T>(length)
    var index = 0
    while (index < length) {
        snapshot.add(buffer[index])
        index++
    }
    return snapshot
}

public fun <T, R> Iterable<T>.windowed(
    size: Int,
    step: Int = 1,
    partialWindows: Boolean = false,
    transform: (List<T>) -> R
): List<R> {
    require(size > 0 && step > 0) { "Both size $size and step $step must be greater than zero." }
    return __kk_list_windowed_transform(this, size, step, partialWindows, transform)
}

public fun <T> Iterable<T>.zipWithNext(): List<Pair<T, T>> {
    val source = iterator()
    if (!source.hasNext()) return emptyList()
    val pairs = mutableListOf<Pair<T, T>>()
    var previous = source.next()
    while (source.hasNext()) {
        val current = source.next()
        pairs.add(Pair(previous, current))
        previous = current
    }
    return pairs
}

public inline fun <T, R> Iterable<T>.zipWithNext(transform: (T, T) -> R): List<R> {
    val iterator = iterator()
    if (!iterator.hasNext()) return emptyList()

    var previous = iterator.next()
    val result = mutableListOf<R>()
    while (iterator.hasNext()) {
        val current = iterator.next()
        result.add(transform(previous, current))
        previous = current
    }
    return result
}

public infix fun <T, R> Iterable<T>.zip(other: Iterable<R>): List<Pair<T, R>> {
    val first = iterator()
    val second = other.iterator()
    val result = mutableListOf<Pair<T, R>>()
    while (first.hasNext() && second.hasNext()) {
        result.add(Pair(first.next(), second.next()))
    }
    return result
}

public inline fun <T, R, V> Iterable<T>.zip(other: Iterable<R>, transform: (T, R) -> V): List<V> {
    val first = iterator()
    val second = other.iterator()
    val result = mutableListOf<V>()
    while (first.hasNext() && second.hasNext()) {
        result.add(transform(first.next(), second.next()))
    }
    return result
}

// Keep the array overload on the source path. The shared iterable bridge
// materializes both inputs instead of preserving the stdlib iterator order.
public infix fun <T, R> Iterable<T>.zip(other: Array<out R>): List<Pair<T, R>> {
    val arraySize = other.size
    val result = mutableListOf<Pair<T, R>>()
    var index = 0
    for (element in this) {
        if (index >= arraySize) break
        result.add(Pair(element, other[index]))
        index++
    }
    return result
}

public inline fun <T, R, V> Iterable<T>.zip(
    other: Array<out R>,
    transform: (a: T, b: R) -> V
): List<V> {
    val arraySize = other.size
    val result = mutableListOf<V>()
    var index = 0
    for (element in this) {
        if (index >= arraySize) break
        result.add(transform(element, other[index]))
        index++
    }
    return result
}
