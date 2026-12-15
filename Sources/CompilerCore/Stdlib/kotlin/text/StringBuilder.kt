package kotlin.text

import kotlin.internal.KsSymbolName

/**
 * Pure-Kotlin StringBuilder backed by a UTF-16 [CharArray] buffer and a
 * logical [count]. The buffer size is the builder capacity, mirroring
 * java.lang.AbstractStringBuilder (default capacity 16, growth to
 * `2 * capacity + 2`, `length + 16` for String/CharSequence seeds).
 */
public class StringBuilder : Appendable, CharSequence, Comparable<StringBuilder> {
    private var buffer: CharArray
    private var count: Int = 0

    constructor() {
        buffer = CharArray(16)
    }

    constructor(content: String) {
        buffer = CharArray(content.length + 16)
        appendString(content)
    }

    constructor(content: CharSequence) {
        buffer = CharArray(content.length + 16)
        appendCharSequenceRange(content, 0, content.length)
    }

    constructor(capacity: Int) {
        if (capacity < 0) {
            throw NegativeArraySizeException("$capacity")
        }
        buffer = CharArray(capacity)
    }

    override val length: Int
        get() = count

    override operator fun get(index: Int): Char {
        checkElementIndex(index)
        return buffer[index]
    }

    fun getChars(srcBegin: Int, srcEnd: Int, dst: CharArray?, dstBegin: Int) {
        if (srcBegin < 0 || srcEnd < srcBegin || srcEnd > length) {
            throw java.lang.StringIndexOutOfBoundsException(
                "Range [$srcBegin, $srcEnd) out of bounds for length $length"
            )
        }
        if (dst == null) {
            throw NullPointerException("Cannot read the array length because \"dst\" is null")
        }
        val count = srcEnd - srcBegin
        if (dstBegin < 0 || dstBegin > dst.size - count) {
            throw IndexOutOfBoundsException(
                "Range [$dstBegin, ${dstBegin + count}) out of bounds for length ${dst.size}"
            )
        }
        for (offset in 0 until count) {
            dst[dstBegin + offset] = this[srcBegin + offset]
        }
    }

    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence =
        toString().substring(startIndex, endIndex)

    override fun append(value: Char): StringBuilder {
        if (count == buffer.size) ensureCapacityInternal(count + 1)
        buffer[count] = value
        count += 1
        return this
    }

    override fun append(value: CharSequence?): StringBuilder {
        if (value == null) return append("null")
        val endIndex = value.length
        return appendCharSequenceRange(value, 0, endIndex)
    }

    override fun append(value: CharSequence?, startIndex: Int, endIndex: Int): StringBuilder {
        if (value == null) return appendCharSequenceRange("null", startIndex, endIndex)
        return appendCharSequenceRange(value, startIndex, endIndex)
    }

    fun append(value: String?): StringBuilder =
        appendString(if (value == null) "null" else value)

    fun append(value: Boolean): StringBuilder =
        appendString(value.toString())

    fun append(value: Int): StringBuilder =
        appendString(value.toString())

    fun appendCodePoint(codePoint: Int): StringBuilder {
        if (codePoint < 0 || codePoint > 0x10FFFF) {
            throw IllegalArgumentException()
        }
        // JVM accepts surrogate code points as individual UTF-16 code units.
        if (codePoint < 0x10000) return append(codePoint.toChar())

        val supplementary = codePoint - 0x10000
        append((0xD800 + (supplementary shr 10)).toChar())
        append((0xDC00 + (supplementary and 0x3FF)).toChar())
        return this
    }

    fun codePointAt(index: Int): Int {
        if (index < 0 || index >= length) {
            throw java.lang.StringIndexOutOfBoundsException("Index $index out of bounds for length $length")
        }
        val first = this[index]
        if (first.isHighSurrogate() && index < length - 1) {
            val second = this[index + 1]
            if (second.isLowSurrogate()) {
                return ((first.code - 0xD800) shl 10) + (second.code - 0xDC00) + 0x10000
            }
        }
        return first.code
    }

    fun codePointBefore(index: Int): Int {
        if (index <= 0 || index > length) {
            throw java.lang.StringIndexOutOfBoundsException("Index ${index - 1} out of bounds for length $length")
        }
        val first = this[index - 1]
        if (first.isLowSurrogate() && index > 1) {
            val second = this[index - 2]
            if (second.isHighSurrogate()) {
                return ((second.code - 0xD800) shl 10) + (first.code - 0xDC00) + 0x10000
            }
        }
        return first.code
    }

    fun codePointCount(beginIndex: Int, endIndex: Int): Int {
        if (beginIndex < 0 || endIndex > length || beginIndex > endIndex) {
            throw IndexOutOfBoundsException("Range [$beginIndex, $endIndex) out of bounds for length $length")
        }
        var count = 0
        var index = beginIndex
        while (index < endIndex) {
            val first = this[index]
            index++
            if (first.isHighSurrogate() && index < endIndex && this[index].isLowSurrogate()) {
                index++
            }
            count++
        }
        return count
    }

    fun append(value: Long): StringBuilder =
        appendString(value.toString())

    fun append(value: Float): StringBuilder =
        appendString(value.toString())

    fun append(value: Double): StringBuilder =
        appendString(value.toString())

    fun append(value: Any?): StringBuilder =
        appendString(value.toString())

    fun append(value: Byte): StringBuilder =
        appendString(value.toString())

    fun append(value: Short): StringBuilder =
        appendString(value.toString())

    // JVM's CharArray platform overload accepts nullable arguments, but throws on null.
    fun append(value: CharArray?): StringBuilder {
        if (value == null) {
            throw NullPointerException("Cannot read the array length because \"str\" is null")
        }
        return appendRange(value, 0, value.size)
    }

    fun append(str: CharArray, offset: Int, len: Int): StringBuilder {
        if (offset < 0 || len < 0 || offset > str.size - len) {
            throw IndexOutOfBoundsException("Range [$offset, ${offset + len}) out of bounds for length ${str.size}")
        }
        return appendRange(str, offset, offset + len)
    }

    fun append(vararg value: Any?): StringBuilder {
        var index = 0
        while (index < value.size) {
            appendString(value[index].toString())
            index += 1
        }
        return this
    }

    fun appendLine(value: Any?): StringBuilder {
        appendString(value.toString())
        appendString("\n")
        return this
    }

    @SinceKotlin("1.4")
    @kotlin.internal.InlineOnly
    @IgnorableReturnValue
    inline fun appendLine(value: Boolean): StringBuilder = append(value).appendLine()

    @SinceKotlin("1.4")
    @kotlin.internal.InlineOnly
    @IgnorableReturnValue
    inline fun appendLine(value: Byte): StringBuilder = append(value.toInt()).appendLine()

    @SinceKotlin("1.4")
    @kotlin.internal.InlineOnly
    @IgnorableReturnValue
    inline fun appendLine(value: Char): StringBuilder = append(value).appendLine()

    @SinceKotlin("1.4")
    @kotlin.internal.InlineOnly
    @IgnorableReturnValue
    inline fun appendLine(value: CharArray): StringBuilder = append(value).appendLine()

    @SinceKotlin("1.4")
    @kotlin.internal.InlineOnly
    @IgnorableReturnValue
    inline fun appendLine(value: CharSequence?): StringBuilder = append(value).appendLine()

    @SinceKotlin("1.4")
    @kotlin.internal.InlineOnly
    @IgnorableReturnValue
    inline fun appendLine(value: Double): StringBuilder = append(value).appendLine()

    @SinceKotlin("1.4")
    @kotlin.internal.InlineOnly
    @IgnorableReturnValue
    inline fun appendLine(value: Float): StringBuilder = append(value).appendLine()

    @SinceKotlin("1.4")
    @kotlin.internal.InlineOnly
    @IgnorableReturnValue
    inline fun appendLine(value: Int): StringBuilder = append(value).appendLine()

    @SinceKotlin("1.4")
    @kotlin.internal.InlineOnly
    @IgnorableReturnValue
    inline fun appendLine(value: Long): StringBuilder = append(value).appendLine()

    @SinceKotlin("1.4")
    @kotlin.internal.InlineOnly
    @IgnorableReturnValue
    inline fun appendLine(value: Short): StringBuilder = append(value.toInt()).appendLine()

    @SinceKotlin("1.4")
    @kotlin.internal.InlineOnly
    @IgnorableReturnValue
    inline fun appendLine(value: String?): StringBuilder = append(value).appendLine()

    fun appendLine(): StringBuilder {
        appendString("\n")
        return this
    }

    @Deprecated(
        "Use appendLine instead. Note that the new method always appends the line feed character '\\n' regardless of the system line separator.",
        ReplaceWith("appendLine()")
    )
    @DeprecatedSinceKotlin(warningSince = "1.4", errorSince = "2.1")
    fun appendln(): StringBuilder = appendLine()

    @Suppress("DEPRECATION_ERROR")
    @Deprecated(
        "Use appendLine instead. Note that the new method always appends the line feed character '\\n' regardless of the system line separator.",
        ReplaceWith("appendLine(value)")
    )
    @DeprecatedSinceKotlin(warningSince = "1.4", errorSince = "2.1")
    @kotlin.internal.InlineOnly
    inline fun appendln(value: Any?): StringBuilder = append(value).appendln()

    @Suppress("DEPRECATION_ERROR")
    @Deprecated(
        "Use appendLine instead. Note that the new method always appends the line feed character '\\n' regardless of the system line separator.",
        ReplaceWith("appendLine(value)")
    )
    @DeprecatedSinceKotlin(warningSince = "1.4", errorSince = "2.1")
    @kotlin.internal.InlineOnly
    inline fun appendln(value: Boolean): StringBuilder = append(value).appendln()

    @Suppress("DEPRECATION_ERROR")
    @Deprecated(
        "Use appendLine instead. Note that the new method always appends the line feed character '\\n' regardless of the system line separator.",
        ReplaceWith("appendLine(value)")
    )
    @DeprecatedSinceKotlin(warningSince = "1.4", errorSince = "2.1")
    @kotlin.internal.InlineOnly
    inline fun appendln(value: Byte): StringBuilder = append(value.toInt()).appendln()

    @Suppress("DEPRECATION_ERROR")
    @Deprecated(
        "Use appendLine instead. Note that the new method always appends the line feed character '\\n' regardless of the system line separator.",
        ReplaceWith("appendLine(value)")
    )
    @DeprecatedSinceKotlin(warningSince = "1.4", errorSince = "2.1")
    @kotlin.internal.InlineOnly
    inline fun appendln(value: Double): StringBuilder = append(value).appendln()

    @Suppress("DEPRECATION_ERROR")
    @Deprecated(
        "Use appendLine instead. Note that the new method always appends the line feed character '\\n' regardless of the system line separator.",
        ReplaceWith("appendLine(value)")
    )
    @DeprecatedSinceKotlin(warningSince = "1.4", errorSince = "2.1")
    @kotlin.internal.InlineOnly
    inline fun appendln(value: Float): StringBuilder = append(value).appendln()

    @Suppress("DEPRECATION_ERROR")
    @Deprecated(
        "Use appendLine instead. Note that the new method always appends the line feed character '\\n' regardless of the system line separator.",
        ReplaceWith("appendLine(value)")
    )
    @DeprecatedSinceKotlin(warningSince = "1.4", errorSince = "2.1")
    @kotlin.internal.InlineOnly
    inline fun appendln(value: Int): StringBuilder = append(value).appendln()

    @Suppress("DEPRECATION_ERROR")
    @Deprecated(
        "Use appendLine instead. Note that the new method always appends the line feed character '\\n' regardless of the system line separator.",
        ReplaceWith("appendLine(value)")
    )
    @DeprecatedSinceKotlin(warningSince = "1.4", errorSince = "2.1")
    @kotlin.internal.InlineOnly
    inline fun appendln(value: Long): StringBuilder = append(value).appendln()

    @Suppress("DEPRECATION_ERROR")
    @Deprecated(
        "Use appendLine instead. Note that the new method always appends the line feed character '\\n' regardless of the system line separator.",
        ReplaceWith("appendLine(value)")
    )
    @DeprecatedSinceKotlin(warningSince = "1.4", errorSince = "2.1")
    @kotlin.internal.InlineOnly
    inline fun appendln(value: Short): StringBuilder = append(value.toInt()).appendln()

    @Suppress("DEPRECATION_ERROR")
    @Deprecated(
        "Use appendLine instead. Note that the new method always appends the line feed character '\\n' regardless of the system line separator.",
        ReplaceWith("appendLine(value)")
    )
    @DeprecatedSinceKotlin(warningSince = "1.4", errorSince = "2.1")
    @kotlin.internal.InlineOnly
    inline fun appendln(value: String?): StringBuilder = append(value).appendln()

    fun insert(index: Int, value: Any?): StringBuilder =
        insertString(index, value.toString())

    fun insert(index: Int, value: String?): StringBuilder =
        insertString(index, if (value == null) "null" else value)

    fun insert(index: Int, value: Char): StringBuilder =
        insertString(index, value.toString())

    fun insert(index: Int, value: Boolean): StringBuilder =
        insertString(index, value.toString())

    fun insert(index: Int, value: Int): StringBuilder =
        insertString(index, value.toString())

    fun insert(index: Int, value: Long): StringBuilder =
        insertString(index, value.toString())

    fun insert(index: Int, value: Float): StringBuilder =
        insertString(index, value.toString())

    fun insert(index: Int, value: Double): StringBuilder =
        insertString(index, value.toString())

    fun insert(index: Int, value: Byte): StringBuilder =
        insertString(index, value.toString())

    fun insert(index: Int, value: Short): StringBuilder =
        insertString(index, value.toString())

    fun insert(index: Int, value: CharArray?): StringBuilder {
        if (value == null) {
            throw NullPointerException("Cannot read the array length because \"str\" is null")
        }
        return insertRange(index, value, 0, value.size)
    }

    fun insert(index: Int, value: CharSequence?): StringBuilder {
        checkInsertIndex(index)
        if (value == null) return insertChars(index, "null", 0, 4)
        // JVM snapshots a self-referential CharSequence before opening the
        // gap, so `ab`.insert(1, itself) yields `aabb`.
        val source: CharSequence = if (value === this) toString() else value
        return insertChars(index, source, 0, source.length)
    }

    fun delete(startIndex: Int, endIndex: Int): StringBuilder {
        // AbstractStringBuilder clamps endIndex to the builder length before
        // checking the reversed range, so delete(4, 9) deletes 4..length.
        val builderLength = count
        val effectiveEnd = if (endIndex > builderLength) builderLength else endIndex
        if (startIndex < 0 || effectiveEnd < startIndex) {
            throw java.lang.StringIndexOutOfBoundsException(
                "Range [$startIndex, $effectiveEnd) out of bounds for length $builderLength"
            )
        }
        val removed = effectiveEnd - startIndex
        if (removed > 0) {
            moveTail(effectiveEnd, startIndex)
            count -= removed
        }
        return this
    }

    fun deleteRange(startIndex: Int, endIndex: Int): StringBuilder =
        delete(startIndex, endIndex)

    fun clear(): StringBuilder {
        setLength(0)
        return this
    }

    fun reverse(): StringBuilder {
        val length = count
        if (length <= 1) return this

        var low = 0
        var high = length - 1
        while (low < high) {
            val swapped = buffer[low]
            buffer[low] = buffer[high]
            buffer[high] = swapped
            low += 1
            high -= 1
        }

        // KUU-641: restore valid surrogate pairs swapped by the unit reversal,
        // matching Kotlin/JVM AbstractStringBuilder.reverse().
        var index = 0
        while (index < length - 1) {
            val first = buffer[index]
            val second = buffer[index + 1]
            if (first.isLowSurrogate() && second.isHighSurrogate()) {
                buffer[index] = second
                buffer[index + 1] = first
                index += 2
            } else {
                index += 1
            }
        }
        return this
    }

    fun deleteCharAt(index: Int): StringBuilder {
        checkElementIndex(index)
        moveTail(index + 1, index)
        count -= 1
        return this
    }

    fun deleteAt(index: Int): StringBuilder =
        deleteCharAt(index)

    operator fun set(index: Int, value: Char): Unit {
        setCharAt(index, value)
    }

    fun appendRange(value: CharSequence, startIndex: Int, endIndex: Int): StringBuilder {
        return appendCharSequenceRange(value, startIndex, endIndex)
    }

    fun appendRange(value: CharArray, startIndex: Int, endIndex: Int): StringBuilder {
        if (startIndex < 0 || startIndex > value.size || endIndex < startIndex || endIndex > value.size) {
            throw IndexOutOfBoundsException("Range [$startIndex, $endIndex) out of bounds for length ${value.size}")
        }
        val added = endIndex - startIndex
        ensureCapacityInternal(count + added)
        __kk_chararray_copy_range(value, startIndex, buffer, count, added)
        count += added
        return this
    }

    private fun appendCharSequenceRange(
        value: CharSequence,
        startIndex: Int,
        endIndex: Int
    ): StringBuilder {
        val sourceLength = value.length
        if (startIndex < 0 || startIndex > sourceLength || endIndex < startIndex || endIndex > sourceLength) {
            throw IndexOutOfBoundsException(
                "Range [$startIndex, $endIndex) out of bounds for length $sourceLength"
            )
        }
        val added = endIndex - startIndex
        ensureCapacityInternal(count + added)
        if (value is String) {
            __kk_string_copy_into_chararray(value, startIndex, endIndex, buffer, count)
            count += added
            return this
        }
        if (value is StringBuilder) {
            // Safe for `value === this`: only indices below the old count are read.
            __kk_chararray_copy_range(value.buffer, startIndex, buffer, count, added)
            count += added
            return this
        }
        var index = 0
        while (index < added) {
            buffer[count + index] = value[startIndex + index]
            index++
        }
        count += added
        return this
    }

    fun insertRange(index: Int, value: CharSequence, startIndex: Int, endIndex: Int): StringBuilder {
        // JVM checks the insertion index (StringIndexOutOfBoundsException)
        // before the source range (IndexOutOfBoundsException).
        val builderLength = count
        if (index < 0 || index > builderLength) {
            throw java.lang.StringIndexOutOfBoundsException(
                "Range [$index, $builderLength) out of bounds for length $builderLength"
            )
        }
        val sourceLength = value.length
        if (startIndex < 0 || startIndex > sourceLength || endIndex < startIndex || endIndex > sourceLength) {
            throw IndexOutOfBoundsException(
                "Range [$startIndex, $endIndex) out of bounds for length $sourceLength"
            )
        }
        val source: CharSequence = if (value === this) toString() else value
        return insertChars(index, source, startIndex, endIndex)
    }

    fun insertRange(index: Int, value: CharArray, startIndex: Int, endIndex: Int): StringBuilder {
        val builderLength = count
        if (index < 0 || index > builderLength) {
            throw java.lang.StringIndexOutOfBoundsException(
                "Range [$index, $builderLength) out of bounds for length $builderLength"
            )
        }
        if (startIndex < 0 || startIndex > value.size || endIndex < startIndex || endIndex > value.size) {
            throw java.lang.StringIndexOutOfBoundsException(
                "Range [$startIndex, $endIndex) out of bounds for length ${value.size}"
            )
        }
        val added = endIndex - startIndex
        openGap(index, added)
        __kk_chararray_copy_range(value, startIndex, buffer, index, added)
        return this
    }

    fun indexOf(string: String): Int =
        indexOf(string, 0)

    fun indexOf(string: String, startIndex: Int): Int {
        val start = if (startIndex < 0) 0 else startIndex
        val needleLength = string.length
        if (needleLength == 0) {
            return if (start < count) start else count
        }
        val lastStart = count - needleLength
        var index = start
        while (index <= lastStart) {
            if (regionMatchesAt(index, string)) return index
            index++
        }
        return -1
    }

    fun lastIndexOf(string: String): Int =
        lastIndexOf(string, count)

    fun lastIndexOf(string: String, startIndex: Int): Int {
        if (startIndex < 0) return -1
        val needleLength = string.length
        if (needleLength == 0) {
            return if (startIndex < count) startIndex else count
        }
        val lastStart = count - needleLength
        if (lastStart < 0) return -1
        var index = if (startIndex < lastStart) startIndex else lastStart
        while (index >= 0) {
            if (regionMatchesAt(index, string)) return index
            index--
        }
        return -1
    }

    fun setLength(newLength: Int): Unit {
        if (newLength < 0) {
            throw java.lang.StringIndexOutOfBoundsException("String index out of range: $newLength")
        }
        if (newLength > count) {
            ensureCapacityInternal(newLength)
            // The buffer may hold stale characters from an earlier shrink;
            // JVM pads the grown region with '\u0000'.
            var index = count
            while (index < newLength) {
                buffer[index] = 0.toChar()
                index++
            }
        }
        count = newLength
    }

    fun substring(startIndex: Int): String {
        val builderLength = count
        if (startIndex < 0 || startIndex > builderLength) {
            throw java.lang.StringIndexOutOfBoundsException(
                "Range [$startIndex, $builderLength) out of bounds for length $builderLength"
            )
        }
        return copyToString(startIndex, builderLength)
    }

    fun substring(startIndex: Int, endIndex: Int): String {
        val builderLength = count
        if (startIndex < 0 || startIndex > builderLength || endIndex < startIndex || endIndex > builderLength) {
            throw java.lang.StringIndexOutOfBoundsException(
                "Range [$startIndex, $endIndex) out of bounds for length $builderLength"
            )
        }
        return copyToString(startIndex, endIndex)
    }

    fun toCharArray(
        destination: CharArray,
        destinationOffset: Int = 0,
        startIndex: Int = 0,
        endIndex: Int = this.length
    ): Unit {
        val builderLength = count
        if (startIndex < 0 || startIndex > builderLength || endIndex < startIndex || endIndex > builderLength) {
            throw java.lang.StringIndexOutOfBoundsException(
                "Range [$startIndex, $endIndex) out of bounds for length $builderLength"
            )
        }
        val copied = endIndex - startIndex
        if (destinationOffset < 0 || destinationOffset > destination.size - copied) {
            throw IndexOutOfBoundsException(
                "Range [$destinationOffset, ${destinationOffset + copied}) out of bounds for length ${destination.size}"
            )
        }
        __kk_chararray_copy_range(buffer, startIndex, destination, destinationOffset, copied)
    }

    fun setRange(startIndex: Int, endIndex: Int, value: String): StringBuilder =
        replaceString(startIndex, endIndex, value, true)

    fun replace(start: Int, end: Int, str: String): StringBuilder =
        replaceString(start, end, str, true)

    fun setCharAt(index: Int, value: Char): Unit {
        checkElementIndex(index)
        buffer[index] = value
    }

    fun capacity(): Int =
        buffer.size

    fun ensureCapacity(minimumCapacity: Int): Unit {
        ensureCapacityInternal(minimumCapacity)
    }

    fun trimToSize(): Unit {
        if (buffer.size > count) {
            buffer = copyBuffer(count)
        }
    }

    override fun toString(): String =
        copyToString(0, count)

    override operator fun compareTo(other: StringBuilder): Int {
        val limit = if (length < other.length) length else other.length
        var index = 0
        while (index < limit) {
            val difference = this[index].code - other[index].code
            if (difference != 0) return difference
            index++
        }
        return length - other.length
    }

    private fun appendString(value: String): StringBuilder {
        val added = value.length
        ensureCapacityInternal(count + added)
        __kk_string_copy_into_chararray(value, 0, added, buffer, count)
        count += added
        return this
    }

    private fun insertString(index: Int, value: String): StringBuilder {
        checkInsertIndex(index)
        return insertChars(index, value, 0, value.length)
    }

    /** Inserts `value[startIndex, endIndex)` at [index]; bounds are pre-checked. */
    private fun insertChars(index: Int, value: CharSequence, startIndex: Int, endIndex: Int): StringBuilder {
        val added = endIndex - startIndex
        openGap(index, added)
        if (value is String) {
            __kk_string_copy_into_chararray(value, startIndex, endIndex, buffer, index)
            return this
        }
        var offset = 0
        while (offset < added) {
            buffer[index + offset] = value[startIndex + offset]
            offset++
        }
        return this
    }

    private fun replaceString(startIndex: Int, endIndex: Int, value: String, clampEnd: Boolean): StringBuilder {
        val builderLength = count
        val effectiveEnd = if (clampEnd && endIndex > builderLength) builderLength else endIndex
        if (startIndex < 0 || effectiveEnd < startIndex || effectiveEnd > builderLength) {
            throw java.lang.StringIndexOutOfBoundsException(
                "Range [$startIndex, $effectiveEnd) out of bounds for length $builderLength"
            )
        }
        val removed = effectiveEnd - startIndex
        val added = value.length
        val newCount = builderLength - removed + added
        ensureCapacityInternal(newCount)
        if (added != removed) {
            moveTail(effectiveEnd, startIndex + added)
        }
        __kk_string_copy_into_chararray(value, 0, added, buffer, startIndex)
        count = newCount
        return this
    }

    /** Grows the buffer to hold [added] more chars and shifts `[index, count)` right. */
    private fun openGap(index: Int, added: Int) {
        if (added <= 0) return
        ensureCapacityInternal(count + added)
        moveTail(index, index + added)
        count += added
    }

    /**
     * Moves `buffer[from, count)` so it starts at [to]. Callers update
     * [count] afterwards and guarantee the capacity for the moved tail.
     */
    private fun moveTail(from: Int, to: Int) {
        val moved = count - from
        if (moved <= 0 || from == to) return
        __kk_chararray_copy_range(buffer, from, buffer, to, moved)
    }

    private fun ensureCapacityInternal(minimumCapacity: Int) {
        val capacity = buffer.size
        if (minimumCapacity <= capacity) return
        // `2 * capacity + 2`, saturated at Int.MAX_VALUE on overflow.
        val grown = if (capacity > (Int.MAX_VALUE - 2) / 2) Int.MAX_VALUE else capacity * 2 + 2
        buffer = copyBuffer(if (grown > minimumCapacity) grown else minimumCapacity)
    }

    /** A new buffer of [newCapacity] holding the current `[0, count)` units. */
    private fun copyBuffer(newCapacity: Int): CharArray {
        val replacement = CharArray(newCapacity)
        __kk_chararray_copy_range(buffer, 0, replacement, 0, if (count < newCapacity) count else newCapacity)
        return replacement
    }

    private fun regionMatchesAt(index: Int, needle: String): Boolean {
        var offset = 0
        val needleLength = needle.length
        while (offset < needleLength) {
            if (buffer[index + offset] != needle[offset]) return false
            offset++
        }
        return true
    }

    private fun copyToString(startIndex: Int, endIndex: Int): String {
        if (startIndex == endIndex) return ""
        return __kk_chararray_range_to_string(buffer, startIndex, endIndex)
    }

    private fun checkInsertIndex(index: Int) {
        val currentLength = count
        if (index < 0 || index > currentLength) {
            throw java.lang.StringIndexOutOfBoundsException(
                "Range [$index, $currentLength) out of bounds for length $currentLength"
            )
        }
    }

    private fun checkElementIndex(index: Int) {
        val currentLength = count
        if (index < 0 || index >= currentLength) {
            throw java.lang.StringIndexOutOfBoundsException("Index $index out of bounds for length $currentLength")
        }
    }
}

// Bulk CharArray <-> String primitives (Sources/Runtime/RuntimeCharArrayBulk.swift).
// Callers validate every range before calling.
@KsSymbolName("__kk_chararray_range_to_string")
private external fun __kk_chararray_range_to_string(chars: CharArray, startIndex: Int, endIndex: Int): String

@KsSymbolName("__kk_string_copy_into_chararray")
private external fun __kk_string_copy_into_chararray(
    value: String,
    startIndex: Int,
    endIndex: Int,
    destination: CharArray,
    destinationOffset: Int
): Unit

@KsSymbolName("__kk_chararray_copy_range")
private external fun __kk_chararray_copy_range(
    source: CharArray,
    sourceOffset: Int,
    destination: CharArray,
    destinationOffset: Int,
    length: Int
): Unit

public fun buildString(builderAction: StringBuilder.() -> Unit): String {
    val builder = StringBuilder()
    builder.builderAction()
    return builder.toString()
}

public fun buildString(capacity: Int, builderAction: StringBuilder.() -> Unit): String {
    val builder = StringBuilder(capacity)
    builder.builderAction()
    return builder.toString()
}

public fun buildStringBuilder(builderAction: StringBuilder.() -> Unit): StringBuilder {
    val builder = StringBuilder()
    builder.builderAction()
    return builder
}

public fun buildStringBuilder(capacity: Int, builderAction: StringBuilder.() -> Unit): StringBuilder {
    val builder = StringBuilder(capacity)
    builder.builderAction()
    return builder
}
