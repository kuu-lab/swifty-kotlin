package kotlin.text

import kotlin.internal.KsSymbolName

@KsSymbolName("__kk_string_search_flat")
private external fun String.__kkStringSearch(needle: String, startIndex: Int, backwards: Boolean): Int

// ignoreCase=false and ignoreCase=true diverge on kotlinc for one specific shape: an
// empty String needle combined with an out-of-range startIndex. ignoreCase=false mirrors
// the JVM native fast path (clamps startIndex into range and still reports a trivial
// match); ignoreCase=true mirrors the generic loop-based path (an out-of-range startIndex
// yields an empty scan range, so no match is reported). Verified against kotlinc 2.4.10;
// see Tests/SharedFixtures/Kotlin/string_lookup_ignorecase.kt and string_contains.kt.
//
// `lastIndexOf`'s upstream default startIndex is `lastIndex` (= length - 1). Rather than
// use it as a default-parameter expression (unreliable on a CharSequence-typed receiver;
// this compiler cannot resolve the omitted-argument overload when the default expression
// is a non-literal computed value such as Int.MIN_VALUE), the backward-search functions
// below split into a no-startIndex overload and an explicit-startIndex overload sharing a
// private impl, so the only default-parameter values needed anywhere in this file are
// plain literals (0, false).

private fun charEqualsAt(selfChars: CharSequence, size: Int, pos: Int, target: Char, ignoreCase: Boolean): Boolean {
    if (pos < 0 || pos >= size) return false
    return __kkCharsEqual(selfChars[pos], target, ignoreCase)
}

private fun charArrayMatchesAt(selfChars: CharSequence, size: Int, pos: Int, chars: CharArray, ignoreCase: Boolean): Boolean {
    if (pos < 0 || pos >= size) return false
    val selfChar = selfChars[pos]
    var i = 0
    while (i < chars.size) {
        if (__kkCharsEqual(selfChar, chars[i], ignoreCase)) return true
        i++
    }
    return false
}

// Callers of the shared indexed span comparison validate the second span.
internal fun __kkStringMatchesAt(
    selfChars: CharSequence,
    size: Int,
    pos: Int,
    needleChars: CharSequence,
    needleOffset: Int,
    needleLength: Int,
    ignoreCase: Boolean
): Boolean {
    if (pos < 0 || pos > size - needleLength) return false
    var offset = 0
    while (offset < needleLength) {
        val a = selfChars[pos + offset]
        val b = needleChars[needleOffset + offset]
        // Only the actual String folded path reaches this matcher. A pair
        // must fit within both candidate spans; lone units still use Char.
        if (ignoreCase && offset + 1 < needleLength && a.isHighSurrogate() && b.isHighSurrogate()) {
            val lowA = selfChars[pos + offset + 1]
            val lowB = needleChars[needleOffset + offset + 1]
            if (lowA.isLowSurrogate() && lowB.isLowSurrogate()) {
                val pointA = __kkSupplementaryCodePoint(a, lowA)
                val pointB = __kkSupplementaryCodePoint(b, lowB)
                if (__kkFoldedCodePointCompare(pointA, pointB) != 0) return false
                offset += 2
                continue
            }
        }
        if (!__kkCharsEqual(a, b, ignoreCase)) return false
        offset++
    }
    return true
}

// Returns the index of the first (in iteration order) of `needles` that matches at `pos`,
// or -1 if none does. Deliberately returns an Int rather than the matched String itself:
// `String?` comparisons against `null` are unreliable in this compiler when the string
// value is empty (KSWIFTK-INTERNAL-0002 — an empty String and `null` are indistinguishable
// under `==`/`!=`), which previously made empty-needle matches silently disappear here.
private fun stringCollectionMatchIndexAt(
    selfChars: List<Char>,
    pos: Int,
    needles: List<String>,
    ignoreCase: Boolean
): Int {
    var i = 0
    while (i < needles.size) {
        val needleChars = needles[i].toList()
        if (__kkRegionMatches(selfChars, pos, needleChars, 0, needleChars.size, ignoreCase)) return i
        i++
    }
    return -1
}

private fun indexOfStringIndexed(
    source: CharSequence,
    needle: String,
    startIndex: Int,
    ignoreCase: Boolean
): Int {
    val endIndex = source.length
    val lastPosition = endIndex.coerceAtMost(source.length)
    var position = startIndex.coerceAtLeast(0)
    if (position > lastPosition) return -1

    // Keep the immutable String needle on the existing UTF-16 normalization path.
    val needleChars = needle.toList()
    val needleLength = needleChars.size
    while (true) {
        if (position <= source.length - needleLength) {
            var offset = 0
            while (offset < needleLength) {
                if (!__kkCharsEqual(needleChars[offset], source[position + offset], ignoreCase)) break
                offset++
            }
            if (offset == needleLength) return position
        }
        if (position == lastPosition) return -1
        position++
    }
}

private fun forwardSearchStart(startIndex: Int, ignoreCase: Boolean, size: Int): Int {
    val lowerClamped = if (startIndex < 0) 0 else startIndex
    if (ignoreCase) return lowerClamped
    return if (lowerClamped > size) size else lowerClamped
}

private fun lastIndexOfStringIndexed(
    source: CharSequence,
    needle: String,
    startIndex: Int,
    ignoreCase: Boolean
): Int {
    var position = startIndex.coerceAtMost(source.length - 1)
    if (position < 0) return -1

    // Keep the immutable String needle on the existing UTF-16 normalization path.
    val needleChars = needle.toList()
    val needleLength = needleChars.size
    while (position >= 0) {
        if (position <= source.length - needleLength) {
            var offset = 0
            while (offset < needleLength) {
                if (!__kkCharsEqual(needleChars[offset], source[position + offset], ignoreCase)) break
                offset++
            }
            if (offset == needleLength) return position
        }
        position--
    }
    return -1
}

// `startIndex == null` means "use the default" (upstream `lastIndex`).
// Returns a negative value when the scan range is empty; callers must check.
private fun backwardSearchStart(startIndex: Int?, ignoreCase: Boolean, size: Int): Int {
    val resolved = startIndex ?: (size - 1)
    if (ignoreCase) {
        val upperBound = size - 1
        return if (resolved < upperBound) resolved else upperBound
    }
    if (resolved < 0) return -1
    return if (resolved < size) resolved else size
}

// Split into two overloads (rather than one function with a defaulted ignoreCase) because
// this compiler's `in`-operator resolution (ExprTypeChecker.inferContainsCallBinding) only
// recognizes `operator fun contains` candidates with exactly one formal parameter; it does
// not fill in defaulted trailing parameters the way normal call resolution does.
public operator fun CharSequence.contains(other: CharSequence): Boolean =
    contains(other, ignoreCase = false)

private fun charSequenceContains(
    self: CharSequence,
    other: CharSequence,
    ignoreCase: Boolean
): Boolean {
    val endIndex = self.length
    val currentLength = self.length
    val lastCandidate = if (endIndex < currentLength) endIndex else currentLength
    var pos = 0
    while (pos <= lastCandidate) {
        if (other.regionMatches(0, self, pos, other.length, ignoreCase)) return true
        if (pos == lastCandidate) break
        pos++
    }
    return false
}

public fun CharSequence.contains(other: CharSequence, ignoreCase: Boolean): Boolean =
    if (other is String) indexOf(other, 0, ignoreCase) >= 0
    else charSequenceContains(this, other, ignoreCase)

public operator fun CharSequence.contains(char: Char): Boolean =
    contains(char, ignoreCase = false)

public fun CharSequence.contains(char: Char, ignoreCase: Boolean): Boolean {
    // Preserve the existing String search implementation, including its
    // UTF-16 normalization, while custom receivers use indexed access.
    if (this is String) return indexOf(char, 0, ignoreCase) >= 0
    var index = 0
    val length = this.length
    while (index < length) {
        if (__kkCharsEqual(this[index], char, ignoreCase)) return true
        index++
    }
    return false
}

public fun CharSequence.indexOf(string: String, startIndex: Int = 0, ignoreCase: Boolean = false): Int {
    if (this !is String) return indexOfStringIndexed(this, string, startIndex, ignoreCase)
    if (!ignoreCase) return this.__kkStringSearch(string, startIndex, false)
    val selfChars: CharSequence = this
    val needleChars: CharSequence = string
    val size = selfChars.length
    val needleLength = needleChars.length
    var pos = forwardSearchStart(startIndex, ignoreCase, size)
    while (pos <= size) {
        if (__kkStringMatchesAt(selfChars, size, pos, needleChars, 0, needleLength, ignoreCase)) return pos
        pos++
    }
    return -1
}

public fun CharSequence.indexOf(char: Char, startIndex: Int = 0, ignoreCase: Boolean = false): Int {
    if (this !is String) return indexOfAnyIndexed(this, charArrayOf(char), startIndex, ignoreCase)
    val selfChars: CharSequence = this
    val size = selfChars.length
    var pos = forwardSearchStart(startIndex, ignoreCase, size)
    while (pos <= size) {
        if (charEqualsAt(selfChars, size, pos, char, ignoreCase)) return pos
        pos++
    }
    return -1
}

private fun lastIndexOfStringImpl(selfChars: CharSequence, needleChars: CharSequence, startIndex: Int?, ignoreCase: Boolean): Int {
    val size = selfChars.length
    val needleLength = needleChars.length
    var pos = backwardSearchStart(startIndex, ignoreCase, size)
    while (pos >= 0) {
        if (__kkStringMatchesAt(selfChars, size, pos, needleChars, 0, needleLength, ignoreCase)) return pos
        pos--
    }
    return -1
}

public fun CharSequence.lastIndexOf(string: String, ignoreCase: Boolean = false): Int {
    if (this !is String) {
        val startIndex = this.length - 1
        return lastIndexOfStringIndexed(this, string, startIndex, ignoreCase)
    }
    if (!ignoreCase) return this.__kkStringSearch(string, this.length - 1, true)
    return lastIndexOfStringImpl(this, string, null, ignoreCase)
}

public fun CharSequence.lastIndexOf(string: String, startIndex: Int, ignoreCase: Boolean = false): Int {
    if (this !is String) {
        return lastIndexOfStringIndexed(this, string, startIndex, ignoreCase)
    }
    if (!ignoreCase) return this.__kkStringSearch(string, startIndex, true)
    return lastIndexOfStringImpl(this, string, startIndex, ignoreCase)
}

private fun lastIndexOfCharImpl(selfChars: CharSequence, char: Char, startIndex: Int?, ignoreCase: Boolean): Int {
    val size = selfChars.length
    var pos = backwardSearchStart(startIndex, ignoreCase, size)
    while (pos >= 0) {
        if (charEqualsAt(selfChars, size, pos, char, ignoreCase)) return pos
        pos--
    }
    return -1
}

public fun CharSequence.lastIndexOf(char: Char, ignoreCase: Boolean = false): Int {
    if (this !is String) {
        val startIndex = this.length - 1
        return lastIndexOfAnyIndexed(this, charArrayOf(char), startIndex, ignoreCase)
    }
    return lastIndexOfCharImpl(this, char, null, ignoreCase)
}

public fun CharSequence.lastIndexOf(char: Char, startIndex: Int, ignoreCase: Boolean = false): Int {
    if (this !is String) {
        return lastIndexOfAnyIndexed(this, charArrayOf(char), startIndex, ignoreCase)
    }
    return lastIndexOfCharImpl(this, char, startIndex, ignoreCase)
}

public fun CharSequence.indexOfAny(chars: CharArray, startIndex: Int = 0, ignoreCase: Boolean = false): Int {
    if (this !is String) return indexOfAnyIndexed(this, chars, startIndex, ignoreCase)
    val selfChars: CharSequence = this
    val size = selfChars.length
    var pos = forwardSearchStart(startIndex, ignoreCase, size)
    while (pos <= size) {
        if (charArrayMatchesAt(selfChars, size, pos, chars, ignoreCase)) return pos
        pos++
    }
    return -1
}

private fun __kkCharsOf(source: CharSequence): List<Char> =
    if (source is String) source.toList() else List(source.length) { source[it] }

public fun CharSequence.indexOfAny(strings: Collection<String>, startIndex: Int = 0, ignoreCase: Boolean = false): Int {
    val selfChars = __kkCharsOf(this)
    val needlesList = strings.toList()
    var pos = forwardSearchStart(startIndex, ignoreCase, selfChars.size)
    while (pos <= selfChars.size) {
        if (stringCollectionMatchIndexAt(selfChars, pos, needlesList, ignoreCase) >= 0) return pos
        pos++
    }
    return -1
}

private fun indexOfAnyIndexed(
    source: CharSequence,
    chars: CharArray,
    startIndex: Int,
    ignoreCase: Boolean
): Int {
    val end = source.length
    var index = startIndex.coerceAtLeast(0)
    while (index < end) {
        val charAtIndex = source[index]
        var needleIndex = 0
        while (needleIndex < chars.size) {
            if (__kkCharsEqual(chars[needleIndex], charAtIndex, ignoreCase)) return index
            needleIndex++
        }
        index++
    }
    return -1
}

private fun lastIndexOfAnyCharsImpl(selfChars: CharSequence, chars: CharArray, startIndex: Int?, ignoreCase: Boolean): Int {
    val size = selfChars.length
    var pos = backwardSearchStart(startIndex, ignoreCase, size)
    while (pos >= 0) {
        if (charArrayMatchesAt(selfChars, size, pos, chars, ignoreCase)) return pos
        pos--
    }
    return -1
}

public fun CharSequence.lastIndexOfAny(chars: CharArray, ignoreCase: Boolean = false): Int {
    if (this !is String) {
        val startIndex = this.length - 1
        return lastIndexOfAnyIndexed(this, chars, startIndex, ignoreCase)
    }
    return lastIndexOfAnyCharsImpl(this, chars, null, ignoreCase)
}

public fun CharSequence.lastIndexOfAny(chars: CharArray, startIndex: Int, ignoreCase: Boolean = false): Int {
    if (this !is String) {
        return lastIndexOfAnyIndexed(this, chars, startIndex, ignoreCase)
    }
    return lastIndexOfAnyCharsImpl(this, chars, startIndex, ignoreCase)
}

private fun lastIndexOfAnyIndexed(
    source: CharSequence,
    chars: CharArray,
    startIndex: Int,
    ignoreCase: Boolean
): Int {
    var index = startIndex.coerceAtMost(source.length - 1)
    while (index >= 0) {
        val charAtIndex = source[index]
        var needleIndex = 0
        while (needleIndex < chars.size) {
            if (__kkCharsEqual(chars[needleIndex], charAtIndex, ignoreCase)) return index
            needleIndex++
        }
        index--
    }
    return -1
}

private fun lastIndexOfAnyStringsImpl(
    selfChars: List<Char>,
    strings: Collection<String>,
    startIndex: Int?,
    ignoreCase: Boolean
): Int {
    val needlesList = strings.toList()
    var pos = backwardSearchStart(startIndex, ignoreCase, selfChars.size)
    while (pos >= 0) {
        if (stringCollectionMatchIndexAt(selfChars, pos, needlesList, ignoreCase) >= 0) return pos
        pos--
    }
    return -1
}

public fun CharSequence.lastIndexOfAny(strings: Collection<String>, ignoreCase: Boolean = false): Int =
    lastIndexOfAnyStringsImpl(__kkCharsOf(this), strings, null, ignoreCase)

public fun CharSequence.lastIndexOfAny(strings: Collection<String>, startIndex: Int, ignoreCase: Boolean = false): Int =
    lastIndexOfAnyStringsImpl(__kkCharsOf(this), strings, startIndex, ignoreCase)

public fun CharSequence.findAnyOf(
    strings: Collection<String>,
    startIndex: Int = 0,
    ignoreCase: Boolean = false
): Pair<Int, String>? {
    val selfChars = __kkCharsOf(this)
    val needlesList = strings.toList()
    var pos = forwardSearchStart(startIndex, ignoreCase, selfChars.size)
    while (pos <= selfChars.size) {
        val idx = stringCollectionMatchIndexAt(selfChars, pos, needlesList, ignoreCase)
        if (idx >= 0) return Pair(pos, needlesList[idx])
        pos++
    }
    return null
}

private fun findLastAnyOfImpl(
    selfChars: List<Char>,
    strings: Collection<String>,
    startIndex: Int?,
    ignoreCase: Boolean
): Pair<Int, String>? {
    val needlesList = strings.toList()
    var pos = backwardSearchStart(startIndex, ignoreCase, selfChars.size)
    while (pos >= 0) {
        val idx = stringCollectionMatchIndexAt(selfChars, pos, needlesList, ignoreCase)
        if (idx >= 0) return Pair(pos, needlesList[idx])
        pos--
    }
    return null
}

public fun CharSequence.findLastAnyOf(strings: Collection<String>, ignoreCase: Boolean = false): Pair<Int, String>? =
    findLastAnyOfImpl(__kkCharsOf(this), strings, null, ignoreCase)

public fun CharSequence.findLastAnyOf(strings: Collection<String>, startIndex: Int, ignoreCase: Boolean = false): Pair<Int, String>? =
    findLastAnyOfImpl(__kkCharsOf(this), strings, startIndex, ignoreCase)

public inline fun CharSequence.indexOfFirst(predicate: (Char) -> Boolean): Int {
    val size = this.length
    var i = 0
    while (i < size) {
        if (predicate(this[i])) return i
        i++
    }
    return -1
}

public inline fun CharSequence.indexOfLast(predicate: (Char) -> Boolean): Int {
    var i = this.length
    while (i > 0) {
        i--
        if (predicate(this[i])) return i
    }
    return -1
}
