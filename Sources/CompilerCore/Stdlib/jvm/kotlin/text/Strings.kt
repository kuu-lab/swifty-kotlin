package kotlin.text

import kotlin.contracts.contract
import kotlin.jvm.internal.__jvmEqualsIgnoreCase
import kotlin.jvm.internal.__jvmParseByte
import kotlin.jvm.internal.__jvmParseShort
import kotlin.jvm.internal.__jvmParseInt
import kotlin.jvm.internal.__jvmParseLong
import kotlin.jvm.internal.__jvmParseFloat
import kotlin.jvm.internal.__jvmParseDouble
import kotlin.jvm.internal.__jvmSubstring
import kotlin.jvm.internal.__jvmRootLocale
import kotlin.jvm.internal.__jvmUppercase
import kotlin.jvm.internal.__jvmLowercase
import kotlin.jvm.internal.__jvmStringFormat
import kotlin.jvm.internal.__jvmStringFormatLocale
import kotlin.jvm.internal.__jvmIsLowerChar
import kotlin.jvm.internal.__jvmTitleChar
import kotlin.jvm.internal.__jvmIndexOf
import kotlin.jvm.internal.__jvmLastIndexOf
import kotlin.jvm.internal.__jvmStringRegionMatches
import kotlin.jvm.internal.__jvmUpperChar
import kotlin.jvm.internal.__jvmLowerChar
import kotlin.jvm.internal.__jvmEqualsIgnoreCase
import kotlin.jvm.internal.__jvmUtf8String
import kotlin.jvm.internal.__jvmUtf8Bytes
import kotlin.jvm.internal.__jvmMalformedInputException
import kotlin.OverloadResolutionByLambdaReturnType
import kotlin.experimental.ExperimentalTypeInference
import kotlin.jvm.JvmName
import kotlin.sequences.Sequence

public fun String.format(vararg args: Any?): String = __jvmStringFormat(this, args)
public fun String.format(locale: java.util.Locale?, vararg args: Any?): String =
    __jvmStringFormatLocale(locale, this, args)

public val CharSequence.indices: IntRange get() = 0..this.length - 1

public fun CharSequence.lineSequence(): Sequence<String> {
    val source = this
    return object: Sequence<String> {
        override fun iterator(): Iterator<String> = object: Iterator<String> {
            private var startIndex = 0
            private var state = -1
            private var nextLine: String? = null
            private var nextStartIndex = -1

            private fun calculateNext() {
                var endIndex = startIndex
                var separator: Char? = null
                while (endIndex < source.length) {
                    val character = source[endIndex]
                    if (character == '\n' || character == '\r') {
                        separator = character
                        break
                    }
                    endIndex++
                }
                nextLine = source.subSequence(startIndex, endIndex).toString()
                nextStartIndex = when {
                    endIndex == source.length -> -1
                    separator == '\r' && endIndex + 1 < source.length && source[endIndex + 1] == '\n' -> endIndex + 2
                    else -> endIndex + 1
                }
                state = 1
            }

            override fun hasNext(): Boolean {
                if (state < 0) calculateNext()
                return state == 1
            }

            override fun next(): String {
                if (!hasNext()) throw NoSuchElementException()
                val result = nextLine!!
                startIndex = nextStartIndex
                state = if (startIndex < 0) 0 else -1
                nextLine = null
                return result
            }
        }
    }
}

public fun String.isEmpty(): Boolean = this.length == 0
public fun String.isNotEmpty(): Boolean = this.length != 0
public fun CharSequence.isEmpty(): Boolean = this.length == 0
public fun CharSequence.isNotEmpty(): Boolean = this.length != 0
public fun CharSequence.isBlank(): Boolean {
    var index = 0
    while (index < this.length) {
        if (!this[index].isWhitespace()) return false
        index++
    }
    return true
}
public fun CharSequence.isNotBlank(): Boolean = !this.isBlank()
public fun String?.orEmpty(): String = if (this == null) "" else this
public fun String?.isNullOrEmpty(): Boolean {
    contract { returns(false) implies (this@isNullOrEmpty != null) }
    return this == null || this.length == 0
}
public fun String?.isNullOrBlank(): Boolean {
    contract { returns(false) implies (this@isNullOrBlank != null) }
    return this == null || this.isBlank()
}
public fun CharSequence.first(): Char {
    if (this.length == 0) throw NoSuchElementException("Char sequence is empty.")
    return this[0]
}
public fun CharSequence.last(): Char {
    if (this.length == 0) throw NoSuchElementException("Char sequence is empty.")
    return this[this.length - 1]
}
public fun CharSequence.firstOrNull(): Char? = if (this.length == 0) null else this[0]
public fun CharSequence.lastOrNull(): Char? = if (this.length == 0) null else this[this.length - 1]

private fun checkCount(n: Int) {
    if (n < 0) throw IllegalArgumentException("Requested character count $n is less than zero.")
}
public fun String.take(n: Int): String {
    checkCount(n)
    return __jvmSubstring(this, 0, if (n < this.length) n else this.length)
}
public fun String.takeLast(n: Int): String {
    checkCount(n)
    return __jvmSubstring(this, if (n < this.length) this.length - n else 0, this.length)
}
public fun String.drop(n: Int): String {
    checkCount(n)
    return __jvmSubstring(this, if (n < this.length) n else this.length, this.length)
}
public fun String.dropLast(n: Int): String {
    checkCount(n)
    return __jvmSubstring(this, 0, if (n < this.length) this.length - n else 0)
}
public fun String.slice(indices: IntRange): String {
    if (indices.isEmpty()) return ""
    return __jvmSubstring(this, indices.start, indices.endInclusive + 1)
}
public fun String.substring(range: IntRange): String = __jvmSubstring(this, range.start, range.endInclusive + 1)
public fun CharSequence.slice(indices: Iterable<Int>): CharSequence {
    val result = StringBuilder()
    for (index in indices) {
        result.append(this[index])
    }
    return result.toString()
}
public fun String.padStart(length: Int, padChar: Char = ' '): String {
    if (length < 0) throw IllegalArgumentException("Desired length $length is less than zero.")
    if (length <= this.length) return this
    val result = StringBuilder()
    var n = this.length
    while (n < length) { result.append(padChar); n++ }
    result.append(this)
    return result.toString()
}
public fun String.padEnd(length: Int, padChar: Char = ' '): String {
    if (length < 0) throw IllegalArgumentException("Desired length $length is less than zero.")
    if (length <= this.length) return this
    val result = StringBuilder(this)
    var n = this.length
    while (n < length) { result.append(padChar); n++ }
    return result.toString()
}
public fun CharSequence.repeat(n: Int): String {
    if (n < 0) throw IllegalArgumentException("Count 'n' must be non-negative, but was $n.")
    val result = StringBuilder()
    var index = 0
    while (index < n) { result.append(this); index++ }
    return result.toString()
}
public fun String.uppercase(): String = __jvmUppercase(this, __jvmRootLocale())
public fun String.lowercase(): String = __jvmLowercase(this, __jvmRootLocale())
public fun String.toUpperCase(): String = __jvmUppercase(this, java.util.Locale.getDefault())
public fun String.toLowerCase(): String = __jvmLowercase(this, java.util.Locale.getDefault())
@Deprecated("Use replaceFirstChar instead.")
public fun String.capitalize(): String {
    if (this.length == 0) return this
    val first = this[0]
    if (!__jvmIsLowerChar(first)) return this
    val title = __jvmTitleChar(first)
    val upper = __jvmUpperChar(first)
    val capitalizedFirst = if (title != upper) title.toString() else first.toString().uppercase()
    return capitalizedFirst + __jvmSubstring(this, 1, this.length)
}

@Deprecated("Use replaceFirstChar instead.")
public fun String.decapitalize(): String {
    if (this.length == 0) return this
    return __jvmLowerChar(this[0]).toString() + __jvmSubstring(this, 1, this.length)
}

@SinceKotlin("1.5")
@OptIn(ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
@JvmName("replaceFirstCharWithChar")
public fun String.replaceFirstChar(transform: (Char) -> Char): String {
    if (this.length == 0) return this
    val result = StringBuilder()
    result.append(transform(this[0]))
    var index = 1
    while (index < this.length) {
        result.append(this[index])
        index++
    }
    return result.toString()
}

@SinceKotlin("1.5")
@OptIn(ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
@JvmName("replaceFirstCharWithCharSequence")
public fun String.replaceFirstChar(transform: (Char) -> CharSequence): String =
    if (isNotEmpty()) transform(this[0]).toString() + substring(1) else this

public fun String.reversed(): String {
    val builder = StringBuilder(this)
    return builder.reverse().toString()
}
public fun String?.toBoolean(): Boolean = this != null && __jvmEqualsIgnoreCase(this, "true")
public fun String.toBooleanStrict(): Boolean {
    if (this == "true") return true
    if (this == "false") return false
    throw IllegalArgumentException("The string doesn't represent a boolean value: $this")
}
public fun String.toBooleanStrictOrNull(): Boolean? = if (this == "true") true else if (this == "false") false else null

public fun String.toByte(radix: Int = 10): Byte = __jvmParseByte(this, checkRadix(radix))
public fun String.toByteOrNull(radix: Int = 10): Byte? {
    checkRadix(radix)
    try { return __jvmParseByte(this, checkRadix(radix)) } catch (error: NumberFormatException) { return null }
}

public fun String.toShort(radix: Int = 10): Short = __jvmParseShort(this, checkRadix(radix))
public fun String.toShortOrNull(radix: Int = 10): Short? {
    checkRadix(radix)
    try { return __jvmParseShort(this, checkRadix(radix)) } catch (error: NumberFormatException) { return null }
}

public fun String.toInt(radix: Int = 10): Int = __jvmParseInt(this, checkRadix(radix))
public fun String.toIntOrNull(radix: Int = 10): Int? {
    checkRadix(radix)
    try { return __jvmParseInt(this, checkRadix(radix)) } catch (error: NumberFormatException) { return null }
}

public fun String.toLong(radix: Int = 10): Long = __jvmParseLong(this, checkRadix(radix))
public fun String.toLongOrNull(radix: Int = 10): Long? {
    checkRadix(radix)
    try { return __jvmParseLong(this, checkRadix(radix)) } catch (error: NumberFormatException) { return null }
}

public fun String.toFloat(): Float = __jvmParseFloat(this)
public fun String.toFloatOrNull(): Float? {
    try { return __jvmParseFloat(this) } catch (error: NumberFormatException) { return null }
}

public fun String.toDouble(): Double = __jvmParseDouble(this)
public fun String.toDoubleOrNull(): Double? {
    try { return __jvmParseDouble(this) } catch (error: NumberFormatException) { return null }
}


private fun charsEqual(a: Char, b: Char, ignoreCase: Boolean): Boolean {
    if (a == b) return true
    if (!ignoreCase) return false
    val upperA = __jvmUpperChar(a)
    val upperB = __jvmUpperChar(b)
    return upperA == upperB || __jvmLowerChar(upperA) == __jvmLowerChar(upperB)
}
private fun regionMatches(value: CharSequence, offset: Int, other: CharSequence, ignoreCase: Boolean): Boolean {
    if (offset < 0 || offset > value.length - other.length) return false
    var i = 0
    while (i < other.length) {
        if (!charsEqual(value[offset + i], other[i], ignoreCase)) return false
        i++
    }
    return true
}
public fun String.startsWith(prefix: String, ignoreCase: Boolean = false): Boolean = regionMatches(this, 0, prefix, ignoreCase)
public fun String.startsWith(prefix: String, startIndex: Int, ignoreCase: Boolean = false): Boolean = regionMatches(this, startIndex, prefix, ignoreCase)
public fun String.endsWith(suffix: String, ignoreCase: Boolean = false): Boolean = regionMatches(this, this.length - suffix.length, suffix, ignoreCase)
public fun CharSequence.startsWith(char: Char, ignoreCase: Boolean = false): Boolean = this.length > 0 && charsEqual(this[0], char, ignoreCase)
public fun CharSequence.endsWith(suffix: CharSequence, ignoreCase: Boolean = false): Boolean = regionMatches(this, length - suffix.length, suffix, ignoreCase)
public fun CharSequence.endsWith(char: Char, ignoreCase: Boolean = false): Boolean = this.length > 0 && charsEqual(this[this.length - 1], char, ignoreCase)

public infix fun CharSequence?.contentEquals(other: CharSequence?): Boolean = this.contentEquals(other, false)
public fun CharSequence?.contentEquals(other: CharSequence?, ignoreCase: Boolean): Boolean {
    val value = this
    if (value == null) return other == null
    if (other == null) return false
    val left: CharSequence = value
    val right: CharSequence = other
    if (left.length != right.length) return false
    if (ignoreCase && left is String && right is String) return __jvmEqualsIgnoreCase(left, right)
    return regionMatches(left, 0, right, ignoreCase)
}

public fun CharSequence.indexOf(string: String, startIndex: Int = 0, ignoreCase: Boolean = false): Int {
    if (!ignoreCase && this is String) return __jvmIndexOf(this, string, startIndex)
    var i = if (startIndex < 0) 0 else startIndex
    val end = this.length - string.length
    while (i <= end) {
        if (regionMatches(this, i, string, ignoreCase)) return i
        i++
    }
    return -1
}
public fun CharSequence.indexOf(char: Char, startIndex: Int = 0, ignoreCase: Boolean = false): Int {
    var i = if (startIndex < 0) 0 else startIndex
    while (i < this.length) {
        if (charsEqual(this[i], char, ignoreCase)) return i
        i++
    }
    return -1
}
public fun CharSequence.indexOfAny(chars: CharArray, startIndex: Int = 0, ignoreCase: Boolean = false): Int {
    var index = if (startIndex < 0) 0 else startIndex
    while (index < length) {
        val candidate = this[index]
        for (char in chars) {
            if (charsEqual(candidate, char, ignoreCase)) return index
        }
        index++
    }
    return -1
}
private fun textSearchForwardStart(startIndex: Int): Int = if (startIndex < 0) 0 else startIndex
private fun textSearchBackwardStart(startIndex: Int, size: Int): Int =
    if (startIndex < size - 1) startIndex else size - 1
private fun textSearchCharsMatchAt(value: CharSequence, pos: Int, chars: CharArray, ignoreCase: Boolean): Boolean {
    if (pos < 0 || pos >= value.length) return false
    var i = 0
    while (i < chars.size) {
        if (charsEqual(value[pos], chars[i], ignoreCase)) return true
        i++
    }
    return false
}
private fun textSearchStringMatchesAt(value: CharSequence, pos: Int, string: String, ignoreCase: Boolean): Boolean {
    if (value is String) return __jvmStringRegionMatches(value, ignoreCase, pos, string, 0, string.length)
    return regionMatches(value, pos, string, ignoreCase)
}
private fun textSearchStringsMatchAt(value: CharSequence, pos: Int, strings: List<String>, ignoreCase: Boolean): Int {
    var i = 0
    while (i < strings.size) {
        if (textSearchStringMatchesAt(value, pos, strings[i], ignoreCase)) return i
        i++
    }
    return -1
}
public fun CharSequence.indexOfAny(strings: Collection<String>, startIndex: Int = 0, ignoreCase: Boolean = false): Int {
    val needles = strings.toList()
    if (needles.size == 1 && !ignoreCase && this is String) return indexOf(needles[0], startIndex)
    var index = textSearchForwardStart(startIndex)
    while (index <= length) {
        if (textSearchStringsMatchAt(this, index, needles, ignoreCase) >= 0) return index
        index++
    }
    return -1
}
public fun CharSequence.lastIndexOf(string: String, startIndex: Int = this.length - 1, ignoreCase: Boolean = false): Int {
    if (!ignoreCase && this is String) return __jvmLastIndexOf(this, string, startIndex)
    var i = if (startIndex < this.length) startIndex else this.length - 1
    while (i >= 0) {
        if (regionMatches(this, i, string, ignoreCase)) return i
        i--
    }
    return -1
}
public fun CharSequence.lastIndexOf(char: Char, startIndex: Int = this.length - 1, ignoreCase: Boolean = false): Int {
    var i = if (startIndex < this.length) startIndex else this.length - 1
    while (i >= 0) {
        if (charsEqual(this[i], char, ignoreCase)) return i
        i--
    }
    return -1
}
public fun CharSequence.lastIndexOfAny(chars: CharArray, startIndex: Int = this.length - 1, ignoreCase: Boolean = false): Int {
    var index = textSearchBackwardStart(startIndex, length)
    while (index >= 0) {
        if (textSearchCharsMatchAt(this, index, chars, ignoreCase)) return index
        index--
    }
    return -1
}
public fun CharSequence.lastIndexOfAny(strings: Collection<String>, startIndex: Int = this.length - 1, ignoreCase: Boolean = false): Int {
    val needles = strings.toList()
    if (needles.size == 1 && !ignoreCase && this is String) return lastIndexOf(needles[0], startIndex)
    var index = textSearchBackwardStart(startIndex, length)
    while (index >= 0) {
        if (textSearchStringsMatchAt(this, index, needles, ignoreCase) >= 0) return index
        index--
    }
    return -1
}
public fun CharSequence.findAnyOf(strings: Collection<String>, startIndex: Int = 0, ignoreCase: Boolean = false): Pair<Int, String>? {
    val needles = strings.toList()
    if (needles.size == 1 && !ignoreCase && this is String) {
        val index = indexOf(needles[0], startIndex)
        return if (index < 0) null else Pair(index, needles[0])
    }
    var index = textSearchForwardStart(startIndex)
    while (index <= length) {
        val matchIndex = textSearchStringsMatchAt(this, index, needles, ignoreCase)
        if (matchIndex >= 0) return Pair(index, needles[matchIndex])
        index++
    }
    return null
}
public fun CharSequence.findLastAnyOf(strings: Collection<String>, startIndex: Int = this.length - 1, ignoreCase: Boolean = false): Pair<Int, String>? {
    val needles = strings.toList()
    if (needles.size == 1 && !ignoreCase && this is String) {
        val index = lastIndexOf(needles[0], startIndex)
        return if (index < 0) null else Pair(index, needles[0])
    }
    var index = textSearchBackwardStart(startIndex, length)
    while (index >= 0) {
        val matchIndex = textSearchStringsMatchAt(this, index, needles, ignoreCase)
        if (matchIndex >= 0) return Pair(index, needles[matchIndex])
        index--
    }
    return null
}
public operator fun CharSequence.contains(other: CharSequence): Boolean = contains(other, ignoreCase = false)
public fun CharSequence.contains(other: CharSequence, ignoreCase: Boolean = false): Boolean {
    var index = 0
    val end = this.length - other.length
    while (index <= end) {
        if (regionMatches(this, index, other, ignoreCase)) return true
        index++
    }
    return false
}
public operator fun CharSequence.contains(char: Char): Boolean = contains(char, ignoreCase = false)
public fun CharSequence.contains(char: Char, ignoreCase: Boolean = false): Boolean = this.indexOf(char, 0, ignoreCase) >= 0
public fun String.removePrefix(prefix: CharSequence): String = if (regionMatches(this, 0, prefix, false)) __jvmSubstring(this, prefix.length, this.length) else this
public fun String.removeSuffix(suffix: CharSequence): String = if (regionMatches(this, this.length - suffix.length, suffix, false)) __jvmSubstring(this, 0, this.length - suffix.length) else this
public fun String.removeSurrounding(prefix: CharSequence, suffix: CharSequence): String {
    if (this.length >= prefix.length + suffix.length && regionMatches(this, 0, prefix, false) && regionMatches(this, this.length - suffix.length, suffix, false)) return __jvmSubstring(this, prefix.length, this.length - suffix.length)
    return this
}
public fun String.removeSurrounding(delimiter: CharSequence): String = this.removeSurrounding(delimiter, delimiter)

public fun CharSequence.trim(): CharSequence {
    var start = 0
    var end = this.length
    while (start < end && this[start].isWhitespace()) start++
    while (end > start && this[end - 1].isWhitespace()) end--
    return this.subSequence(start, end)
}
public fun CharSequence.trimStart(): CharSequence {
    var start = 0
    while (start < this.length && this[start].isWhitespace()) start++
    return this.subSequence(start, this.length)
}
public fun CharSequence.trimEnd(): CharSequence {
    var end = this.length
    while (end > 0 && this[end - 1].isWhitespace()) end--
    return this.subSequence(0, end)
}
private fun containsChar(chars: CharArray, char: Char): Boolean {
    for (candidate in chars) if (candidate == char) return true
    return false
}
public fun String.trim(vararg chars: Char): String {
    var start = 0
    var end = this.length
    while (start < end && containsChar(chars, this[start])) start++
    while (end > start && containsChar(chars, this[end - 1])) end--
    return __jvmSubstring(this, start, end)
}
public fun String.trimStart(vararg chars: Char): String {
    var start = 0
    while (start < this.length && containsChar(chars, this[start])) start++
    return __jvmSubstring(this, start, this.length)
}
public fun String.trimEnd(vararg chars: Char): String {
    var end = this.length
    while (end > 0 && containsChar(chars, this[end - 1])) end--
    return __jvmSubstring(this, 0, end)
}

public fun String.substringBefore(delimiter: String, missingDelimiterValue: String = this): String {
    val index = this.indexOf(delimiter)
    return if (index < 0) missingDelimiterValue else __jvmSubstring(this, 0, index)
}

public fun String.substringBefore(delimiter: Char, missingDelimiterValue: String = this): String {
    val index = this.indexOf(delimiter)
    return if (index < 0) missingDelimiterValue else __jvmSubstring(this, 0, index)
}

public fun String.substringAfter(delimiter: String, missingDelimiterValue: String = this): String {
    val index = this.indexOf(delimiter)
    return if (index < 0) missingDelimiterValue else __jvmSubstring(this, index + delimiter.length, this.length)
}

public fun String.substringAfter(delimiter: Char, missingDelimiterValue: String = this): String {
    val index = this.indexOf(delimiter)
    return if (index < 0) missingDelimiterValue else __jvmSubstring(this, index + 1, this.length)
}

public fun String.substringBeforeLast(delimiter: String, missingDelimiterValue: String = this): String {
    val index = this.lastIndexOf(delimiter)
    return if (index < 0) missingDelimiterValue else __jvmSubstring(this, 0, index)
}

public fun String.substringBeforeLast(delimiter: Char, missingDelimiterValue: String = this): String {
    val index = this.lastIndexOf(delimiter)
    return if (index < 0) missingDelimiterValue else __jvmSubstring(this, 0, index)
}

public fun String.substringAfterLast(delimiter: String, missingDelimiterValue: String = this): String {
    val index = this.lastIndexOf(delimiter)
    return if (index < 0) missingDelimiterValue else __jvmSubstring(this, index + delimiter.length, this.length)
}

public fun String.substringAfterLast(delimiter: Char, missingDelimiterValue: String = this): String {
    val index = this.lastIndexOf(delimiter)
    return if (index < 0) missingDelimiterValue else __jvmSubstring(this, index + 1, this.length)
}

public fun String.replaceBefore(delimiter: String, replacement: String, missingDelimiterValue: String = this): String {
    val index = this.indexOf(delimiter)
    return if (index < 0) missingDelimiterValue else replacement + __jvmSubstring(this, index, this.length)
}

public fun String.replaceBefore(delimiter: Char, replacement: String, missingDelimiterValue: String = this): String {
    val index = this.indexOf(delimiter)
    return if (index < 0) missingDelimiterValue else replacement + __jvmSubstring(this, index, this.length)
}

public fun String.replaceAfter(delimiter: String, replacement: String, missingDelimiterValue: String = this): String {
    val index = this.indexOf(delimiter)
    return if (index < 0) missingDelimiterValue else __jvmSubstring(this, 0, index + delimiter.length) + replacement
}

public fun String.replaceAfter(delimiter: Char, replacement: String, missingDelimiterValue: String = this): String {
    val index = this.indexOf(delimiter)
    return if (index < 0) missingDelimiterValue else __jvmSubstring(this, 0, index + 1) + replacement
}

public fun String.replaceBeforeLast(delimiter: String, replacement: String, missingDelimiterValue: String = this): String {
    val index = this.lastIndexOf(delimiter)
    return if (index < 0) missingDelimiterValue else replacement + __jvmSubstring(this, index, this.length)
}

public fun String.replaceBeforeLast(delimiter: Char, replacement: String, missingDelimiterValue: String = this): String {
    val index = this.lastIndexOf(delimiter)
    return if (index < 0) missingDelimiterValue else replacement + __jvmSubstring(this, index, this.length)
}

public fun String.replaceAfterLast(delimiter: String, replacement: String, missingDelimiterValue: String = this): String {
    val index = this.lastIndexOf(delimiter)
    return if (index < 0) missingDelimiterValue else __jvmSubstring(this, 0, index + delimiter.length) + replacement
}

public fun String.replaceAfterLast(delimiter: Char, replacement: String, missingDelimiterValue: String = this): String {
    val index = this.lastIndexOf(delimiter)
    return if (index < 0) missingDelimiterValue else __jvmSubstring(this, 0, index + 1) + replacement
}

public fun String.replace(oldValue: String, newValue: String, ignoreCase: Boolean = false): String {
    var found = this.indexOf(oldValue, 0, ignoreCase)
    if (found < 0) return this
    val result = StringBuilder()
    var start = 0
    val advance = if (oldValue.length == 0) 1 else oldValue.length
    while (found >= 0) {
        result.append(__jvmSubstring(this, start, found)); result.append(newValue)
        start = found + oldValue.length
        if (found > this.length - advance) break
        found = this.indexOf(oldValue, found + advance, ignoreCase)
    }
    result.append(__jvmSubstring(this, start, this.length))
    return result.toString()
}
public fun String.replaceFirst(oldValue: String, newValue: String, ignoreCase: Boolean = false): String {
    val found = this.indexOf(oldValue, 0, ignoreCase)
    if (found < 0) return this
    return __jvmSubstring(this, 0, found) + newValue + __jvmSubstring(this, found + oldValue.length, this.length)
}
public fun String.replace(oldChar: Char, newChar: Char, ignoreCase: Boolean = false): String {
    val result = StringBuilder()
    var index = 0
    while (index < this.length) {
        val char = this[index]
        result.append(if (charsEqual(char, oldChar, ignoreCase)) newChar else char)
        index++
    }
    return result.toString()
}
public fun String.replaceFirst(oldChar: Char, newChar: Char, ignoreCase: Boolean = false): String {
    val found = this.indexOf(oldChar, 0, ignoreCase)
    if (found < 0) return this
    return __jvmSubstring(this, 0, found) + newChar + __jvmSubstring(this, found + 1, this.length)
}
public fun String.compareTo(other: String, ignoreCase: Boolean = false): Int {
    val limit = if (this.length < other.length) this.length else other.length
    var index = 0
    while (index < limit) {
        var a = this[index]
        var b = other[index]
        if (a != b) {
            if (ignoreCase) {
                a = __jvmLowerChar(__jvmUpperChar(a))
                b = __jvmLowerChar(__jvmUpperChar(b))
            }
            if (a != b) return a.code - b.code
        }
        index++
    }
    return this.length - other.length
}

public fun String.trim(): String = (this as CharSequence).trim().toString()
public fun String.trimStart(): String = (this as CharSequence).trimStart().toString()
public fun String.trimEnd(): String = (this as CharSequence).trimEnd().toString()

public fun ByteArray.decodeToString(): String = __jvmUtf8String(this, "UTF-8")
public fun String.encodeToByteArray(): ByteArray = __jvmUtf8Bytes(this, "UTF-8")
public fun String.encodeToByteArray(startIndex: Int = 0, endIndex: Int = this.length, throwOnInvalidSequence: Boolean = false): ByteArray {
    if (startIndex < 0 || endIndex > length) throw IndexOutOfBoundsException("startIndex: $startIndex, endIndex: $endIndex, size: $length")
    if (startIndex > endIndex) throw IllegalArgumentException("startIndex: $startIndex > endIndex: $endIndex")
    if (throwOnInvalidSequence) {
        var index = startIndex
        while (index < endIndex) {
            val code = this[index].code
            if (code in 0xD800..0xDBFF && index + 1 < endIndex && this[index + 1].code in 0xDC00..0xDFFF) {
                index += 2
                continue
            }
            if (code in 0xD800..0xDFFF) throw __jvmMalformedInputException(1)
            index++
        }
    }
    return __jvmUtf8Bytes(substring(startIndex, endIndex), "UTF-8")
}

// Match the inline consumer declarations in declarations/TrimPredicates.kt.
public inline fun CharSequence.trim(predicate: (Char) -> Boolean): CharSequence {
    var startIndex = 0
    var endIndex = length - 1
    var startFound = false
    while (startIndex <= endIndex) {
        val index = if (!startFound) startIndex else endIndex
        val match = predicate(this[index])
        if (!startFound) {
            if (!match) startFound = true else startIndex += 1
        } else {
            if (!match) break else endIndex -= 1
        }
    }
    return this.subSequence(startIndex, endIndex + 1)
}

public inline fun CharSequence.trimStart(predicate: (Char) -> Boolean): CharSequence {
    val endIndex = length
    var index = 0
    while (index < endIndex) {
        if (!predicate(this[index])) return this.subSequence(index, length)
        index += 1
    }
    return ""
}

public inline fun CharSequence.trimEnd(predicate: (Char) -> Boolean): CharSequence {
    var index = length - 1
    while (index >= 0) {
        if (!predicate(this[index])) return this.subSequence(0, index + 1)
        index -= 1
    }
    return ""
}

public inline fun String.trim(predicate: (Char) -> Boolean): String =
    (this as CharSequence).trim(predicate).toString()

public inline fun String.trimStart(predicate: (Char) -> Boolean): String =
    (this as CharSequence).trimStart(predicate).toString()

public inline fun String.trimEnd(predicate: (Char) -> Boolean): String =
    (this as CharSequence).trimEnd(predicate).toString()
