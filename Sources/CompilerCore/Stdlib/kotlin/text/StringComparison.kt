package kotlin.text

import kotlin.comparisons.minOf as comparisonMinOf
import kotlin.internal.KsSymbolName

// STDLIB-192: keep the flat-string equality primitive behind a private
// source-level bridge. The public overload is bundled Kotlin and therefore no
// longer needs a synthetic Sema registration.
@KsSymbolName("__kk_string_equals_flat")
private external fun String.__kkStringEquals(other: String?): Boolean

public fun String.equals(other: String?): Boolean = __kkStringEquals(other)

// String comparison functions migrated from Swift Runtime
// MIGRATION-TEXT-009

public fun String.commonPrefixWith(other: String, ignoreCase: Boolean = false): String {
    val shortestLength = comparisonMinOf(this.length, other.length)
    var i = 0
    while (i < shortestLength) {
        if (!__kkCharsEqual(this[i], other[i], ignoreCase)) break
        i++
    }
    if (__kkHasSurrogatePairAt(this, i - 1) || __kkHasSurrogatePairAt(other, i - 1)) {
        i--
    }
    if (i == 0) return ""
    if (i == this.length) return this
    return this.substring(0, i)
}

public fun String.commonSuffixWith(other: String, ignoreCase: Boolean = false): String {
    val shortestLength = comparisonMinOf(this.length, other.length)
    var i = 0
    while (i < shortestLength) {
        if (!__kkCharsEqual(this[this.length - 1 - i], other[other.length - 1 - i], ignoreCase)) break
        i++
    }
    if (__kkHasSurrogatePairAt(this, this.length - i - 1) ||
        __kkHasSurrogatePairAt(other, other.length - i - 1)
    ) {
        i--
    }
    if (i == 0) return ""
    if (i == this.length) return this
    return this.substring(this.length - i)
}

public fun CharSequence.commonPrefixWith(other: CharSequence, ignoreCase: Boolean = false): String {
    val shortestLength = comparisonMinOf(this.length, other.length)
    var i = 0
    while (i < shortestLength && __kkCharsEqual(this[i], other[i], ignoreCase)) {
        i++
    }
    if (__kkHasSurrogatePairAt(this, i - 1) || __kkHasSurrogatePairAt(other, i - 1)) {
        i--
    }
    return subSequence(0, i).toString()
}

public fun CharSequence.commonSuffixWith(other: CharSequence, ignoreCase: Boolean = false): String {
    val thisLength = this.length
    val otherLength = other.length
    val shortestLength = comparisonMinOf(thisLength, otherLength)
    var i = 0
    while (i < shortestLength &&
        __kkCharsEqual(this[thisLength - i - 1], other[otherLength - i - 1], ignoreCase)
    ) {
        i++
    }
    if (__kkHasSurrogatePairAt(this, thisLength - i - 1) ||
        __kkHasSurrogatePairAt(other, otherLength - i - 1)
    ) {
        i--
    }
    return subSequence(thisLength - i, thisLength).toString()
}

private fun __kkHasSurrogatePairAt(value: CharSequence, index: Int): Boolean =
    index >= 0 && index < value.length - 1 &&
        value[index].isHighSurrogate() && value[index + 1].isLowSurrogate()

// String indexing and comparison use UTF-16 code units, matching Kotlin/JVM.
//
// Case folding follows the two-step rule of `String.compareToIgnoreCase` and
// `Char.equals(other, ignoreCase = true)`: compare the upper-cased characters
// first, then their lower-cased forms, so that alphabets whose case mapping is
// not a bijection still compare equal.

private fun __kkFoldedCharCompare(a: Char, b: Char): Int {
    if (a == b) return 0
    val upperA = a.uppercaseChar()
    val upperB = b.uppercaseChar()
    if (upperA == upperB) return 0
    val lowerA = upperA.lowercaseChar()
    val lowerB = upperB.lowercaseChar()
    if (lowerA == lowerB) return 0
    return lowerA.code - lowerB.code
}

internal fun __kkCharsEqual(a: Char, b: Char, ignoreCase: Boolean): Boolean =
    if (ignoreCase) __kkFoldedCharCompare(a, b) == 0 else a == b

// Shared scalar fold for complete surrogate pairs in String-only matching.
// The raw case mapping is one-to-one; preserve the original on -1.
internal fun __kkSupplementaryCodePoint(high: Char, low: Char): Int =
    0x10000 + ((high.code - 0xD800) shl 10) + (low.code - 0xDC00)

internal fun __kkFoldedCodePointCompare(a: Int, b: Int): Int {
    if (a == b) return 0
    val mappedUpperA = __charUppercaseCode(a)
    val mappedUpperB = __charUppercaseCode(b)
    val upperA = if (mappedUpperA < 0) a else mappedUpperA
    val upperB = if (mappedUpperB < 0) b else mappedUpperB
    if (upperA == upperB) return 0
    val mappedLowerA = __charLowercaseCode(upperA)
    val mappedLowerB = __charLowercaseCode(upperB)
    val lowerA = if (mappedLowerA < 0) upperA else mappedLowerA
    val lowerB = if (mappedLowerB < 0) upperB else mappedLowerB
    return lowerA - lowerB
}

// KUU-4050: upstream kotlin.text exposes the two-argument Char.equals overload
// as an extension; route it through the shared fold so it observes exactly the
// upper-then-lower rule documented above.
public fun Char.equals(other: Char, ignoreCase: Boolean = false): Boolean =
    __kkCharsEqual(this, other, ignoreCase)

internal fun __kkRegionMatches(
    self: List<Char>,
    thisOffset: Int,
    other: List<Char>,
    otherOffset: Int,
    length: Int,
    ignoreCase: Boolean
): Boolean {
    if (length < 0 || otherOffset < 0 || thisOffset < 0 ||
        thisOffset > self.size - length ||
        otherOffset > other.size - length
    ) {
        return false
    }
    var index = 0
    while (index < length) {
        if (!__kkCharsEqual(self[thisOffset + index], other[otherOffset + index], ignoreCase)) {
            return false
        }
        index++
    }
    return true
}

// KSP-1392: keep the CharSequence path on the interface's UTF-16 indexed
// operations. Converting through toString() would bypass custom receivers.
private fun __kkRegionMatches(
    self: CharSequence,
    thisOffset: Int,
    other: CharSequence,
    otherOffset: Int,
    length: Int,
    ignoreCase: Boolean
): Boolean {
    if (otherOffset < 0 || thisOffset < 0) return false
    val selfLength = self.length
    if (thisOffset > selfLength - length || otherOffset > other.length - length) return false

    // Only genuine String operands use the shared complete-pair matcher.
    // Both spans passed the existing bounds checks; custom indexing is unchanged.
    if (ignoreCase && length > 1 && self is String && other is String) {
        return __kkStringMatchesAt(self, selfLength, thisOffset, other, otherOffset, length, true)
    }

    var index = 0
    while (index < length) {
        if (!__kkCharsEqual(self[thisOffset + index], other[otherOffset + index], ignoreCase)) {
            return false
        }
        index++
    }
    return true
}

public fun CharSequence.regionMatches(
    thisOffset: Int,
    other: CharSequence,
    otherOffset: Int,
    length: Int,
    ignoreCase: Boolean = false
): Boolean = __kkRegionMatches(this, thisOffset, other, otherOffset, length, ignoreCase)

private fun __kkContentEquals(self: List<Char>, other: List<Char>, ignoreCase: Boolean): Boolean {
    if (self.size != other.size) return false
    var index = 0
    while (index < self.size) {
        val a = self[index]
        val b = other[index]
        if (!__kkCharsEqual(a, b, ignoreCase)) return false
        index++
    }
    return true
}

public fun String.compareTo(other: String, ignoreCase: Boolean): Int {
    val selfChars = this.toList()
    val otherChars = other.toList()
    val shared = comparisonMinOf(selfChars.size, otherChars.size)
    var index = 0
    while (index < shared) {
        val a = selfChars[index]
        val b = otherChars[index]
        if (a != b) {
            if (!ignoreCase) return a.code - b.code
            val difference = __kkFoldedCharCompare(a, b)
            if (difference != 0) return difference
        }
        index++
    }
    return selfChars.size - otherChars.size
}

public infix fun CharSequence?.contentEquals(other: CharSequence?): Boolean =
    this.contentEquals(other, ignoreCase = false)

public fun CharSequence?.contentEquals(other: CharSequence?, ignoreCase: Boolean): Boolean {
    val value = this
    if (value == null) return other == null
    if (other == null) return false
    if (value !is String && other !is String) {
        if (value === other) return true
        if (value.length != other.length) return false
        val endIndex = value.length
        var index = 0
        while (index < endIndex) {
            if (!__kkCharsEqual(value[index], other[index], ignoreCase)) return false
            index++
        }
        return true
    }
    return __kkContentEquals(value!!.toString().toList(), other!!.toString().toList(), ignoreCase)
}

// String.equals(ignoreCase=true) compares complete supplementary code
// points as well as BMP characters. Keep lone UTF-16 units on the existing
// Char path; custom CharSequence comparisons retain their indexed contract.
private fun __kkFoldedStringEquals(self: List<Char>, other: List<Char>): Boolean {
    val length = self.size
    if (length != other.size) return false
    var index = 0
    while (index < length) {
        val a = self[index]
        val b = other[index]
        if (index + 1 < length && a.isHighSurrogate() && b.isHighSurrogate()) {
            val lowA = self[index + 1]
            val lowB = other[index + 1]
            if (lowA.isLowSurrogate() && lowB.isLowSurrogate()) {
                val pointA = __kkSupplementaryCodePoint(a, lowA)
                val pointB = __kkSupplementaryCodePoint(b, lowB)
                if (__kkFoldedCodePointCompare(pointA, pointB) != 0) return false
                index += 2
                continue
            }
        }
        if (!__kkCharsEqual(a, b, true)) return false
        index++
    }
    return true
}

public fun String?.equals(other: String?, ignoreCase: Boolean): Boolean {
    val value = this
    if (value == null) return other == null
    if (other == null) return false
    if (!ignoreCase) return value == other
    return __kkFoldedStringEquals(value!!.toList(), other!!.toList())
}

public fun String.compareTo(other: String, locale: java.util.Locale): Int =
    this.__kk_string_compareTo_locale(other, locale)
