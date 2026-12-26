package kotlin.text

// The public chunked overload is self-contained because forwarding its function parameter to
// another generic bundled-source function currently has a KIR reachability gap. The windowed
// trailing-lambda path retains a uniquely named helper while that legacy route remains.
// Indices use the CharSequence.length interface property so that String and other
// CharSequence implementations observe their character count without materializing the
// receiver.
//
// Unlike ListWindowChunk.kt, `chunked` does NOT delegate to `windowed` here (real kotlinc's
// own stdlib does: `chunked(size, transform) = windowed(size, size, true, transform)`) — a
// generic bundled-source function forwarding its own function-typed parameter to another
// generic bundled-source function fails to link (KIR call lowering never discovers the callee
// as reachable and never emits its body; confirmed independent of these two functions with a
// minimal two-function repro). Each function is self-contained until that's root-caused.
//
// The loop keeps advancing by `step` while `index < length` alone (not stopping at the first
// partial/short window): when `step` is smaller than `size`, more than one trailing partial
// window can occur (e.g. "hi".windowed(100, 1, true) is [2, 1], not just [2]) — matches real
// kotlinc's `while (index in 0 until thisSize)` shape.

private fun requireCharSequenceWindowSizeStep(size: Int, step: Int) {
    if (size <= 0 || step <= 0) {
        val message = if (size != step) {
            "Both size $size and step $step must be greater than zero."
        } else {
            "size $size must be greater than zero."
        }
        throw IllegalArgumentException(message)
    }
}

internal fun <R> CharSequence.kswiftkWindowedTransform(
    size: Int,
    step: Int = 1,
    partialWindows: Boolean = false,
    transform: (CharSequence) -> R
): List<R> {
    requireCharSequenceWindowSizeStep(size, step)
    val length = this.length
    val result = ArrayList<R>()
    var index = 0
    while (index < length) {
        val end = clampedCharSequenceWindowEnd(index, length, size)
        if (end - index == size || partialWindows) {
            result.add(transform(this.subSequence(index, end)))
        }
        index = clampedCharSequenceWindowEnd(index, length, step)
    }
    return result
}

// Character indices use the receiver's length and indexed access so that UTF-8
// storage details do not leak into the public Kotlin behavior.

private fun charSequenceWindow(source: CharSequence, start: Int, end: Int): String =
    source.subSequence(start, end).toString()

public fun CharSequence.chunked(size: Int): List<String> {
    requireCharSequenceWindowSizeStep(size, size)
    val length = this.length
    val result = mutableListOf<String>()
    var index = 0
    while (index < length) {
        val end = clampedCharSequenceWindowEnd(index, length, size)
        result.add(charSequenceWindow(this, index, end))
        index = end
    }
    return result
}

public fun <R> CharSequence.chunked(size: Int, transform: (CharSequence) -> R): List<R> {
    requireCharSequenceWindowSizeStep(size, size)
    val length = this.length
    val result = ArrayList<R>()
    var index = 0
    while (index < length) {
        val end = clampedCharSequenceWindowEnd(index, length, size)
        result.add(transform(this.subSequence(index, end)))
        index = end
    }
    return result
}

public fun CharSequence.chunkedSequence(size: Int): Sequence<String> =
    this.chunkedSequence(size) { it.toString() }

public fun <R> CharSequence.chunkedSequence(
    size: Int,
    transform: (CharSequence) -> R
): Sequence<R> {
    requireCharSequenceWindowSizeStep(size, size)
    val source = this
    val length = source.length
    return object : Sequence<R> {
        override fun iterator(): Iterator<R> = object : Iterator<R> {
            var index = 0

            override fun hasNext(): Boolean = index < length

            override fun next(): R {
                if (!hasNext()) throw NoSuchElementException()
                val start = index
                // The mapped index iterator consumes this chunk before invoking the transform.
                index = clampedCharSequenceWindowEnd(index, length, size)
                // Initial indices are fixed, but the end is bounded by the live receiver length.
                val end = if (size > Int.MAX_VALUE - start) {
                    source.length
                } else {
                    val requestedEnd = start + size
                    if (requestedEnd > source.length) source.length else requestedEnd
                }
                return transform(source.subSequence(start, end))
            }
        }
    }
}

public fun CharSequence.windowed(
    size: Int,
    step: Int = 1,
    partialWindows: Boolean = false
): List<String> {
    requireCharSequenceWindowSizeStep(size, step)
    val length = this.length
    val result = mutableListOf<String>()
    var index = 0
    while (index < length) {
        val end = clampedCharSequenceWindowEnd(index, length, size)
        if (end - index == size || partialWindows) {
            result.add(charSequenceWindow(this, index, end))
        }
        index = clampedCharSequenceWindowEnd(index, length, step)
    }
    return result
}

public fun <R> CharSequence.windowed(
    size: Int,
    step: Int = 1,
    partialWindows: Boolean = false,
    transform: (CharSequence) -> R
): List<R> {
    requireCharSequenceWindowSizeStep(size, step)
    val length = this.length
    val result = mutableListOf<R>()
    var index = 0
    while (index < length) {
        val end = clampedCharSequenceWindowEnd(index, length, size)
        if (end - index == size || partialWindows) {
            result.add(transform(this.subSequence(index, end)))
        }
        index = clampedCharSequenceWindowEnd(index, length, step)
    }
    return result
}

public fun CharSequence.windowedSequence(
    size: Int,
    step: Int = 1,
    partialWindows: Boolean = false
): Sequence<String> =
    this.windowedSequence(size, step, partialWindows) { it.toString() }

public fun <R> CharSequence.windowedSequence(
    size: Int,
    step: Int = 1,
    partialWindows: Boolean = false,
    transform: (CharSequence) -> R
): Sequence<R> {
    requireCharSequenceWindowSizeStep(size, step)
    val source = this
    val length = source.length
    return object : Sequence<R> {
        override fun iterator(): Iterator<R> = object : Iterator<R> {
            var index = 0

            private fun hasWindow(): Boolean {
                if (index >= length) return false
                return partialWindows || size <= length - index
            }

            override fun hasNext(): Boolean = hasWindow()

            override fun next(): R {
                if (!hasWindow()) throw NoSuchElementException()
                val start = index
                // The mapped index iterator consumes this window before invoking the transform.
                index = clampedCharSequenceWindowEnd(index, length, step)
                // Initial indices are fixed, but the end is bounded by the live receiver length.
                val end = if (size > Int.MAX_VALUE - start) {
                    source.length
                } else {
                    val requestedEnd = start + size
                    if (requestedEnd > source.length) source.length else requestedEnd
                }
                return transform(source.subSequence(start, end))
            }
        }
    }
}

public infix fun CharSequence.zip(other: CharSequence): List<Pair<Char, Char>> {
    val sourceLength = this.length
    val otherLength = other.length
    val result = mutableListOf<Pair<Char, Char>>()
    var index = 0
    while (index < sourceLength && index < otherLength) {
        result.add(Pair(this[index], other[index]))
        index++
    }
    return result
}

public inline fun <R> CharSequence.zip(
    other: CharSequence,
    transform: (Char, Char) -> R
): List<R> {
    val sourceLength = this.length
    val otherLength = other.length
    val result = mutableListOf<R>()
    var index = 0
    while (index < sourceLength && index < otherLength) {
        result.add(transform(this[index], other[index]))
        index++
    }
    return result
}

public fun CharSequence.zipWithNext(): List<Pair<Char, Char>> {
    val length = this.length
    if (length < 2) return emptyList()
    val result = mutableListOf<Pair<Char, Char>>()
    var index = 0
    while (index + 1 < length) {
        result.add(Pair(this[index], this[index + 1]))
        index++
    }
    return result
}

public inline fun <R> CharSequence.zipWithNext(transform: (Char, Char) -> R): List<R> {
    val length = this.length
    if (length < 2) return emptyList()
    val result = mutableListOf<R>()
    var index = 0
    while (index + 1 < length) {
        result.add(transform(this[index], this[index + 1]))
        index++
    }
    return result
}

// The caller has checked a positive size/step and index < length.
// Subtract first, so neither an oversized window nor a large next step wraps.
private fun clampedCharSequenceWindowEnd(index: Int, length: Int, amount: Int): Int {
    val remaining = length - index
    return index + if (amount < remaining) amount else remaining
}
