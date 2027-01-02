package kotlin.text

import kotlin.internal.KsSymbolName
import kotlin.sequences.Sequence

// MIGRATION-TEXT-004 / RF-STDLIB-005
// Public split APIs are now source-backed. Runtime fast paths are retained as
// private __kk_* bridges so public kk_string_split* symbols disappear from
// compiler synthetic stubs and member-call lowering.

@KsSymbolName("__kk_string_split")
private external fun String.__kk_string_split(delimiter: String): List<String>

@KsSymbolName("__kk_string_split_limit")
private external fun String.__kk_string_split_limit(
    delimiter: String,
    ignoreCase: Boolean,
    limit: Int
): List<String>

@KsSymbolName("__kk_string_splitToSequence")
private external fun String.__kk_string_splitToSequence(delimiter: String): Sequence<String>

public fun String.split(delimiter: String): List<String> =
    this.__kk_string_split(delimiter)

private fun requireStringSplitLimit(limit: Int) {
    require(limit >= 0) { "Limit must be non-negative, but was $limit" }
}

public fun String.split(delimiter: String, limit: Int): List<String> {
    requireStringSplitLimit(limit)
    return this.__kk_string_split_limit(delimiter, false, limit)
}

public fun String.split(delimiter: String, ignoreCase: Boolean): List<String> =
    this.__kk_string_split_limit(delimiter, ignoreCase, 0)

public fun String.split(delimiter: String, ignoreCase: Boolean, limit: Int): List<String> {
    requireStringSplitLimit(limit)
    return this.__kk_string_split_limit(delimiter, ignoreCase, limit)
}

public fun String.splitToSequence(delimiter: String): Sequence<String> =
    this.__kk_string_splitToSequence(delimiter)

// Keep the canonical String vararg surface alongside the existing one-delimiter
// fast paths. A statically String-typed receiver otherwise cannot select the
// CharSequence extension overload when more than one delimiter is supplied.
public fun String.split(
    vararg delimiters: String,
    ignoreCase: Boolean = false,
    limit: Int = 0
): List<String> {
    val delimiterList = mutableListOf<String>()
    for (delimiter in delimiters) delimiterList.add(delimiter)
    return splitByDelimiters(delimiterList, ignoreCase, limit)
}

public fun String.split(
    vararg delimiters: Char,
    ignoreCase: Boolean = false,
    limit: Int = 0
): List<String> {
    val delimiterList = mutableListOf<String>()
    for (delimiter in delimiters) delimiterList.add(delimiter.toString())
    return splitByDelimiters(delimiterList, ignoreCase, limit)
}

public fun String.splitToSequence(
    vararg delimiters: String,
    ignoreCase: Boolean = false,
    limit: Int = 0
): Sequence<String> {
    val delimiterList = mutableListOf<String>()
    for (delimiter in delimiters) delimiterList.add(delimiter)
    return lazySplitByDelimiters(delimiterList, ignoreCase, limit)
}

public fun String.splitToSequence(
    vararg delimiters: Char,
    ignoreCase: Boolean = false,
    limit: Int = 0
): Sequence<String> {
    val delimiterList = mutableListOf<String>()
    for (delimiter in delimiters) delimiterList.add(delimiter.toString())
    return lazySplitByDelimiters(delimiterList, ignoreCase, limit)
}

// CharSequence split overloads stay source-backed so custom receivers do not
// need to be flattened through a String-only runtime entry point. The scanner
// follows Kotlin's left-to-right delimiter selection: when multiple delimiters
// start at the same position, the first delimiter in the vararg wins.
private fun CharSequence.materializeForSplit(): String {
    if (this is String) return this
    val builder = StringBuilder(length)
    var index = 0
    while (index < length) {
        builder.append(this[index])
        index++
    }
    return builder.toString()
}

private fun CharSequence.splitByDelimiters(
    delimiters: List<String>,
    ignoreCase: Boolean,
    limit: Int
): List<String> {
    requireStringSplitLimit(limit)
    val source = materializeForSplit()
    if (limit == 1 || delimiters.isEmpty()) return listOf(source)
    if (delimiters.size == 1 && isPlainDelimiter(delimiters[0])) {
        return source.__kk_string_split_limit(delimiters[0], ignoreCase, limit)
    }

    val result = mutableListOf<String>()
    var fieldStart = 0
    var searchStart = 0
    var pieces = 0
    val sourceLength = source.length
    while (searchStart <= sourceLength && (limit == 0 || pieces < limit - 1)) {
        val match = findSplitDelimiter(source, delimiters, searchStart, ignoreCase) ?: break
        val delimiterLength = match.second.length
        result.add(source.substring(fieldStart, match.first))
        pieces++
        if (delimiterLength == 0) {
            // A zero-width delimiter creates a boundary without consuming a
            // character. Keep the field start at the match and advance only
            // the search cursor so the next scan is finite.
            fieldStart = match.first
            searchStart = match.first + 1
        } else {
            fieldStart = match.first + delimiterLength
            searchStart = fieldStart
        }
    }
    result.add(source.substring(fieldStart, sourceLength))
    return result
}

private fun isPlainDelimiter(delimiter: String): Boolean {
    if (delimiter.length == 0) return false
    for (char in delimiter) if (char.isSurrogate()) return false
    return true
}

private fun String.lazySplitByDelimiters(
    delimiters: List<String>,
    ignoreCase: Boolean,
    limit: Int
): Sequence<String> {
    requireStringSplitLimit(limit)
    val source = this
    return DelimitedFieldsSequence(source, limit) { startIndex ->
        val match = findSplitDelimiter(source, delimiters, startIndex, ignoreCase)
        if (match == null) null else Pair(match.first, match.second.length)
    }
}

private fun findSplitDelimiter(
    source: String,
    delimiters: List<String>,
    startIndex: Int,
    ignoreCase: Boolean
): Pair<Int, String>? {
    var index = startIndex
    while (index <= source.length) {
        var delimiterIndex = 0
        while (delimiterIndex < delimiters.size) {
            val delimiter = delimiters[delimiterIndex]
            val delimiterLength = delimiter.length
            if (delimiterLength == 0 && index <= source.length) {
                return Pair(index, delimiter)
            }
            if (index + delimiterLength <= source.length) {
                val matches = if (ignoreCase) {
                    source.substring(index, index + delimiterLength).equals(delimiter, ignoreCase)
                } else {
                    source.regionMatches(index, delimiter, 0, delimiterLength, false)
                }
                if (matches) return Pair(index, delimiter)
            }
            delimiterIndex++
        }
        index++
    }
    return null
}

public fun CharSequence.split(
    vararg delimiters: String,
    ignoreCase: Boolean = false,
    limit: Int = 0
): List<String> {
    val delimiterList = mutableListOf<String>()
    for (delimiter in delimiters) delimiterList.add(delimiter)
    return splitByDelimiters(delimiterList, ignoreCase, limit)
}

public fun CharSequence.split(
    vararg delimiters: Char,
    ignoreCase: Boolean = false,
    limit: Int = 0
): List<String> {
    val delimiterList = mutableListOf<String>()
    for (delimiter in delimiters) delimiterList.add(delimiter.toString())
    return splitByDelimiters(delimiterList, ignoreCase, limit)
}

public fun CharSequence.split(regex: Regex, limit: Int = 0): List<String> =
    regex.split(materializeForSplit(), limit)

public fun CharSequence.splitToSequence(
    vararg delimiters: String,
    ignoreCase: Boolean = false,
    limit: Int = 0
): Sequence<String> {
    requireStringSplitLimit(limit)
    val input = this
    if (input is String) {
        val delimiterList = mutableListOf<String>()
        for (delimiter in delimiters) delimiterList.add(delimiter)
        return input.lazySplitByDelimiters(delimiterList, ignoreCase, limit)
    }
    return DelimitedFieldsSequence(input, limit) { startIndex ->
        input.findStringDelimiter(delimiters, startIndex, ignoreCase)
    }
}

public fun CharSequence.splitToSequence(
    vararg delimiters: Char,
    ignoreCase: Boolean = false,
    limit: Int = 0
): Sequence<String> {
    requireStringSplitLimit(limit)
    val input = this
    return DelimitedFieldsSequence(input, limit) { startIndex ->
        input.findCharDelimiter(delimiters, startIndex, ignoreCase)
    }
}

private fun CharSequence.findStringDelimiter(
    delimiters: Array<out String>,
    startIndex: Int,
    ignoreCase: Boolean
): Pair<Int, Int>? {
    var end = length
    if (!ignoreCase && delimiters.size == 1) end = end.coerceAtMost(length)
    var index = startIndex
    while (index <= end) {
        for (delimiter in delimiters) {
            if ((delimiter as CharSequence).regionMatches(0, this, index, delimiter.length, ignoreCase)) {
                return Pair(index, delimiter.length)
            }
        }
        index++
    }
    return null
}

private fun CharSequence.findCharDelimiter(
    delimiters: CharArray,
    startIndex: Int,
    ignoreCase: Boolean
): Pair<Int, Int>? {
    val end = length
    var index = startIndex
    while (index < end) {
        val char = this[index]
        for (delimiter in delimiters) {
            if (delimiter.equals(char, ignoreCase)) return Pair(index, 1)
        }
        index++
    }
    return null
}

private class DelimitedFieldsSequence(
    private val input: CharSequence,
    private val limit: Int,
    private val findDelimiter: (Int) -> Pair<Int, Int>?
) : Sequence<String> {
    override fun iterator(): Iterator<String> = DelimitedFieldsIterator(input, limit, findDelimiter)
}

private class DelimitedFieldsIterator(
    private val input: CharSequence,
    private val limit: Int,
    private val findDelimiter: (Int) -> Pair<Int, Int>?
) : Iterator<String> {
    private var nextState = -1
    private var currentStartIndex = 0.coerceIn(0, input.length)
    private var nextSearchIndex = currentStartIndex
    private var fieldStart = 0
    private var fieldEnd = 0
    private var fieldCount = 0

    private fun calculateNext() {
        if (nextSearchIndex < 0) {
            nextState = 0
            return
        }
        if (limit > 0) fieldCount++
        fieldStart = currentStartIndex
        val isLast = (limit > 0 && fieldCount >= limit) || nextSearchIndex > input.length
        val match = if (isLast) null else findDelimiter(nextSearchIndex)
        if (match == null) {
            fieldEnd = input.length
            nextSearchIndex = -1
        } else {
            fieldEnd = match.first
            currentStartIndex = match.first + match.second
            nextSearchIndex = currentStartIndex + if (match.second == 0) 1 else 0
        }
        nextState = 1
    }

    override fun hasNext(): Boolean {
        if (nextState == -1) calculateNext()
        return nextState == 1
    }

    override fun next(): String {
        if (!hasNext()) throw NoSuchElementException()
        nextState = -1
        return input.substring(fieldStart, fieldEnd)
    }
}

public fun CharSequence.splitToSequence(regex: Regex, limit: Int = 0): Sequence<String> =
    regex.split(materializeForSplit(), limit).asSequence()
