@file:kotlin.jvm.JvmName("ArraysKt")

package kotlin.collections

public fun ByteArray.first(): Byte {
    if (size == 0) throw NoSuchElementException("Array is empty.")
    return this[0]
}

public fun ByteArray.last(): Byte {
    if (size == 0) throw NoSuchElementException("Array is empty.")
    return this[size - 1]
}

public fun ByteArray.firstOrNull(): Byte? = if (size == 0) null else this[0]

public fun ByteArray.lastOrNull(): Byte? = if (size == 0) null else this[size - 1]

public fun ShortArray.first(): Short {
    if (size == 0) throw NoSuchElementException("Array is empty.")
    return this[0]
}

public fun ShortArray.last(): Short {
    if (size == 0) throw NoSuchElementException("Array is empty.")
    return this[size - 1]
}

public fun ShortArray.firstOrNull(): Short? = if (size == 0) null else this[0]

public fun ShortArray.lastOrNull(): Short? = if (size == 0) null else this[size - 1]

public fun IntArray.first(): Int {
    if (size == 0) throw NoSuchElementException("Array is empty.")
    return this[0]
}

public fun IntArray.last(): Int {
    if (size == 0) throw NoSuchElementException("Array is empty.")
    return this[size - 1]
}

public fun IntArray.firstOrNull(): Int? = if (size == 0) null else this[0]

public fun IntArray.lastOrNull(): Int? = if (size == 0) null else this[size - 1]

public fun LongArray.first(): Long {
    if (size == 0) throw NoSuchElementException("Array is empty.")
    return this[0]
}

public fun LongArray.last(): Long {
    if (size == 0) throw NoSuchElementException("Array is empty.")
    return this[size - 1]
}

public fun LongArray.firstOrNull(): Long? = if (size == 0) null else this[0]

public fun LongArray.lastOrNull(): Long? = if (size == 0) null else this[size - 1]

public fun FloatArray.first(): Float {
    if (size == 0) throw NoSuchElementException("Array is empty.")
    return this[0]
}

public fun FloatArray.last(): Float {
    if (size == 0) throw NoSuchElementException("Array is empty.")
    return this[size - 1]
}

public fun FloatArray.firstOrNull(): Float? = if (size == 0) null else this[0]

public fun FloatArray.lastOrNull(): Float? = if (size == 0) null else this[size - 1]

public fun DoubleArray.first(): Double {
    if (size == 0) throw NoSuchElementException("Array is empty.")
    return this[0]
}

public fun DoubleArray.last(): Double {
    if (size == 0) throw NoSuchElementException("Array is empty.")
    return this[size - 1]
}

public fun DoubleArray.firstOrNull(): Double? = if (size == 0) null else this[0]

public fun DoubleArray.lastOrNull(): Double? = if (size == 0) null else this[size - 1]

public fun BooleanArray.first(): Boolean {
    if (size == 0) throw NoSuchElementException("Array is empty.")
    return this[0]
}

public fun BooleanArray.last(): Boolean {
    if (size == 0) throw NoSuchElementException("Array is empty.")
    return this[size - 1]
}

public fun BooleanArray.firstOrNull(): Boolean? = if (size == 0) null else this[0]

public fun BooleanArray.lastOrNull(): Boolean? = if (size == 0) null else this[size - 1]

public fun CharArray.first(): Char {
    if (size == 0) throw NoSuchElementException("Array is empty.")
    return this[0]
}

public fun CharArray.last(): Char {
    if (size == 0) throw NoSuchElementException("Array is empty.")
    return this[size - 1]
}

public fun CharArray.firstOrNull(): Char? = if (size == 0) null else this[0]

public fun CharArray.lastOrNull(): Char? = if (size == 0) null else this[size - 1]
