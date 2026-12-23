package kotlin.collections

import kotlin.internal.__valuesEqual

public operator fun <@kotlin.internal.OnlyInputTypes T> Array<out T>.contains(element: T): Boolean {
    var i = 0
    val sz = this.size
    while (i < sz) {
        if (__valuesEqual(this[i], element)) return true
        i++
    }
    return false
}

public operator fun BooleanArray.contains(element: Boolean): Boolean {
    var i = 0
    val sz = this.size
    while (i < sz) {
        if (this[i] == element) return true
        i++
    }
    return false
}

public operator fun ByteArray.contains(element: Byte): Boolean {
    var i = 0
    val sz = this.size
    while (i < sz) {
        if (this[i] == element) return true
        i++
    }
    return false
}

public operator fun CharArray.contains(element: Char): Boolean {
    var i = 0
    val sz = this.size
    while (i < sz) {
        if (this[i] == element) return true
        i++
    }
    return false
}

public operator fun IntArray.contains(element: Int): Boolean {
    var i = 0
    val sz = this.size
    while (i < sz) {
        if (this[i] == element) return true
        i++
    }
    return false
}

public operator fun LongArray.contains(element: Long): Boolean {
    var i = 0
    val sz = this.size
    while (i < sz) {
        if (this[i] == element) return true
        i++
    }
    return false
}

public operator fun ShortArray.contains(element: Short): Boolean {
    var i = 0
    val sz = this.size
    while (i < sz) {
        if (this[i] == element) return true
        i++
    }
    return false
}

public fun <@kotlin.internal.OnlyInputTypes T> Array<out T>.indexOf(element: T): Int {
    var i = 0
    val sz = this.size
    while (i < sz) {
        if (__valuesEqual(this[i], element)) return i
        i++
    }
    return -1
}

public fun <@kotlin.internal.OnlyInputTypes T> Array<out T>.lastIndexOf(element: T): Int {
    var i = this.size - 1
    while (i >= 0) {
        if (__valuesEqual(this[i], element)) return i
        i--
    }
    return -1
}

public inline fun <T> Array<out T>.indexOfFirst(predicate: (T) -> Boolean): Int {
    var i = 0
    val sz = this.size
    while (i < sz) {
        if (predicate(this[i])) return i
        i++
    }
    return -1
}

public inline fun <T> Array<out T>.indexOfLast(predicate: (T) -> Boolean): Int {
    var i = size - 1
    while (i >= 0) {
        if (predicate(this[i])) return i
        i--
    }
    return -1
}

// Exception messages match kotlinc's Array wording
// ("Array is empty." / "Array contains no element matching the predicate.").

public fun <T> Array<out T>.find(predicate: (T) -> Boolean): T? {
    var i = 0
    val sz = this.size
    while (i < sz) {
        val element = this[i]
        if (predicate(element)) return element
        i++
    }
    return null
}

public fun <T> Array<out T>.findLast(predicate: (T) -> Boolean): T? {
    var i = this.size - 1
    while (i >= 0) {
        val element = this[i]
        if (predicate(element)) return element
        i--
    }
    return null
}

public fun <T> Array<out T>.first(): T {
    if (this.size == 0) throw NoSuchElementException("Array is empty.")
    return this[0]
}

public fun <T> Array<out T>.first(predicate: (T) -> Boolean): T {
    var i = 0
    val sz = this.size
    while (i < sz) {
        val element = this[i]
        if (predicate(element)) return element
        i++
    }
    throw NoSuchElementException("Array contains no element matching the predicate.")
}

public fun <T> Array<out T>.firstOrNull(): T? {
    if (this.size == 0) return null
    return this[0]
}

public fun <T> Array<out T>.firstOrNull(predicate: (T) -> Boolean): T? {
    var i = 0
    val sz = this.size
    while (i < sz) {
        val element = this[i]
        if (predicate(element)) return element
        i++
    }
    return null
}

public fun <T> Array<out T>.last(): T {
    if (this.size == 0) throw NoSuchElementException("Array is empty.")
    return this[this.size - 1]
}

public fun <T> Array<out T>.last(predicate: (T) -> Boolean): T {
    var i = this.size - 1
    while (i >= 0) {
        val element = this[i]
        if (predicate(element)) return element
        i--
    }
    throw NoSuchElementException("Array contains no element matching the predicate.")
}

public fun <T> Array<out T>.lastOrNull(): T? {
    if (this.size == 0) return null
    return this[this.size - 1]
}

public fun <T> Array<out T>.lastOrNull(predicate: (T) -> Boolean): T? {
    var i = this.size - 1
    while (i >= 0) {
        val element = this[i]
        if (predicate(element)) return element
        i--
    }
    return null
}

@SinceKotlin("1.5")
public inline fun <T, R : Any> Array<out T>.firstNotNullOfOrNull(transform: (T) -> R?): R? {
    val length = size
    var index = 0
    while (index < length) {
        val result = transform(this[index])
        if (result != null) return result
        index++
    }
    return null
}

@SinceKotlin("1.5")
public inline fun <T, R : Any> Array<out T>.firstNotNullOf(transform: (T) -> R?): R {
    val length = size
    var index = 0
    while (index < length) {
        val result = transform(this[index])
        if (result != null) return result
        index++
    }
    throw NoSuchElementException("No element of the array was transformed to a non-null value.")
}

public fun <T> Array<out T>.any(): Boolean = this.size != 0

public fun <T> Array<out T>.any(predicate: (T) -> Boolean): Boolean {
    var i = 0
    val sz = this.size
    while (i < sz) {
        if (predicate(this[i])) return true
        i++
    }
    return false
}

public fun <T> Array<out T>.all(predicate: (T) -> Boolean): Boolean {
    var i = 0
    val sz = this.size
    while (i < sz) {
        if (!predicate(this[i])) return false
        i++
    }
    return true
}

public fun <T> Array<out T>.none(): Boolean = this.size == 0

public fun <T> Array<out T>.none(predicate: (T) -> Boolean): Boolean {
    var i = 0
    val sz = this.size
    while (i < sz) {
        if (predicate(this[i])) return false
        i++
    }
    return true
}

public fun <T> Array<out T>.count(): Int = this.size

public fun <T> Array<out T>.count(predicate: (T) -> Boolean): Int {
    var count = 0
    var i = 0
    val sz = this.size
    while (i < sz) {
        if (predicate(this[i])) count++
        i++
    }
    return count
}

@ExperimentalUnsignedTypes
public operator fun UByteArray.contains(element: UByte): Boolean {
    var index = 0
    while (index < size) {
        if (this[index] == element) return true
        index++
    }
    return false
}

@ExperimentalUnsignedTypes
public operator fun UShortArray.contains(element: UShort): Boolean {
    var index = 0
    while (index < size) {
        if (this[index] == element) return true
        index++
    }
    return false
}

@ExperimentalUnsignedTypes
public operator fun UIntArray.contains(element: UInt): Boolean {
    var index = 0
    while (index < size) {
        if (this[index] == element) return true
        index++
    }
    return false
}

@ExperimentalUnsignedTypes
public operator fun ULongArray.contains(element: ULong): Boolean {
    var index = 0
    while (index < size) {
        if (this[index] == element) return true
        index++
    }
    return false
}
