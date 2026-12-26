/*
 * Copyright 2010-2024 JetBrains s.r.o. and Kotlin Programming Language contributors.
 * Use of this source code is governed by the Apache 2.0 license that can be found in the license/LICENSE.txt file.
 */

// Derived from Kotlin 2.4.20 jvmMain/kotlin/jvm/internal/ArrayIterators.kt.
// Existing specialized iterator classes: Char, Int, Long.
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
