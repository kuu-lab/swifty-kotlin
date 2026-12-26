/*
 * Copyright 2010-2024 JetBrains s.r.o. and Kotlin Programming Language contributors.
 * Use of this source code is governed by the Apache 2.0 license that can be found in the license/LICENSE.txt file.
 */

// Derived from Kotlin 2.4.20 jvmMain/kotlin/jvm/internal/ArrayIterators.kt.
// Specialized iterator classes are ordinary bundled Kotlin declarations.
package kotlin.jvm.internal

private class ArrayCharIterator(private val array: CharArray) : CharIterator() {
    private var index = 0
    override fun hasNext(): Boolean = index < array.size
    override fun nextChar(): Char {
        try {
            return array[index++]
        } catch (exception: ArrayIndexOutOfBoundsException) {
            index--
            throw NoSuchElementException(exception.message)
        }
    }
}

public fun iterator(array: CharArray): CharIterator = ArrayCharIterator(array)

private class ArrayIntIterator(private val array: IntArray) : IntIterator() {
    private var index = 0
    override fun hasNext(): Boolean = index < array.size
    override fun nextInt(): Int {
        try {
            return array[index++]
        } catch (exception: ArrayIndexOutOfBoundsException) {
            index--
            throw NoSuchElementException(exception.message)
        }
    }
}

public fun iterator(array: IntArray): IntIterator = ArrayIntIterator(array)

private class ArrayLongIterator(private val array: LongArray) : LongIterator() {
    private var index = 0
    override fun hasNext(): Boolean = index < array.size
    override fun nextLong(): Long {
        try {
            return array[index++]
        } catch (exception: ArrayIndexOutOfBoundsException) {
            index--
            throw NoSuchElementException(exception.message)
        }
    }
}

public fun iterator(array: LongArray): LongIterator = ArrayLongIterator(array)

private class ArrayByteIterator(private val array: ByteArray) : ByteIterator() {
    private var index = 0
    override fun hasNext(): Boolean = index < array.size
    override fun nextByte(): Byte {
        try {
            return array[index++]
        } catch (exception: ArrayIndexOutOfBoundsException) {
            index--
            throw NoSuchElementException(exception.message)
        }
    }
}

public fun iterator(array: ByteArray): ByteIterator = ArrayByteIterator(array)

private class ArrayShortIterator(private val array: ShortArray) : ShortIterator() {
    private var index = 0
    override fun hasNext(): Boolean = index < array.size
    override fun nextShort(): Short {
        try {
            return array[index++]
        } catch (exception: ArrayIndexOutOfBoundsException) {
            index--
            throw NoSuchElementException(exception.message)
        }
    }
}

public fun iterator(array: ShortArray): ShortIterator = ArrayShortIterator(array)

private class ArrayFloatIterator(private val array: FloatArray) : FloatIterator() {
    private var index = 0
    override fun hasNext(): Boolean = index < array.size
    override fun nextFloat(): Float {
        try {
            return array[index++]
        } catch (exception: ArrayIndexOutOfBoundsException) {
            index--
            throw NoSuchElementException(exception.message)
        }
    }
}

public fun iterator(array: FloatArray): FloatIterator = ArrayFloatIterator(array)

private class ArrayDoubleIterator(private val array: DoubleArray) : DoubleIterator() {
    private var index = 0
    override fun hasNext(): Boolean = index < array.size
    override fun nextDouble(): Double {
        try {
            return array[index++]
        } catch (exception: ArrayIndexOutOfBoundsException) {
            index--
            throw NoSuchElementException(exception.message)
        }
    }
}

public fun iterator(array: DoubleArray): DoubleIterator = ArrayDoubleIterator(array)

private class ArrayBooleanIterator(private val array: BooleanArray) : BooleanIterator() {
    private var index = 0
    override fun hasNext(): Boolean = index < array.size
    override fun nextBoolean(): Boolean {
        try {
            return array[index++]
        } catch (exception: ArrayIndexOutOfBoundsException) {
            index--
            throw NoSuchElementException(exception.message)
        }
    }
}

public fun iterator(array: BooleanArray): BooleanIterator = ArrayBooleanIterator(array)
