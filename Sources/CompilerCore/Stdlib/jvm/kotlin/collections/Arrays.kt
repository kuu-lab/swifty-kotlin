package kotlin.collections

import kotlin.jvm.internal.__jvmArrayList
import kotlin.sequences.*
import kotlin.sequences.emptySequence
import kotlin.sequences.joinToString

public val Array<*>.lastIndex: Int get() = size - 1
public val FloatArray.lastIndex: Int get() = size - 1
public val LongArray.lastIndex: Int get() = size - 1

public operator fun <T> Array<out T>.contains(element: T): Boolean = indexOf(element) >= 0

public operator fun CharArray.contains(element: Char): Boolean {
    for (candidate in this) if (candidate == element) return true
    return false
}

public fun <T : Any> Array<out T?>.filterNotNull(): List<T> {
    val result = mutableListOf<T>()
    for (element in this) if (element != null) result.add(element)
    return result
}

public fun <T> Array<out T>.getOrNull(index: Int): T? =
    if (index < 0 || index >= size) null else this[index]

public fun <T> Array<out T>.first(): T {
    if (size == 0) throw NoSuchElementException("Array is empty.")
    return this[0]
}

public inline fun <T> Array<out T>.first(predicate: (T) -> Boolean): T {
    for (element in this) if (predicate(element)) return element
    throw NoSuchElementException("Array contains no element matching the predicate.")
}

public fun <T> Array<out T>.last(): T {
    if (size == 0) throw NoSuchElementException("Array is empty.")
    return this[size - 1]
}

public fun <T> Array<out T>.firstOrNull(): T? = getOrNull(0)

public inline fun <T> Array<out T>.firstOrNull(predicate: (T) -> Boolean): T? {
    for (element in this) if (predicate(element)) return element
    return null
}

public fun <T> Array<out T>.lastOrNull(): T? = getOrNull(size - 1)

public fun IntArray.getOrNull(index: Int): Int? =
    if (index < 0 || index >= size) null else this[index]

public inline fun CharArray.any(predicate: (Char) -> Boolean): Boolean {
    for (element in this) if (predicate(element)) return true
    return false
}

public fun IntArray.first(): Int {
    if (size == 0) throw NoSuchElementException("Array is empty.")
    return this[0]
}

public fun FloatArray.firstOrNull(): Float? = if (size == 0) null else this[0]

public fun FloatArray.last(): Float {
    if (size == 0) throw NoSuchElementException("Array is empty.")
    return this[size - 1]
}

public fun FloatArray.lastOrNull(): Float? = if (size == 0) null else this[size - 1]

@JvmName("minOrThrow")
public fun FloatArray.min(): Float {
    var result = firstOrNull() ?: throw NoSuchElementException()
    for (index in 1 until size) result = java.lang.Math.min(result, this[index])
    return result
}

@JvmName("maxOrThrow")
public fun FloatArray.max(): Float {
    var result = firstOrNull() ?: throw NoSuchElementException()
    for (index in 1 until size) result = java.lang.Math.max(result, this[index])
    return result
}

public fun <T : Comparable<T>> Array<out T>.minOrNull(): T? {
    if (size == 0) return null
    var result = this[0]
    for (index in 1 until size) {
        val element = this[index]
        if (result > element) result = element
    }
    return result
}

public fun <T : Comparable<T>> Array<out T>.maxOrNull(): T? {
    if (size == 0) return null
    var result = this[0]
    for (index in 1 until size) {
        val element = this[index]
        if (result < element) result = element
    }
    return result
}

public fun Array<out Float>.minOrNull(): Float? {
    if (size == 0) return null
    var result = this[0]
    for (index in 1 until size) result = java.lang.Math.min(result, this[index])
    return result
}

public fun Array<out Float>.maxOrNull(): Float? {
    if (size == 0) return null
    var result = this[0]
    for (index in 1 until size) result = java.lang.Math.max(result, this[index])
    return result
}

public fun Array<out Double>.minOrNull(): Double? {
    if (size == 0) return null
    var result = this[0]
    for (index in 1 until size) result = java.lang.Math.min(result, this[index])
    return result
}

public fun Array<out Double>.maxOrNull(): Double? {
    if (size == 0) return null
    var result = this[0]
    for (index in 1 until size) result = java.lang.Math.max(result, this[index])
    return result
}

public fun IntArray.minOrNull(): Int? {
    if (size == 0) return null
    var result = this[0]
    for (index in 1 until size) {
        if (this[index] < result) result = this[index]
    }
    return result
}

@JvmName("minOrThrow")
public fun IntArray.min(): Int = minOrNull() ?: throw NoSuchElementException()

@JvmName("maxOrThrow")
public fun IntArray.max(): Int = maxOrNull() ?: throw NoSuchElementException("Array is empty.")

public fun IntArray.maxOrNull(): Int? {
    if (size == 0) return null
    var result = this[0]
    for (index in 1 until size) {
        if (this[index] > result) result = this[index]
    }
    return result
}

public fun <T> Array<out T>.indexOf(element: T): Int {
    var index = 0
    while (index < size) {
        if (this[index] == element) return index
        index += 1
    }
    return -1
}

public fun <T> Array<out T>.lastIndexOf(element: T): Int {
    var index = size - 1
    while (index >= 0) {
        if (this[index] == element) return index
        index -= 1
    }
    return -1
}

public fun <T> Array<out T>.asSequence(): Sequence<T> {
    if (this.size == 0) return emptySequence<T>()
    val source = this
    return object: Sequence<T> {
        override fun iterator(): Iterator<T> = object: Iterator<T> {
            var index = 0
            override fun hasNext(): Boolean = index < source.size
            override fun next(): T {
                if (!hasNext()) throw NoSuchElementException()
                val element = source[index]
                index++
                return element
            }
        }
    }
}

public fun <T> Array<out T>.asIterable(): Iterable<T> {
    if (this.size == 0) return emptyList<T>()
    val source = this
    return object: Iterable<T> {
        override fun iterator(): Iterator<T> = object: Iterator<T> {
            var index = 0
            override fun hasNext(): Boolean = index < source.size
            override fun next(): T {
                if (!hasNext()) throw NoSuchElementException()
                val element = source[index]
                index++
                return element
            }
        }
        override fun spliterator(): java.util.Spliterator<T> = java.util.Spliterators.spliteratorUnknownSize(iterator(), 0)
    }
}

public fun <T> Array<out T>.joinToString(separator: CharSequence = ", ", prefix: CharSequence = "", postfix: CharSequence = "", limit: Int = -1, truncated: CharSequence = "...", transform: ((T) -> CharSequence)? = null): String = this.asSequence().joinToString(separator, prefix, postfix, limit, truncated, transform)

public fun IntArray.asSequence(): Sequence<Int> {
    if (this.size == 0) return emptySequence<Int>()
    val source = this
    return object: Sequence<Int> {
        override fun iterator(): Iterator<Int> = object: Iterator<Int> {
            var index = 0
            override fun hasNext(): Boolean = index < source.size
            override fun next(): Int {
                if (!hasNext()) throw NoSuchElementException()
                val element = source[index]
                index++
                return element
            }
        }
    }
}
public fun IntArray.joinToString(separator: CharSequence = ", ", prefix: CharSequence = "", postfix: CharSequence = "", limit: Int = -1, truncated: CharSequence = "...", transform: ((Int) -> CharSequence)? = null): String = this.asSequence().joinToString(separator, prefix, postfix, limit, truncated, transform)

public fun LongArray.asSequence(): Sequence<Long> {
    if (this.size == 0) return emptySequence<Long>()
    val source = this
    return object: Sequence<Long> {
        override fun iterator(): Iterator<Long> = object: Iterator<Long> {
            var index = 0
            override fun hasNext(): Boolean = index < source.size
            override fun next(): Long {
                if (!hasNext()) throw NoSuchElementException()
                val element = source[index]
                index++
                return element
            }
        }
    }
}
public fun LongArray.joinToString(separator: CharSequence = ", ", prefix: CharSequence = "", postfix: CharSequence = "", limit: Int = -1, truncated: CharSequence = "...", transform: ((Long) -> CharSequence)? = null): String = this.asSequence().joinToString(separator, prefix, postfix, limit, truncated, transform)

public fun FloatArray.asSequence(): Sequence<Float> {
    if (this.size == 0) return emptySequence<Float>()
    val source = this
    return object: Sequence<Float> {
        override fun iterator(): Iterator<Float> = object: Iterator<Float> {
            var index = 0
            override fun hasNext(): Boolean = index < source.size
            override fun next(): Float {
                if (!hasNext()) throw NoSuchElementException()
                val element = source[index]
                index++
                return element
            }
        }
    }
}
public fun FloatArray.joinToString(separator: CharSequence = ", ", prefix: CharSequence = "", postfix: CharSequence = "", limit: Int = -1, truncated: CharSequence = "...", transform: ((Float) -> CharSequence)? = null): String = this.asSequence().joinToString(separator, prefix, postfix, limit, truncated, transform)

public fun DoubleArray.asSequence(): Sequence<Double> {
    if (this.size == 0) return emptySequence<Double>()
    val source = this
    return object: Sequence<Double> {
        override fun iterator(): Iterator<Double> = object: Iterator<Double> {
            var index = 0
            override fun hasNext(): Boolean = index < source.size
            override fun next(): Double {
                if (!hasNext()) throw NoSuchElementException()
                val element = source[index]
                index++
                return element
            }
        }
    }
}
public fun DoubleArray.joinToString(separator: CharSequence = ", ", prefix: CharSequence = "", postfix: CharSequence = "", limit: Int = -1, truncated: CharSequence = "...", transform: ((Double) -> CharSequence)? = null): String = this.asSequence().joinToString(separator, prefix, postfix, limit, truncated, transform)

public fun BooleanArray.asSequence(): Sequence<Boolean> {
    if (this.size == 0) return emptySequence<Boolean>()
    val source = this
    return object: Sequence<Boolean> {
        override fun iterator(): Iterator<Boolean> = object: Iterator<Boolean> {
            var index = 0
            override fun hasNext(): Boolean = index < source.size
            override fun next(): Boolean {
                if (!hasNext()) throw NoSuchElementException()
                val element = source[index]
                index++
                return element
            }
        }
    }
}
public fun BooleanArray.joinToString(separator: CharSequence = ", ", prefix: CharSequence = "", postfix: CharSequence = "", limit: Int = -1, truncated: CharSequence = "...", transform: ((Boolean) -> CharSequence)? = null): String = this.asSequence().joinToString(separator, prefix, postfix, limit, truncated, transform)

public fun CharArray.asSequence(): Sequence<Char> {
    if (this.size == 0) return emptySequence<Char>()
    val source = this
    return object: Sequence<Char> {
        override fun iterator(): Iterator<Char> = object: Iterator<Char> {
            var index = 0
            override fun hasNext(): Boolean = index < source.size
            override fun next(): Char {
                if (!hasNext()) throw NoSuchElementException()
                val element = source[index]
                index++
                return element
            }
        }
    }
}
public fun CharArray.joinToString(separator: CharSequence = ", ", prefix: CharSequence = "", postfix: CharSequence = "", limit: Int = -1, truncated: CharSequence = "...", transform: ((Char) -> CharSequence)? = null): String = this.asSequence().joinToString(separator, prefix, postfix, limit, truncated, transform)

public fun ByteArray.asSequence(): Sequence<Byte> {
    if (this.size == 0) return emptySequence<Byte>()
    val source = this
    return object: Sequence<Byte> {
        override fun iterator(): Iterator<Byte> = object: Iterator<Byte> {
            var index = 0
            override fun hasNext(): Boolean = index < source.size
            override fun next(): Byte {
                if (!hasNext()) throw NoSuchElementException()
                val element = source[index]
                index++
                return element
            }
        }
    }
}
public fun ByteArray.joinToString(separator: CharSequence = ", ", prefix: CharSequence = "", postfix: CharSequence = "", limit: Int = -1, truncated: CharSequence = "...", transform: ((Byte) -> CharSequence)? = null): String = this.asSequence().joinToString(separator, prefix, postfix, limit, truncated, transform)

public fun ShortArray.asSequence(): Sequence<Short> {
    if (this.size == 0) return emptySequence<Short>()
    val source = this
    return object: Sequence<Short> {
        override fun iterator(): Iterator<Short> = object: Iterator<Short> {
            var index = 0
            override fun hasNext(): Boolean = index < source.size
            override fun next(): Short {
                if (!hasNext()) throw NoSuchElementException()
                val element = source[index]
                index++
                return element
            }
        }
    }
}
public fun ShortArray.joinToString(separator: CharSequence = ", ", prefix: CharSequence = "", postfix: CharSequence = "", limit: Int = -1, truncated: CharSequence = "...", transform: ((Short) -> CharSequence)? = null): String = this.asSequence().joinToString(separator, prefix, postfix, limit, truncated, transform)

public fun <T> Array<out T>.asList(): List<T> = __jvmArrayList(this)
fun <T> Array<out T>.toList(): List<T> = this.asSequence().toList()
fun <T> Array<out T>.distinct(): List<T> = this.toMutableSet().toList()
fun <T> Array<out T>.toMutableList(): MutableList<T> = this.asSequence().toMutableList()
fun <T> Array<out T>.toSet(): Set<T> = this.asSequence().toSet()
fun <T> Array<out T>.toMutableSet(): MutableSet<T> = this.asSequence().toMutableSet()

fun <T> Array<out T>.isEmpty(): Boolean = this.size == 0
fun <T> Array<out T>.isNotEmpty(): Boolean = this.size != 0

@kotlin.jvm.JvmName("getIndices")
fun <T> Array<out T>.arrayIndices(): kotlin.ranges.IntRange = kotlin.ranges.IntRange(0, this.size - 1)
@kotlin.jvm.JvmName("getIndices")
fun IntArray.arrayIndices(): kotlin.ranges.IntRange = kotlin.ranges.IntRange(0, this.size - 1)

@kotlin.jvm.JvmName("getLastIndex")
fun IntArray.arrayLastIndex(): Int = this.size - 1

fun IntArray.toList(): List<Int> = this.asSequence().toList()
public fun IntArray.toMutableList(): MutableList<Int> = this.asSequence().toMutableList()

fun IntArray.isEmpty(): Boolean = this.size == 0
fun IntArray.isNotEmpty(): Boolean = this.size != 0
fun LongArray.toList(): List<Long> = this.asSequence().toList()
public fun LongArray.toMutableList(): MutableList<Long> = this.asSequence().toMutableList()
fun LongArray.isEmpty(): Boolean = this.size == 0
fun LongArray.isNotEmpty(): Boolean = this.size != 0
fun FloatArray.toList(): List<Float> = this.asSequence().toList()
public fun FloatArray.toMutableList(): MutableList<Float> = this.asSequence().toMutableList()
fun FloatArray.isEmpty(): Boolean = this.size == 0
fun FloatArray.isNotEmpty(): Boolean = this.size != 0
fun DoubleArray.toList(): List<Double> = this.asSequence().toList()
public fun DoubleArray.toMutableList(): MutableList<Double> = this.asSequence().toMutableList()
fun DoubleArray.isEmpty(): Boolean = this.size == 0
fun DoubleArray.isNotEmpty(): Boolean = this.size != 0
fun BooleanArray.toList(): List<Boolean> = this.asSequence().toList()
public fun BooleanArray.toMutableList(): MutableList<Boolean> = this.asSequence().toMutableList()
fun BooleanArray.isEmpty(): Boolean = this.size == 0
fun BooleanArray.isNotEmpty(): Boolean = this.size != 0
fun CharArray.toList(): List<Char> = this.asSequence().toList()
public fun CharArray.toMutableList(): MutableList<Char> = this.asSequence().toMutableList()
fun CharArray.isEmpty(): Boolean = this.size == 0
fun CharArray.isNotEmpty(): Boolean = this.size != 0
fun ByteArray.toList(): List<Byte> = this.asSequence().toList()
public fun ByteArray.toMutableList(): MutableList<Byte> = this.asSequence().toMutableList()
fun ByteArray.isEmpty(): Boolean = this.size == 0
fun ByteArray.isNotEmpty(): Boolean = this.size != 0
fun ShortArray.toList(): List<Short> = this.asSequence().toList()
public fun ShortArray.toMutableList(): MutableList<Short> = this.asSequence().toMutableList()
fun ShortArray.isEmpty(): Boolean = this.size == 0
fun ShortArray.isNotEmpty(): Boolean = this.size != 0

public fun <T> Array<out Array<out T>>.flatten(): List<T> {
    val result = mutableListOf<T>()
    for (element in this) {
        for (nestedElement in element) result.add(nestedElement)
    }
    return result
}
