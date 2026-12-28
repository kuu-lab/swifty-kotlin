package kotlin.text

// Character traversal goes through toString().toList() (see StringSearchReplace.kt /
// StringPrefixSuffix.kt): the flat String aggregate's length/get(i) are unreliable for
// non-ASCII input on a CharSequence-typed String receiver. Keep that normalization
// for String while indexed custom-receiver forward character searches use their own get.
//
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

private fun charEqualsAt(selfChars: List<Char>, pos: Int, target: Char, ignoreCase: Boolean): Boolean {
    if (pos < 0 || pos >= selfChars.size) return false
    return __kkCharsEqual(selfChars[pos], target, ignoreCase)
}

private fun charArrayMatchesAt(selfChars: List<Char>, pos: Int, chars: CharArray, ignoreCase: Boolean): Boolean {
    if (pos < 0 || pos >= selfChars.size) return false
    var i = 0
    while (i < chars.size) {
        if (__kkCharsEqual(selfChars[pos], chars[i], ignoreCase)) return true
        i++
    }
    return false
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
    // String's flat representation does not expose reliable Kotlin character
    // indices for non-ASCII input. Keep String on the normalized list path,
    // while custom CharSequence implementations are read through length/get.
    if (self !is String && other !is String) {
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
    val selfChars = if (self is String) self.toString().toList() else null
    val otherChars = if (other is String) other.toString().toList() else null
    val selfLength = selfChars?.size ?: self.length
    val otherLength = otherChars?.size ?: other.length
    if (otherLength == 0) return true
    if (otherLength > selfLength) return false

    var start = 0
    val lastStart = selfLength - otherLength
    start = 0
    while (start <= lastStart) {
        var offset = 0
        var matched = true
        while (offset < otherLength) {
            var equal = false
            if (selfChars != null) {
                if (otherChars != null) {
                    equal = __kkCharsEqual(selfChars[start + offset], otherChars[offset], ignoreCase)
                } else {
                    equal = __kkCharsEqual(selfChars[start + offset], other[offset], ignoreCase)
                }
            } else {
                if (otherChars != null) {
                    equal = __kkCharsEqual(self[start + offset], otherChars[offset], ignoreCase)
                } else {
                    equal = __kkCharsEqual(self[start + offset], other[offset], ignoreCase)
                }
            }
            if (!equal) {
                matched = false
                break
            }
            offset++
        }
        if (matched) return true
        start++
    }
    return false
}

public fun CharSequence.contains(other: CharSequence, ignoreCase: Boolean): Boolean =
    if (this !is String && other is String) indexOf(other, 0, ignoreCase) >= 0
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
    val selfChars = this.toString().toList()
    val needleChars = string.toList()
    var pos = forwardSearchStart(startIndex, ignoreCase, selfChars.size)
    while (pos <= selfChars.size) {
        if (__kkRegionMatches(selfChars, pos, needleChars, 0, needleChars.size, ignoreCase)) return pos
        pos++
    }
    return -1
}

public fun CharSequence.indexOf(char: Char, startIndex: Int = 0, ignoreCase: Boolean = false): Int {
    if (this !is String) return indexOfAnyIndexed(this, charArrayOf(char), startIndex, ignoreCase)
    val selfChars = this.toString().toList()
    var pos = forwardSearchStart(startIndex, ignoreCase, selfChars.size)
    while (pos <= selfChars.size) {
        if (charEqualsAt(selfChars, pos, char, ignoreCase)) return pos
        pos++
    }
    return -1
}

private fun lastIndexOfStringImpl(selfChars: List<Char>, needleChars: List<Char>, startIndex: Int?, ignoreCase: Boolean): Int {
    var pos = backwardSearchStart(startIndex, ignoreCase, selfChars.size)
    while (pos >= 0) {
        if (__kkRegionMatches(selfChars, pos, needleChars, 0, needleChars.size, ignoreCase)) return pos
        pos--
    }
    return -1
}

public fun CharSequence.lastIndexOf(string: String, ignoreCase: Boolean = false): Int {
    if (this !is String) {
        val startIndex = this.length - 1
        return lastIndexOfStringIndexed(this, string, startIndex, ignoreCase)
    }
    return lastIndexOfStringImpl(this.toString().toList(), string.toList(), null, ignoreCase)
}

public fun CharSequence.lastIndexOf(string: String, startIndex: Int, ignoreCase: Boolean = false): Int {
    if (this !is String) {
        return lastIndexOfStringIndexed(this, string, startIndex, ignoreCase)
    }
    return lastIndexOfStringImpl(this.toString().toList(), string.toList(), startIndex, ignoreCase)
}

private fun lastIndexOfCharImpl(selfChars: List<Char>, char: Char, startIndex: Int?, ignoreCase: Boolean): Int {
    var pos = backwardSearchStart(startIndex, ignoreCase, selfChars.size)
    while (pos >= 0) {
        if (charEqualsAt(selfChars, pos, char, ignoreCase)) return pos
        pos--
    }
    return -1
}

public fun CharSequence.lastIndexOf(char: Char, ignoreCase: Boolean = false): Int {
    if (this !is String) {
        val startIndex = this.length - 1
        return lastIndexOfAnyIndexed(this, charArrayOf(char), startIndex, ignoreCase)
    }
    return lastIndexOfCharImpl(this.toString().toList(), char, null, ignoreCase)
}

public fun CharSequence.lastIndexOf(char: Char, startIndex: Int, ignoreCase: Boolean = false): Int {
    if (this !is String) {
        return lastIndexOfAnyIndexed(this, charArrayOf(char), startIndex, ignoreCase)
    }
    return lastIndexOfCharImpl(this.toString().toList(), char, startIndex, ignoreCase)
}

public fun CharSequence.indexOfAny(chars: CharArray, startIndex: Int = 0, ignoreCase: Boolean = false): Int {
    if (this !is String) return indexOfAnyIndexed(this, chars, startIndex, ignoreCase)
    val selfChars = this.toString().toList()
    var pos = forwardSearchStart(startIndex, ignoreCase, selfChars.size)
    while (pos <= selfChars.size) {
        if (charArrayMatchesAt(selfChars, pos, chars, ignoreCase)) return pos
        pos++
    }
    return -1
}

public fun CharSequence.indexOfAny(strings: Collection<String>, startIndex: Int = 0, ignoreCase: Boolean = false): Int {
    val selfChars = this.toString().toList()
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

private fun lastIndexOfAnyCharsImpl(selfChars: List<Char>, chars: CharArray, startIndex: Int?, ignoreCase: Boolean): Int {
    var pos = backwardSearchStart(startIndex, ignoreCase, selfChars.size)
    while (pos >= 0) {
        if (charArrayMatchesAt(selfChars, pos, chars, ignoreCase)) return pos
        pos--
    }
    return -1
}

public fun CharSequence.lastIndexOfAny(chars: CharArray, ignoreCase: Boolean = false): Int {
    if (this !is String) {
        val startIndex = this.length - 1
        return lastIndexOfAnyIndexed(this, chars, startIndex, ignoreCase)
    }
    return lastIndexOfAnyCharsImpl(this.toString().toList(), chars, null, ignoreCase)
}

public fun CharSequence.lastIndexOfAny(chars: CharArray, startIndex: Int, ignoreCase: Boolean = false): Int {
    if (this !is String) {
        return lastIndexOfAnyIndexed(this, chars, startIndex, ignoreCase)
    }
    return lastIndexOfAnyCharsImpl(this.toString().toList(), chars, startIndex, ignoreCase)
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
    lastIndexOfAnyStringsImpl(this.toString().toList(), strings, null, ignoreCase)

public fun CharSequence.lastIndexOfAny(strings: Collection<String>, startIndex: Int, ignoreCase: Boolean = false): Int =
    lastIndexOfAnyStringsImpl(this.toString().toList(), strings, startIndex, ignoreCase)

public fun CharSequence.findAnyOf(
    strings: Collection<String>,
    startIndex: Int = 0,
    ignoreCase: Boolean = false
): Pair<Int, String>? {
    val selfChars = this.toString().toList()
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
    findLastAnyOfImpl(this.toString().toList(), strings, null, ignoreCase)

public fun CharSequence.findLastAnyOf(strings: Collection<String>, startIndex: Int, ignoreCase: Boolean = false): Pair<Int, String>? =
    findLastAnyOfImpl(this.toString().toList(), strings, startIndex, ignoreCase)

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
