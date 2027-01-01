import java.io.StringWriter
import java.lang.Character as JCharacter
import java.util.regex.Pattern
import java.util.regex.Matcher

// Execution coverage for the string APIs checked by the RF-FIXTURE-022 Sema
// fixtures but not covered by stdlib_string_ops.kt / string_edge_cases.kt /
// string_indent.kt: affix removal, substringAfter family, blankness checks,
// first / firstOrNull on strings, equals / equalsIgnoreCase, and the
// replaceFirst / replaceRange family.
import kotlin.io.encoding.Base64
import kotlin.io.encoding.ExperimentalEncodingApi
import kotlin.text.Appendable
import java.util.Locale

import kotlin.math.*

private fun caseMathAbsSignMinMaxExecuteThroughBundledKotlin() {
    println(abs(-4.5))
    println(abs(-3.5f))
    println(abs(-7))
    println(abs(Int.MIN_VALUE))
    println(abs(Long.MIN_VALUE))
    println((-4.5).absoluteValue)
    println(1.0 / abs(-0.0))
    println(abs(Double.NaN).isNaN())
    println(sign(-2.5))
    println(sign(0.0f))
    println((-9L).sign)
    println(sign(Double.NaN).isNaN())
    println(max(2, 3))
    println(min(-2L, 3L))
    println(max(1.5f, 2.5f))
    println(min(1u, 2u))
    println(max(1uL, 2uL))
    println(max(Double.NaN, 1.0).isNaN())
    println(1.0 / max(-0.0, 0.0))
    println(1.0 / min(-0.0, 0.0))
    println(PI)
    println(E)
}

private fun caseMathTranscendentalFunctionsExecuteThroughBundledKotlin() {
    println(sin(0.0) == 0.0)
    println(cos(0.0) == 1.0)
    println(atan2(1.0, 0.0) > 1.57 && atan2(1.0, 0.0) < 1.58)
    println(exp(0.0) == 1.0)
    println(ln(1.0) == 0.0)
    println(log(8.0, 2.0) == 3.0)
    println(sinh(0.0) == 0.0)
    println(acosh(1.0) == 0.0)
    println(cbrt(-8.0) == -2.0)
    println(hypot(3.0, 4.0) == 5.0)
    println(sqrt(9.0f) == 3.0f)
    println(2.0.pow(3) == 8.0)
    println(7.0.IEEErem(2.5) == -0.5)
    println(1.0.nextTowards(2.0) > 1.0)
    println(sin(Double.POSITIVE_INFINITY).isNaN())
    println(log(-1.0, 2.0).isNaN())
    println(atanh(1.0).isInfinite())
}

private fun caseFloatingPointPredicatesExecuteThroughBundledKotlin() {
    println(Double.NaN.isNaN())
    println((0.0 / 0.0).isNaN())
    println(Double.fromBits(0x7FF0000000000001L).isNaN())
    println(1.0.isNaN())
    println(Double.POSITIVE_INFINITY.isNaN())
    println(Double.POSITIVE_INFINITY.isInfinite())
    println(Double.NEGATIVE_INFINITY.isInfinite())
    println(Double.MAX_VALUE.isInfinite())
    println(Double.NaN.isInfinite())
    println((-0.0).isFinite())
    println(Double.MIN_VALUE.isFinite())
    println(Double.POSITIVE_INFINITY.isFinite())
    println(Double.NaN.isFinite())
    println(Float.NaN.isNaN())
    println(Float.fromBits(0x7F800001).isNaN())
    println(1.0f.isNaN())
    println(Float.POSITIVE_INFINITY.isInfinite())
    println(Float.MAX_VALUE.isInfinite())
    println((-0.0f).isFinite())
    println(Float.MIN_VALUE.isFinite())
    println(Float.NEGATIVE_INFINITY.isFinite())
}

private fun caseFloatingPointBitConversionsExecuteThroughBundledKotlin() {
    val doublePayloadBits = 0x7FF0000000000123L
    val doublePayload = Double.fromBits(doublePayloadBits)
    println(doublePayload.toRawBits() == doublePayloadBits)
    println(doublePayload.toBits() == 0x7FF8000000000000L)
    println(doublePayload.toRawBits() != doublePayload.toBits())
    println(Double.fromBits(doublePayload.toRawBits()).toRawBits() == doublePayloadBits)
    println((-0.0).toRawBits() == Long.MIN_VALUE)
    println(Double.fromBits(0x7FF0000000000000L).toRawBits() == 0x7FF0000000000000L)

    val floatPayloadBits = 0x7F800123
    val floatPayload = Float.fromBits(floatPayloadBits)
    println(floatPayload.toRawBits() == floatPayloadBits)
    println(floatPayload.toBits() == 0x7FC00000)
    println(floatPayload.toRawBits() != floatPayload.toBits())
    println(Float.fromBits(floatPayload.toRawBits()).toRawBits() == floatPayloadBits)
    println((-0.0f).toRawBits() == Int.MIN_VALUE)
    println(Float.fromBits(0x7F800000).toRawBits() == 0x7F800000)
}

private fun case_negative_zero_double_member_render() {
    println((-0.0).toString())
    val z: Double = -0.0
    println(z.toString())
}

private fun case_negative_zero_float_member_render() {
    println((-0.0f).toString())
    val z: Float = -0.0f
    println(z.toString())
}

private fun case_tagged_any_sentinel_equality() {
    val minusZero: Double = -0.0
    val minLong: Long = Long.MIN_VALUE
    val topBit: ULong = 1UL shl 63
    val erasedDouble: Any = minusZero
    val erasedLong: Any = minLong
    val erasedULong: Any = topBit
    println(minusZero.equals(minusZero))
    println(erasedDouble.equals(minusZero))
    println(erasedDouble.equals(0.0))
    println(minLong.equals(minLong))
    println(erasedLong.equals(minLong))
    println(erasedLong.equals(null))
    println(topBit.equals(topBit))
    println(erasedULong.equals(topBit))
    println(erasedULong.equals(null))
    println(minusZero.hashCode())
    println(minLong.hashCode())
    println(topBit.hashCode())
}

fun migrationAnyNegZeroDouble(): Double = -0.0
fun migrationAnyNegZeroFloat(): Float = -0.0f
private fun case_negative_zero_return_value() {
    println(migrationAnyNegZeroDouble())
    println(migrationAnyNegZeroFloat())
}

private fun case_compiles_char_compare_to() {
    println('Z'.compareTo('A'))
    println('A'.compareTo('Z'))
    println('A'.compareTo('A'))
    val erased: Any = 'z'
    println((erased as Char).code)
    println((erased as Char).compareTo('a'))
}

private fun case_char_plus_int() {
    println(('a' + 1).code)
    println(('A' + 25).code)
}

private fun case_char_minus_int() {
    println(('b' - 1).code)
    println(('z' - 25).code)
}

private fun case_char_minus_char() {
    println('b' - 'a')
    println('a' - 'b')
    println('z' - 'a')
}

private fun case_char_range_for_each_ascending() {
    ('a'..'e').forEach { c -> println(c.code) }
}

private fun case_char_range_for_each_empty() {
    ('e'..'a').forEach { c -> println(c.code) }
    println("done")
}

private fun case_char_progression_for_each_descending() {
    ('e' downTo 'a').forEach { c -> println(c.code) }
}

private fun caseCodegenCharDirectionalityNames() {
    println('A'.directionality)
    println('\u05D0'.directionality)
    println('5'.directionality)
    println(' '.directionality)
}

private fun caseCodegenCharDirectionalityArabic() {
    println('\u0627'.directionality)
    // Every supported class, Unicode 15 unassigned/surrogate cases, and
    // all four isolate directions rejected by Kotlin's directionality enum.
    val codes = intArrayOf(
        0x0378, 0x0041, 0x05BE, 0x0608, 0x0030, 0x002B, 0x0023, 0x0600,
        0x002C, 0x0300, 0x0000, 0x000A, 0x0009, 0x000C, 0x0021, 0x202A,
        0x202D, 0x202B, 0x202E, 0x202C, 0x2066, 0x2067, 0x2068, 0x2069,
        0x05B0, 0x06F5, 0x200E, 0x2060, 0xD800, 0xDFFF, 0xE000, 0xFFFF
    )
    for (code in codes) {
        try {
            val entry = code.toChar().directionality
            println("$code:${entry.name}:${entry.ordinal}:${entry === CharDirectionality.entries[entry.ordinal]}")
        } catch (e: IllegalArgumentException) {
            println("$code:${e.message}")
        }
    }
    println('A'.directionality::class == CharDirectionality::class)
}

private fun case_char_is_java_identifier_part_typical_values() {
    println('A'.isJavaIdentifierPart())
    println('5'.isJavaIdentifierPart())
    println('_'.isJavaIdentifierPart())
    println('$'.isJavaIdentifierPart())
    println(' '.isJavaIdentifierPart())
    println('+'.isJavaIdentifierPart())
}

private fun case_char_is_java_identifier_part_digit_allowed_but_start_forbids() {
    println('5'.isJavaIdentifierPart())
    println('5'.isJavaIdentifierStart())
}

private fun case_char_java_identifier_part_unicode_matrix() {
    val inputs = charArrayOf('A', '0', '_', '$', '\u2160', '\u203f', '\u20ac',
        '\u0300', '\u0903', '\u0488', '\u20dd', '\u034f', '\u0000', '\u0009',
        '\u000e', '\u001b', '\u001c', '\u007f', '\u009f', '\u00a0', '\u00ad',
        '\u200c', '\ud800', '\udfff', '\uffff')
    for (input in inputs) {
        println(input.isJavaIdentifierPart())
    }
    println(JCharacter.isJavaIdentifierPart(0x10400))
    println(JCharacter.isJavaIdentifierPart(0x1f600))
}

private fun case_char_java_identifier_start_unicode_matrix() {
    val inputs = charArrayOf('A', 'z', '0', '_', '$', '\u03a3', '\u2160', '\u203f',
        '\u20ac', '\u0300', '\u20dd', '\u034f', '\u0000', '\u00ad', '\ud800', '\udfff', '\uffff')
    for (ch in inputs) {
        println(ch.isJavaIdentifierStart())
        if (ch.isJavaIdentifierStart() != JCharacter.isJavaIdentifierStart(ch.code)) {
            println("mismatch " + ch.code)
        }
    }
    println(JCharacter.isJavaIdentifierStart(0x10400))
    println(JCharacter.isJavaIdentifierStart(0x1f600))
}

private fun case_for_loop_char_range_explicit_char_type() {
    for (c in 'a'..'e') {
        val x: Char = c
        println(x.code)
    }
}

private fun case_char_predicate_helpers_match_expected_output() {
    println('A'.isLetter())
    println('1'.isDigit())
    println(' '.isWhitespace())
    println('\t'.isWhitespace())
    println('7'.isLetterOrDigit())
    println('!'.isLetterOrDigit())
    println('A'.isUpperCase())
    println('a'.isLowerCase())
    println('\u2160'.isUpperCase())
    println('\u2170'.isLowerCase())
    println('A'.isDefined())
    println('\u0378'.isDefined())
    println('\uD800'.isDefined())
}

private fun case_char_is_identifier_ignorable_matches_expected_output() {
    val characters = charArrayOf(
        '\u0000', '\u0008', '\t', '\r', '\u000E', '\u001B', '\u001C',
        '~', '\u007F', '\u009F', '\u00A0', '\u00AD', '\u200C', '\uD800', '\uFEFF', 'A'
    )
    for (ch in characters) println(ch.isIdentifierIgnorable())
}

private class CommonEdgeSlice(
    private val value: String,
    private val trace: StringBuilder,
    private val failRender: Boolean
) : CharSequence {
    override val length: Int get() = value.length
    override fun get(index: Int): Char = value[index]
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence =
        value.substring(startIndex, endIndex)
    override fun toString(): String {
        trace.append("render;")
        if (failRender) throw IllegalStateException("render")
        return value
    }
}

private class CommonEdgeTrace(
    private val value: String,
    private val label: String,
    private val trace: StringBuilder,
    private val failure: Int
) : CharSequence {
    private var lengthCalls = 0
    override val length: Int get() {
        trace.append("$label:L;")
        lengthCalls += 1
        if (failure == 1 && lengthCalls == 2) throw IllegalStateException("length")
        return value.length
    }
    override fun get(index: Int): Char {
        trace.append("$label:G$index;")
        return value[index]
    }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence {
        trace.append("$label:S$startIndex,$endIndex;")
        if (failure == 2) throw IllegalStateException("slice")
        return CommonEdgeSlice(value.substring(startIndex, endIndex), trace, failure == 3)
    }
}

private fun caseCommonEdgeSubSequenceDispatch() {
    val inputs = listOf(
        Pair("", "abc"), Pair("abc", "xyz"), Pair("abc", "aBc"),
        Pair("x😀", "x😁"), Pair("a😀x", "b😁x"),
        Pair("\uD800\uDC00", "\uD800A"), Pair("ABC", "ABC")
    )
    for (pair in inputs) {
        for (suffix in listOf(false, true)) {
            for (ignoreCase in listOf(false, true)) {
                for (failure in 0..3) {
                    val trace = StringBuilder()
                    val left: CharSequence = CommonEdgeTrace(pair.first, "a", trace, failure)
                    val right: CharSequence = CommonEdgeTrace(pair.second, "b", trace, 0)
                    try {
                        val result = if (suffix) left.commonSuffixWith(right, ignoreCase)
                            else left.commonPrefixWith(right, ignoreCase)
                        val units = mutableListOf<Int>()
                        var i = 0
                        while (i < result.length) {
                            units.add(result[i].code)
                            i += 1
                        }
                        println(units)
                    } catch (e: IllegalStateException) {
                        println(e.message)
                    }
                    println(trace.toString())
                }
            }
        }
    }
}

private class SharedSurrogatePairTrace(private val value: String) : CharSequence {
    val trace = StringBuilder()
    override val length: Int get() { trace.append("L;"); return value.length }
    override fun get(index: Int): Char { trace.append("G$index;"); return value[index] }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = value.substring(startIndex, endIndex)
}

private fun sharedSurrogatePairProbe() {
    for (value in listOf("", "\uD800", "\uDC00", "\uD800\uDC00", "A\uD800\uDC00", "\uD800A", "\uDC00\uD800")) {
        for (offset in listOf(Int.MIN_VALUE, -1, 0, 1, 2, Int.MAX_VALUE)) {
            val source = SharedSurrogatePairTrace(value)
            println("${source.hasSurrogatePairAt(offset)}:${source.trace}")
        }
    }
}

private fun case_char_is_surrogate_matches_expected_output() {
    sharedSurrogatePairProbe()
    println('\uD800'.isSurrogate())
    println('\uDFFF'.isSurrogate())
    println('A'.isSurrogate())
}

private fun case_char_is_title_case_matches_expected_output() {
    fun Char.implicitTitleCase(): Boolean = isTitleCase()
    println('\u01C5'.implicitTitleCase().toString())
    println('A'.isTitleCase().toString())
}

private fun sharedDigitToCharProbe() {
    for (digit in listOf(Int.MIN_VALUE, -1, 0, 9, 10, Int.MAX_VALUE)) {
        try { println(digit.digitToChar()) } catch (e: IllegalArgumentException) { println(e.message) }
    }
    for (radix in 2..36) {
        val rendered = StringBuilder()
        for (digit in 0 until radix) rendered.append(digit.digitToChar(radix))
        println("$radix:$rendered")
        for (digit in listOf(Int.MIN_VALUE, -1, radix, Int.MAX_VALUE)) {
            try { println(digit.digitToChar(radix)) } catch (e: IllegalArgumentException) { println(e.message) }
        }
    }
    for (radix in listOf(Int.MIN_VALUE, 0, 1, 37, Int.MAX_VALUE)) {
        for (digit in listOf(-1, 0, Int.MAX_VALUE)) {
            try { println(digit.digitToChar(radix)) } catch (e: IllegalArgumentException) { println(e.message) }
        }
    }
}

private fun case_char_case_conversion_helpers_handle_unicode_mappings() {
    sharedDigitToCharProbe()
    println('a'.uppercaseChar())
    println('A'.lowercaseChar())
    println('\u00DF'.uppercaseChar())
    println('\u01C6'.titlecaseChar())
    println('a'.uppercase())
    println('\u00DF'.uppercase())
    println('\u01C6'.titlecase())
    println('7'.digitToInt())
    println('f'.digitToInt(16))
    println('z'.digitToIntOrNull())
    println('g'.digitToIntOrNull(16))
    println(7.digitToChar())
    println(10.digitToChar(16))
    try {
        '!'.digitToInt()
    } catch (e: IllegalArgumentException) {
        println("invalid-digit")
    }
    try {
        1.digitToChar(1)
    } catch (e: IllegalArgumentException) {
        println("invalid-radix")
    }
    println('İ'.lowercase())
}

private fun case_string_get_by_index() {
    println("hello"[1].code)
    println("world"[0].code)
}

private class SharedVisitTrace(val buffer: StringBuilder) : CharSequence {
    val trace = StringBuilder()
    override val length: Int get() { trace.append("L;"); return buffer.length }
    override fun get(index: Int): Char { trace.append("G$index;"); return buffer[index] }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = buffer.subSequence(startIndex, endIndex)
}

private fun sharedVisitExit(source: CharSequence): Int {
    source.forEach { if (it == 'b') return 42 }
    return -1
}

private fun sharedVisitIndexedExit(source: CharSequence): Int {
    source.forEachIndexed { index, value -> if (value == 'b') return index }
    return -1
}

private fun sharedVisitProbe() {
    val first = SharedVisitTrace(StringBuilder("a\uD800\uDC00"))
    val visited = mutableListOf<Int>()
    first.forEach { visited.add(it.code); if (it == 'a') first.buffer.append('b') }
    println("$visited:${first.trace}")
    val second = SharedVisitTrace(StringBuilder("ab"))
    val indexed = StringBuilder()
    second.forEachIndexed { index, value -> indexed.append("$index:$value;"); if (index == 0) second.buffer.append('c') }
    println("$indexed:${second.trace}")
    val empty = SharedVisitTrace(StringBuilder())
    empty.forEach { println("unexpected") }
    empty.forEachIndexed { _, _ -> println("unexpected") }
    println(empty.trace)
    val exit = SharedVisitTrace(StringBuilder("abc"))
    println("${sharedVisitExit(exit)}:${exit.trace}")
    val indexedExit = SharedVisitTrace(StringBuilder("abc"))
    println("${sharedVisitIndexedExit(indexedExit)}:${indexedExit.trace}")
    val throwing = SharedVisitTrace(StringBuilder("abc"))
    try { throwing.forEach { if (it == 'b') throw IllegalStateException("callback") } } catch (e: IllegalStateException) { println("${e.message}:${throwing.trace}") }
}

private fun case_for_loop_string_iteration_member_call() {
    sharedVisitProbe()
    for (ch in "abc") {
        println(ch.digitToIntOrNull(16))
    }
}

private fun case_for_loop_string_iteration_explicit_char_type() {
    for (ch in "abc") {
        val x: Char = ch
        println(x.digitToIntOrNull(16))
    }
}

private fun case_for_loop_until_range_indexed_string_char_member_call() {
    val hex = "abc"
    for (i in 0 until hex.length) {
        val ch = hex[i]
        println(ch.digitToIntOrNull(16))
    }
}

private fun case_for_loop_until_range_explicit_int_type() {
    for (i in 0 until 3) {
        val x: Int = i
        println(x)
    }
}

private fun case_string_capitalize_titlecases_first_char() {
    println("hello".capitalize())
    println("world".capitalize())
    println("abc def".capitalize())
}

private fun case_string_capitalize_uses_digraph_titlecase() {
    println("ǆenan".capitalize())
    println("ǉubǉana".capitalize())
    println("ǌegoš".capitalize())
    println("ǳuro".capitalize())
}

private fun case_string_capitalize_preserves_non_lowercase_first_char() {
    println("ǅenan".capitalize())
    println("Ǆenan".capitalize())
    println("ᾈbc".capitalize())
    println("1abc".capitalize())
    println("😀abc".capitalize())
}

private fun case_string_capitalize_preserves_uppercase_expansions() {
    println("ßeta".capitalize())
    println("ﬃle".capitalize())
    println("ᾀbc".capitalize())
}

private fun case_string_capitalize_handles_edge_cases() {
    println("".capitalize())
    println("Hello".capitalize())
    println("A".capitalize())
}

private fun case_string_pure_kotlin_encoding_and_string_builder_operations() {
    val text = "Hello, Kotlin!"
    val bytes = text.toByteArray()
    println(bytes.size)
    val bytes2 = text.encodeToByteArray()
    println(bytes2.size)

    val decoded1 = bytes.decodeToString()
    println(decoded1)
    val decoded2 = bytes.decodeToString(7, 13)
    println(decoded2)

    val strFromBytes = String(bytes)
    println(strFromBytes)

    val sb = StringBuilder("abc")
    println(sb.toString())
    sb.clear()
    println(sb.length)
    sb.append("def")
    println(sb.toString())
}

private fun case_string_index_of_last_uses_runtime_helper() {
    println("abcabc".indexOfLast { it == 'b' })
    println("abcabc".indexOfLast { it == 'z' })
    println("hello".indexOfLast { it == 'l' })
    println("".indexOfLast { it == 'a' })
    class IndexedLastText(initial: String, private val rendered: String?, private val atGet: String?) : CharSequence {
        var value = initial
        private val initialLength = initial.length
        val events = mutableListOf<String>()
        override val length: Int
            get() { events.add("length:${value.length}"); return value.length }
        override fun get(index: Int): Char {
            events.add("get:$index")
            val char = value[index]
            if (index == initialLength - 1 && atGet != null) value = atGet
            return char
        }
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = error("unexpected subsequence")
        override fun toString(): String {
            events.add("toString")
            return rendered ?: error("rendered")
        }
    }
    val lastInputs = listOf(
        Triple("az", "aa", null), Triple("aa", "za", null), Triple("az", null, null),
        Triple("ab", "ab", "zab"), Triple("abc", "abc", "a"),
        Triple("", "z", null), Triple("\u0000a", "aa", null), Triple("\uD800x", "x", null)
    )
    for ((initial, rendered, atGet) in lastInputs) {
        val receiver = IndexedLastText(initial, rendered, atGet)
        try {
            println(receiver.indexOfLast { char ->
                receiver.events.add("predicate:${char.code}")
                char == 'z' || char == '\u0000' || char == '\uD800'
            })
        } catch (_: IndexOutOfBoundsException) { println("last:index-error") }
        catch (error: IllegalStateException) { println(error.message) }
        println(receiver.events)
    }
    for (replacement in listOf("abz", "a", "")) {
        val receiver = IndexedLastText("ab", "ab", null)
        try {
            println(receiver.indexOfLast { char ->
                receiver.events.add("predicate:${char.code}")
                if (char == 'b') receiver.value = replacement
                char == 'z'
            })
        } catch (_: IndexOutOfBoundsException) { println("last:index-error") }
        println(receiver.events)
    }
    val failure = IndexedLastText("ab", "ab", null)
    try {
        failure.indexOfLast { char ->
            failure.events.add("predicate:${char.code}")
            error("last:callback")
        }
    } catch (error: IllegalStateException) { println(error.message) }
    println(failure.events)
    fun indexedLastNonlocal(): String {
        "ab".indexOfLast { if (it == 'b') return "last:nonlocal"; false }
        return "missed"
    }
    println(indexedLastNonlocal())
}

private fun case_string_remove_prefix_suffix_surrounding() {
    // removePrefix
    println("HelloWorld".removePrefix("Hello"))
    println("HelloWorld".removePrefix("Goodbye"))
    println("prefix".removePrefix("prefix"))

    // removeSuffix
    println("HelloWorld".removeSuffix("World"))
    println("HelloWorld".removeSuffix("Earth"))
    println("suffix".removeSuffix("suffix"))

    // removeSurrounding(delimiter) — both ends must match the same delimiter
    println("***star***".removeSurrounding("***"))
    println("[bracketed]".removeSurrounding("["))
    println("ab".removeSurrounding("ab"))

    // removeSurrounding(prefix, suffix) — prefix and suffix can differ
    println("<div>content</div>".removeSurrounding("<div>", "</div>"))
    println("[item]".removeSurrounding("[", "]"))
    println("no-match".removeSurrounding("<", ">"))
}

private fun case_string_replace_overloads() {
    println("hello world".replace('l', 'r'))
    println("Hello World".replace("hello", "Hi", ignoreCase = true))
    println("Hello World".replace("hello", "Hi", ignoreCase = false))
    println("Hello World".replace('h', 'J', ignoreCase = true))
    println("Hello World".replace('H', 'J', ignoreCase = false))
}

private fun case_string_slice_empty_range() {
    println("hello".slice(0 until 0))
    println("hello".slice(2..1))
}

private fun case_string_literal_preserves_isolated_surrogate_escapes_as_utf16_code_units() {
    println("\uD83D".length)
    println("\uD83D".first().code)
    println(("\uD83D" + "\uDE00").length)
    println("x\uD83Dy".length)
    println("\uDC00".length)
    println("\uDC00".first().code)
    println("\uD83D\uDE00".length)
    println("\uD83D\uDE00" == "😀")
    println("\uFFFF".first().code)
    println('\uD83D'.code)
}

private fun case_string_affixes_replace() {
    println("".isEmpty())
    println("x".isNotEmpty())
    println("  ".isBlank())
    println("x".isNotBlank())

    println("hello".first())
    println("".firstOrNull())

    println("abc".equals("ABC", ignoreCase = true))

    println("abcabc".replaceFirst("abc", "X"))
    println("abcABC".replaceFirst("abc", "X", ignoreCase = true))
    println("hello".replaceRange(0..2, "HE"))
}

private fun Regex(seed: Int): String = "user:$seed"

private fun caseBuiltinConstructorRuntimeCalleeSelectionsExecute() {
    println(IntArray(2).size)
    println(Regex("a").matches("a"))
    println(Regex("a", RegexOption.IGNORE_CASE).matches("A"))
    println(Regex("a", setOf(RegexOption.IGNORE_CASE)).matches("A"))

    val sequence: CharSequence = "sequence"
    println(StringBuilder("string").append("!").toString())
    println(StringBuilder(sequence).append("!").toString())
    println(StringBuilder(2).append("capacity").toString())
    println(Regex(7))
}

private fun case_string_builder_get_chars_native() {
    val text = StringBuilder("A\uD83D\uDE00B")
    val buffer = charArrayOf('_', '_', '_', '_')
    text.getChars(1, 3, buffer, 1)
    println(buffer.concatToString())
    val splitUnits = charArrayOf('_', '_')
    text.getChars(1, 2, splitUnits, 0)
    text.getChars(2, 3, splitUnits, 1)
    println("utf16:${splitUnits[0].code},${splitUnits[1].code}")
    text.getChars(4, 4, buffer, 4)
    println(buffer.concatToString())

    fun invalid(name: String, from: Int, to: Int, destination: Int) {
        try {
            text.getChars(from, to, buffer, destination)
            println("$name:accepted")
        } catch (error: StringIndexOutOfBoundsException) {
            println("$name:string")
        } catch (error: IndexOutOfBoundsException) {
            println("$name:index")
        }
    }
    invalid("from", -1, 1, 0)
    invalid("sourceBeforeDestination", -1, 1, -1)
    invalid("reversed", 3, 1, 0)
    invalid("end", 0, 5, 0)
    invalid("maxSource", Int.MAX_VALUE, Int.MAX_VALUE, 0)
    invalid("destination", 0, 2, 3)
    invalid("negativeDestination", 0, 1, -1)
    invalid("minDestination", 0, 1, Int.MIN_VALUE)
    invalid("largeDestination", 0, 1, Int.MAX_VALUE)
    invalid("emptyOutside", 4, 4, 5)
    println(buffer.concatToString())

    val absent: CharArray? = null
    try {
        text.getChars(0, 1, absent, 0)
        println("null:accepted")
    } catch (error: NullPointerException) {
        println("null:rejected")
    }
    try {
        text.getChars(4, 4, absent, -1)
        println("nullBeforeDestination:accepted")
    } catch (error: NullPointerException) {
        println("nullBeforeDestination:null")
    }
    try {
        text.getChars(-1, 1, absent, 0)
        println("sourceBeforeNull:accepted")
    } catch (error: StringIndexOutOfBoundsException) {
        println("sourceBeforeNull:string")
    }
}

private fun case_string_builder_ksp311() {
    val typed = StringBuilder()
    typed.append("A")
        .append('-')
        .append(true)
        .append('-')
        .append(42)
        .append('-')
        .append(1234567890123L)
        .append('-')
        .append(3.5f)
        .append('-')
        .append(4.25)
    println(typed.toString())

    val lines = StringBuilder("first")
    lines.appendLine()
    lines.appendLine("second")
    println(lines.toString())

    println(StringBuilder("ab").appendRange("WXYZ", 1, 3).toString())
    println(StringBuilder("ab").insertRange(1, "WXYZ", 1, 3).toString())
    println(StringBuilder("abcd").setRange(1, 3, "XY").toString())
    println(StringBuilder("abcd").deleteRange(1, 3).toString())
    println(StringBuilder("abc").deleteAt(1).toString())
    println(StringBuilder("abc").reverse().toString())

    val op = StringBuilder("abc")
    op[1] = 'X'
    println(op.toString())

    val strings = StringBuilder()
    strings.append("left", "-", null, "-", "right")
    println(strings.toString())

    val anys = StringBuilder()
    anys.append(1, "-", true, "-", null)
    println(anys.toString())
}

private fun case_string_char_to_hashset() {
    println("ab".toHashSet())

    val chars: CharSequence = "ab"
    println(chars.toHashSet())

    println("aba".toHashSet())
}

private fun caseCharSequenceToHashSetLiveLength() {
    for (mode in listOf("empty", "duplicate", "utf16", "grow-get", "shrink-get", "first-negative", "later-negative", "throw-length", "throw-get", "advertised-large")) {
        val trace = mutableListOf<String>()
        val receiver: CharSequence = object : CharSequence {
            var text = when (mode) {
                "empty" -> ""
                "duplicate" -> "aba"
                "utf16" -> "a\uD83D\uDE00a"
                else -> "ab"
            }
            var lengths = 0
            override val length: Int
                get() {
                    trace.add("length")
                    lengths++
                    if (mode == "throw-length" && lengths == 2) error("length failed")
                    if (mode == "first-negative" && lengths == 1) return -1
                    if (mode == "later-negative" && lengths == 2) return -1
                    if (mode == "advertised-large" && lengths == 1) return Int.MAX_VALUE
                    return text.length
                }
            override fun get(index: Int): Char {
                trace.add("get:$index")
                if (mode == "throw-get" && index == 1) error("get failed")
                val value = text[index]
                if (mode == "grow-get" && index == 0) text = "abca"
                if (mode == "shrink-get" && index == 0) text = "a"
                return value
            }
            override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = error("unexpected slice")
            override fun toString(): String = error("unexpected render")
        }
        try {
            val result: HashSet<Char> = receiver.toHashSet()
            println(result.map { it.code }.sorted())
            println(result.add('!'))
            println(result.contains('!'))
        } catch (_: IllegalArgumentException) {
            println("illegal capacity")
        } catch (failure: IllegalStateException) {
            println(failure.message)
        }
        println(trace)
    }
}

@Suppress("KSWIFTK-SEMA-DEPRECATED")
private fun caseKotlinTextSubSequenceEdgeCases() {
    // normal subSequence (delegates to substring)
    println("hello world".subSequence(6, 11))
    println("hello world".subSequence(0, 5))

    // empty result (start == end)
    println("hello".subSequence(2, 2))

    // single char
    println("hello".subSequence(1, 2))

    // whole string
    println("hi".subSequence(0, 2))

    // subSequence on empty string, start=0 end=0 OK
    println("".subSequence(0, 0))

    // out-of-range start: negative
    try {
        println("hello".subSequence(-1, 2))
    } catch (e: Throwable) {
        println("oob-subSequence-neg")
    }

    // out-of-range end beyond length
    try {
        println("hello".subSequence(0, 99))
    } catch (e: Throwable) {
        println("oob-subSequence-end")
    }

    // start > end
    try {
        println("hello".subSequence(3, 1))
    } catch (e: Throwable) {
        println("oob-subSequence-startgtend")
    }
}

fun edgeTextChunkedRender(value: CharSequence, size: Int): List<String> {
    return value.chunkedSequence(size).toList()
}

fun edgeTextChunkedRenderTransform(value: CharSequence, size: Int): List<String> {
    return value.chunkedSequence(size) { chunk -> "" + chunk + "!" }.toList()
}

private fun caseKotlinTextChunkedSequenceEdgeCases() {
    println("abcdef".chunkedSequence(2).toList())

    val text: CharSequence = "abcde"
    val chunks: kotlin.sequences.Sequence<String> = text.chunkedSequence(2)
    println(chunks.toList())

    println("".chunkedSequence(3).toList())
    println("abc".chunkedSequence(10).toList())

    val reusable = "abc".chunkedSequence(2)
    println(reusable.toList())
    val iterator = reusable.iterator()
    println(iterator.next())
    println(iterator.next())
    println(iterator.hasNext())
    try {
        iterator.next()
        println("unexpected")
    } catch (e: NoSuchElementException) {
        println("exhausted")
    }
}

fun edgeTextWindowedRender(value: CharSequence, size: Int, step: Int, partial: Boolean): List<String> {
    return value.windowedSequence(size, step, partial).toList()
}

private fun caseKotlinTextWindowedSequenceEdgeCases() {
    println(edgeTextWindowedRender("abcdef", 3, 2, false))
    println(edgeTextWindowedRender("abcdef", 3, 2, true))
    println(edgeTextWindowedRender("ab", 5, 1, false))
    println(edgeTextWindowedRender("ab", 5, 1, true))
    println("hello".windowedSequence(2, 1, false).toList())
}

fun edgeTextWindowedLengths(value: CharSequence): List<Int> {
    return value.windowedSequence(3, 2, true) { it.length }.toList()
}

fun edgeTextWindowedTagged(value: String): List<String> {
    return value.windowedSequence(size = 2, step = 1, partialWindows = false) { window -> "" + window + "!" }.toList()
}

private fun caseKotlinTextWindowedSequenceTransformEdgeCases() {
    println(edgeTextWindowedLengths("abcdef"))
    println("ab".windowedSequence(5, 1, true) { it.length }.toList())
    println(edgeTextWindowedTagged("hello"))
    class LazyWindowSlice(val text: String, private val events: MutableList<String>, private val failRender: Boolean) : CharSequence {
        override val length: Int get() = text.length
        override fun get(index: Int): Char = text[index]
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = text.subSequence(startIndex, endIndex)
        override fun toString(): String {
            events.add("render:$text")
            if (failRender) error("lazy:render")
            return text
        }
    }
    class LazyWindowText(var text: String, var failRender: Boolean = false) : CharSequence {
        val events = mutableListOf<String>()
        val lengths = mutableListOf<Int>()
        val slices = mutableListOf<LazyWindowSlice>()
        var failNextLength = false
        var failNextSlice = false
        override val length: Int
            get() {
                if (failNextLength) {
                    failNextLength = false
                    events.add("length:throw")
                    error("lazy:length")
                }
                val reported = if (lengths.isEmpty()) text.length else lengths.removeAt(0)
                events.add("length:$reported")
                return reported
            }
        override fun get(index: Int): Char = error("unexpected indexed read")
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence {
            events.add("slice:$startIndex:$endIndex")
            if (failNextSlice) { failNextSlice = false; error("lazy:slice") }
            val slice = LazyWindowSlice(text.substring(startIndex, endIndex), events, failRender)
            slices.add(slice)
            return slice
        }
    }
    for ((size, step, partial) in listOf(Triple(2, 1, false), Triple(3, 2, true), Triple(Int.MAX_VALUE, 1, true), Triple(9, 2, false))) {
        for (replacement in listOf("abc", "abcdef", "")) {
            val receiver = LazyWindowText("abcd", true)
            val sequence = receiver.windowedSequence(size, step, partial) { slice ->
                receiver.events.add("callback:${slice is LazyWindowSlice}:${slice === receiver.slices.last()}")
                slice.length
            }
            receiver.text = replacement
            val iterator = sequence.iterator()
            println(iterator.hasNext())
            println(iterator.hasNext())
            for (attempt in 0 until 6) {
                if (!iterator.hasNext()) break
                try { println(iterator.next()) }
                catch (_: IndexOutOfBoundsException) { println("lazy:index-error") }
                catch (error: IllegalStateException) { println(error.message) }
            }
            if (iterator.hasNext()) println("lazy:still-has-next")
            else try { iterator.next() } catch (_: NoSuchElementException) { println("lazy:done") }
            println(receiver.events)
        }
    }
    val changing = LazyWindowText("abcd")
    val changingSeq = changing.windowedSequence(3, 2, true) { it.length }
    changing.lengths.addAll(listOf(2, 1))
    println(changingSeq.iterator().next())
    println(changing.events)
    val callback = LazyWindowText("abcd")
    var calls = 0
    val callbackSeq = callback.windowedSequence(2, 1, true) { slice ->
        callback.events.add("callback:${slice is LazyWindowSlice}")
        if (calls++ == 0) error("lazy:callback")
        slice.length
    }
    val failed = callbackSeq.iterator()
    try { failed.next() } catch (error: IllegalStateException) { println(error.message) }
    println(failed.next())
    println(callbackSeq.iterator().next())
    println(callback.events)
    val rendered = LazyWindowText("abcd", true)
    val renderedIterator = rendered.windowedSequence(2, 2, true).iterator()
    try { renderedIterator.next() } catch (error: IllegalStateException) { println(error.message) }
    rendered.failRender = false
    println(renderedIterator.next())
    println(rendered.events)
    for (failLength in listOf(true, false)) {
        val receiver = LazyWindowText("abcd")
        val iterator = receiver.windowedSequence(2, 1, true) { it.length }.iterator()
        receiver.failNextLength = failLength
        receiver.failNextSlice = !failLength
        try { println(iterator.next()) } catch (error: IllegalStateException) { println(error.message) }
        try { println(iterator.next()) } catch (error: IllegalStateException) { println(error.message) }
        println(receiver.events)
    }
    val invalid = LazyWindowText("abcd")
    try { invalid.windowedSequence(0, 1, true) { error("unexpected callback") } }
    catch (error: IllegalArgumentException) { println(error.message) }
    println(invalid.events)
}

private fun caseStringBuilderAndStringChunkWindowZip() {
    val string = "abcde"
    val chars: CharSequence = StringBuilder("abcde")

    println(string.chunked(2))
    println(chars.chunked(2))
    println(string.chunked(2) { it.toString().uppercase() })
    println(chars.chunked(2) { it.toString().uppercase() })

    println(string.windowed(3, 2, true))
    println(chars.windowed(3, 2, true))
    println(string.windowed(3, 2, true) { it.length })
    println(chars.windowed(3, 2, true) { it.length })

    println(string.chunkedSequence(2).toList())
    println(chars.chunkedSequence(2).toList())
    println(string.chunkedSequence(2) { it.toString().uppercase() }.toList())
    println(chars.chunkedSequence(2) { it.toString().uppercase() }.toList())
    println(string.windowedSequence(3, 2, false).toList())
    println(chars.windowedSequence(3, 2, false).toList())
    println(string.windowedSequence(3, 2, true) { it.length }.toList())
    println(chars.windowedSequence(3, 2, true) { it.length }.toList())

    println(string.zip("XYZ"))
    println(chars.zip("XYZ"))
    println(string.zip("XYZ") { left, right -> "$left$right" })
    println(chars.zip("XYZ") { left, right -> "$left$right" })
    class ZipNextTraceText(var value: String) : CharSequence {
        val events = mutableListOf<String>()
        override val length: Int
            get() { events.add("length:${value.length}"); return value.length }
        override fun get(index: Int): Char {
            events.add("get:$index")
            return value[index]
        }
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = error("unexpected subsequence")
    }
    for (input in listOf("", "a", "abc", "\u0000\uD800\uDC00")) {
        val receiver = ZipNextTraceText(input)
        val plain = receiver.zipWithNext()
        println(plain.map { "${it.first.code}:${it.second.code}" })
        println("${plain === emptyList<Pair<Char, Char>>()}:${plain is MutableList<*>}:${receiver.events}")
        receiver.events.clear()
        val transformed = receiver.zipWithNext { a, b ->
            receiver.events.add("callback:${a.code}:${b.code}")
            a.code + b.code
        }
        println(transformed)
        println("${transformed === emptyList<Int>()}:${transformed is MutableList<*>}:${receiver.events}")
    }
    for (replacement in listOf("abcz", "a")) {
        val receiver = ZipNextTraceText("abc")
        try {
            println(receiver.zipWithNext { a, b ->
                receiver.events.add("callback:${a.code}:${b.code}")
                receiver.value = replacement
                a.code
            })
        } catch (_: IndexOutOfBoundsException) { println("zipNext:index-error") }
        println(receiver.events)
    }
    val zipNextFailure = ZipNextTraceText("ab")
    try {
        zipNextFailure.zipWithNext { a, b ->
            zipNextFailure.events.add("callback:${a.code}:${b.code}")
            error("zipNext:callback")
        }
    } catch (error: IllegalStateException) { println(error.message) }
    println(zipNextFailure.events)
    fun zipNextNonlocal(): String {
        "ab".zipWithNext { _, _ -> return "zipNext:nonlocal" }
        return "missed"
    }
    println(zipNextNonlocal())
    println(string.zipWithNext())
    println(chars.zipWithNext())
    println(string.zipWithNext { left, right -> "$left$right" })
    println(chars.zipWithNext { left, right -> "$left$right" })
    class ZipTraceText(var value: String, val label: String, val events: MutableList<String>) : CharSequence {
        override val length: Int
            get() { events.add("$label:length:${value.length}"); return value.length }
        override fun get(index: Int): Char {
            events.add("$label:get:$index")
            return value[index]
        }
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = error("unexpected subsequence")
    }
    for ((a, b) in listOf("abc" to "xy", "" to "z", "\u0000\uD800" to "\u0000\uDC00")) {
        val trace = mutableListOf<String>()
        val left = ZipTraceText(a, "left", trace)
        val right = ZipTraceText(b, "right", trace)
        println(left.zip(right).map { "${it.first.code}:${it.second.code}" })
        println(trace)
        trace.clear()
        println(left.zip(right) { x, y ->
            trace.add("callback:${x.code}:${y.code}")
            "${x.code}:${y.code}"
        })
        println(trace)
    }
    for (replacement in listOf("xyz", "")) {
        val trace = mutableListOf<String>()
        val left = ZipTraceText("ab", "left", trace)
        val right = ZipTraceText("xy", "right", trace)
        try {
            println(left.zip(right) { x, y ->
                trace.add("callback:${x.code}:${y.code}")
                right.value = replacement
                x
            }.map { it.code })
        } catch (_: IndexOutOfBoundsException) { println("zip:index-error") }
        println(trace)
    }
    val failureTrace = mutableListOf<String>()
    val failureLeft = ZipTraceText("ab", "left", failureTrace)
    val failureRight = ZipTraceText("xy", "right", failureTrace)
    try {
        failureLeft.zip(failureRight) { x, y ->
            failureTrace.add("callback:${x.code}:${y.code}")
            error("zip:callback")
        }
    } catch (error: IllegalStateException) { println(error.message) }
    println(failureTrace)
    class PlainZipText(var value: String, val tag: String, val trace: MutableList<String>) : CharSequence {
        var afterFirst: (() -> Unit)? = null
        override val length: Int
            get() { trace.add("$tag:length:${value.length}"); return value.length }
        override fun get(index: Int): Char {
            trace.add("$tag:get:$index")
            val ch = value[index]
            if (index == 0) afterFirst?.invoke()
            return ch
        }
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = error("unused")
    }
    for (replacement in listOf("xyz", "")) {
        val trace = mutableListOf<String>()
        val left = PlainZipText("ab", "left", trace)
        val right = PlainZipText("xy", "right", trace)
        left.afterFirst = { right.value = replacement }
        try {
            val pairs: List<Pair<Char, Char>> = left.zip(right)
            println(pairs.map { "${it.first.code}:${it.second.code}" })
        } catch (_: IndexOutOfBoundsException) { println("plain-zip:index-error") }
        println(trace)
        val single = PlainZipText("abc", "self", trace)
        trace.clear()
        single.afterFirst = { single.value = replacement }
        try {
            val pairs: List<Pair<Char, Char>> = single.zipWithNext()
            println(pairs.map { "${it.first.code}:${it.second.code}" })
        } catch (_: IndexOutOfBoundsException) { println("plain-zip-next:index-error") }
        println(trace)
    }
    val infixLeft: CharSequence = "ab"
    val infixRight: CharSequence = "xy"
    println(infixLeft zip infixRight)
    fun zipNonlocal(): String {
        infixLeft.zip(infixRight) { _, _ -> return "zip:nonlocal" }
        return "missed"
    }
    println(zipNonlocal())
}

private fun case_string_chunked_windowed_transform() {
    println("abcdefg".chunked(3) { it.length })
    println("abcde".windowed(3, 2, true) { it.length })

    println("".chunked(3) { it.length })
    println("".windowed(3, 1, true) { it.length })

    println("hi".chunked(100) { it.length })
    println("hi".windowed(100, 1, true) { it.length })

    println("abcde".windowed(3, 2, false) { it.length })

    val chars: CharSequence = "abcdefg"
    println(chars.chunked(3) { it.length })
    println(chars.windowed(3, 2, true) { it.length })

    println("abcde".windowed(size = 3, step = 2, partialWindows = true) { window -> window.length })

    // Trailing lambda with defaulted middle parameters skipped
    // (kotlinc: step = 1, partialWindows = false).
    println("hello".windowed(2) { it.length })
    println("hello".windowed(3, 2) { it.length })
    println(chars.windowed(2) { it.length })
    println(chars.windowed(3, 2) { it.length })
    println("hello".windowedSequence(2) { it.length }.toList())
    println("hello".windowedSequence(3, 2) { it.length }.toList())

    // Same defaulted calls with a String-backed CharSequence of length five.
    println("hello".windowed(3, 2, true) { it.length })
    val shortChars: CharSequence = "hello"
    println(shortChars.windowed(2) { it.length })
    println(shortChars.windowed(3, 2) { it.length })
    class WindowSlice(val content: String, private val events: MutableList<String>, private val failRender: Boolean) : CharSequence {
        override val length: Int
            get() = content.length
        override fun get(index: Int): Char = content[index]
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = content.subSequence(startIndex, endIndex)
        override fun toString(): String {
            events.add("render:$content")
            if (failRender) error("window:render")
            return content
        }
    }
    class WindowText(private val content: String, private val failRender: Boolean) : CharSequence {
        val events = mutableListOf<String>()
        val slices = mutableListOf<WindowSlice>()
        override val length: Int
            get() { events.add("length:${content.length}"); return content.length }
        override fun get(index: Int): Char = error("unexpected indexed read")
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence {
            events.add("slice:$startIndex:$endIndex")
            val slice = WindowSlice(content.substring(startIndex, endIndex), events, failRender)
            slices.add(slice)
            return slice
        }
    }
    for ((size, step, partial) in listOf(Triple(2, 1, false), Triple(3, 2, true), Triple(9, 1, true), Triple(9, 2, false))) {
        for (failRender in listOf(false, true)) {
            val receiver = WindowText("abcd", failRender)
            try {
                val result = receiver.windowed(size, step, partial) { slice ->
                    receiver.events.add("callback:${slice is WindowSlice}:${slice === receiver.slices.last()}")
                    slice
                }
                println(result.map { it.length })
                println(result.mapIndexed { index, slice -> slice === receiver.slices[index] })
            } catch (error: IllegalStateException) { println(error.message) }
            println(receiver.events)
        }
    }
    val failure = WindowText("abcd", false)
    try {
        failure.windowed(2, 1, true) { slice ->
            failure.events.add("callback:${slice is WindowSlice}")
            error("window:callback")
        }
    } catch (error: IllegalStateException) { println(error.message) }
    println(failure.events)
    for (failRender in listOf(false, true)) {
        val receiver = WindowText("abcd", failRender)
        try { println(receiver.windowed(2, 2, true)) }
        catch (error: IllegalStateException) { println(error.message) }
        println(receiver.events)
    }
    for ((size, step) in listOf(0 to 0, 0 to 1, 1 to -1, -2 to -2)) {
        val receiver = WindowText("abcd", false)
        try { receiver.windowed(size, step, true) { error("unexpected callback") } }
        catch (error: IllegalArgumentException) { println(error.message) }
        println(receiver.events)
    }
}

private fun dumpStringEdgeFixtureLines(prefix: String, values: List<String>) {
    println("$prefix:${values.joinToString("|")}")
}

private fun caseStringDelimitersAndLines() {
    println("hello".substringBefore("."))
    println("hello.world.kt".substringBefore("."))
    println("hello.world.kt".substringBeforeLast("."))
    println("nodelem".substringBefore(":"))

    println("hello".replaceFirstChar { 'H' })
    println("beta".replaceFirstChar { 'B' })
    println("".replaceFirstChar { 'X' })

    dumpStringEdgeFixtureLines("lines-empty", "".lines())
    dumpStringEdgeFixtureLines("lines-ascii", "a\nb\n".lines())
    dumpStringEdgeFixtureLines("lines-unicode", "こんにちは\n世界".lines())

    dumpStringEdgeFixtureLines("seq-empty", "".lineSequence().toList())
    dumpStringEdgeFixtureLines("seq-mixed", "a\r\nb\nc".lineSequence().toList())
    dumpStringEdgeFixtureLines("seq-head-tail", "\nalpha\n".lineSequence().toList())
}

// KSP-409: String collection conversions and iterator helpers are bundled Kotlin source.
private fun case_string_collection_conversions() {
    val text = "caba"
    println(text.toList().size)
    println(text.toMutableList().size)
    println(text.toCharArray().size)

    val destinationChars = charArrayOf('_', '_')
    for (offset in listOf(Int.MAX_VALUE, Int.MAX_VALUE - 1)) {
        try {
            "ab".toCharArray(destinationChars, destinationOffset = offset)
            println("unexpected destination success")
        } catch (_: IndexOutOfBoundsException) {
            println("destination bounds")
        }
        println(destinationChars.concatToString())
    }
    println("ab".toCharArray(destinationChars, destinationOffset = 2, startIndex = 2, endIndex = 2) === destinationChars)
    println("x".toCharArray(destinationChars, destinationOffset = 1) === destinationChars)
    println(destinationChars.concatToString())

    val destination = mutableListOf<Char>('!')
    text.toCollection(destination)
    println(destination.size)
    println(text.toSortedSet().size)

    var iterated = ""
    for (character in text) iterated += character
    println(iterated)

    println(text.asIterable().toList().size)
    println(text.asSequence().toList().size)
    println(text.withIndex().toList().size)

    println("".toMutableList().size)

    class RetryText(var value: String) : CharSequence {
        var failures = 1
        val events = mutableListOf<String>()
        override val length: Int
            get() { events.add("length:${value.length}"); return value.length }
        override fun get(index: Int): Char {
            events.add("get:$index")
            if (failures > 0) { failures--; error("iterator-read-failure") }
            return value[index]
        }
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = error("unused")
    }
    val retryText: CharSequence = RetryText("\u0000ab")
    val retryTrace = retryText as RetryText
    val retryIterator = retryText.iterator()
    val independentIterator = retryText.iterator()
    try { retryIterator.nextChar() }
    catch (error: IllegalStateException) { println(error.message) }
    println(retryIterator.hasNext())
    println(retryIterator.nextChar().code)
    println(independentIterator.nextChar().code)
    retryTrace.failures = 1
    try { retryIterator.next() }
    catch (error: IllegalStateException) { println(error.message) }
    println(retryIterator.hasNext())
    try { retryIterator.nextChar() }
    catch (_: IndexOutOfBoundsException) { println("iterator-exhausted") }
    retryTrace.value = "\u0000abcd"
    println(retryIterator.hasNext())
    println(retryIterator.nextChar().code)
    println(independentIterator.nextChar().code)
    println(retryTrace.events)
}

private fun case_string_decode_to_string() {
    val ascii = byteArrayOf(72, 101, 108, 108, 111)
    println(ascii.decodeToString())

    val hiraganaA = byteArrayOf((-29).toByte(), (-127).toByte(), (-126).toByte())
    println(hiraganaA.decodeToString())

    val sliceSource = "abcdef".encodeToByteArray()
    println(sliceSource.decodeToString(1, 4))
    println(sliceSource.decodeToString(0, sliceSource.size, true))

    val malformed = byteArrayOf((-61).toByte(), 40.toByte())
    println(malformed.decodeToString(0, malformed.size, false))
    try {
        println(malformed.decodeToString(0, malformed.size, true))
    } catch (e: Throwable) {
        println("caught")
    }

    try {
        println(ascii.decodeToString(-1, 1))
    } catch (e: Throwable) {
        println("bounds")
    }
    val bytes = byteArrayOf(65, 66, 67)
    for ((start, end) in listOf(-1 to 0, 0 to 4, 2 to 1, 4 to 3, 1 to -1, -1 to -2, -1 to 4, 5 to 4, 0 to 0, 3 to 3)) {
        for (strict in listOf(false, true)) {
            try {
                val decoded = if (strict) bytes.decodeToString(start, end, true) else bytes.decodeToString(start, end)
                println("decode:$start:$end:$strict:${decoded.length}")
            } catch (e: IndexOutOfBoundsException) {
                println("decode:$start:$end:$strict:bounds:${e.message}")
            } catch (e: IllegalArgumentException) {
                println("decode:$start:$end:$strict:argument:${e.message}")
            }
        }
    }
}

private fun case_match_group_index() {
    val r = Regex("(\\w+)-(\\w+)")
    val m = r.find("hello-world")
    println(m?.groups?.get(0)?.value)
    println(m?.groups?.get(1)?.value)
    println(m?.groups?.get(2)?.value)
}

private fun case_match_group_named() {
    val r = Regex("(?<year>\\d{4})-(?<month>\\d{2})-(?<day>\\d{2})")
    val m = r.find("2025-06-09")
    println(m?.groups?.get("year")?.value)
    println(m?.groups?.get("month")?.value)
    println(m?.groups?.get("day")?.value)
    try {
        println(m?.groups?.get("missing"))
    } catch (e: IllegalArgumentException) {
        println("invalid-name")
    }
}

private fun case_match_group_size() {
    val r = Regex("(\\w+)-(\\w+)-(\\w+)")
    val m = r.find("a-b-c")
    println(m?.groups?.size)
    val r2 = Regex("\\w+")
    val m2 = r2.find("hello")
    println(m2?.groups?.size)
}

private fun case_match_group_regex_constructor() {
    val r = Regex("\\w+")
    println(r.containsMatchIn("hello world"))
    println(r.matches("hello"))
}

private fun case_match_group_value_range() {
    val group = MatchGroup("capture", 2..5)
    println(group.value)
    println(group.range.first)
    println(group.range.last)
}

private var calls = 0

private fun nextText(): String {
    calls++
    return "BCDEFGHI"
}

private fun caseKuu1766StringEncodingDefaultIndices() {
    println(nextText().encodeToByteArray(4).decodeToString())
    println("calls:$calls")
    println("BCDEFGHI".encodeToByteArray(startIndex = 4).decodeToString())
    println("BCDEFGHI".encodeToByteArray(endIndex = 4).decodeToString())
    println("BCDEFGHI".encodeToByteArray(2, 6).decodeToString())
    println("BCDEFGHI".encodeToByteArray().decodeToString())
    println("BCDEFGHI".encodeToByteArray(startIndex = 8).size)
    println("".encodeToByteArray(startIndex = 0).size)
    println("".encodeToByteArray(endIndex = 0).size)
    println("Aé中Z".encodeToByteArray(1).decodeToString())
    println("Aé中Z".encodeToByteArray(endIndex = 3).decodeToString())
    println("A😀Z".encodeToByteArray(3).decodeToString())
    println("A😀Z".encodeToByteArray(endIndex = 3).decodeToString())
    try {
        "abc".encodeToByteArray(-1)
    } catch (e: IndexOutOfBoundsException) {
        println("negative-start")
    }
    try {
        "abc".encodeToByteArray(4)
    } catch (e: IllegalArgumentException) {
        println("past-end")
    }
    try {
        "abc".encodeToByteArray(endIndex = 4)
    } catch (e: IndexOutOfBoundsException) {
        println("invalid-end")
    }
    try {
        "abc".encodeToByteArray(2, 1)
    } catch (e: IllegalArgumentException) {
        println("reversed-range")
    }
    try {
        "abc".encodeToByteArray(endIndex = -1)
    } catch (e: IllegalArgumentException) {
        println("negative-end")
    }
    try {
        "abc".encodeToByteArray(5, 4)
    } catch (e: IndexOutOfBoundsException) {
        println("outside-before-reversed")
    }
    try {
        "abc".encodeToByteArray(-1, -2)
    } catch (e: IndexOutOfBoundsException) {
        println("negative-before-reversed")
    }
}

private fun case_string_encode_charset() {
    // encodeToByteArray() — always UTF-8
    val utf8 = "Hello".encodeToByteArray()
    println(utf8.size)

    // toByteArray with Charsets
    val utf8Explicit = "Hello".toByteArray(Charsets.UTF_8)
    println(utf8Explicit.size)

    val ascii = "Hello".toByteArray(Charsets.US_ASCII)
    println(ascii.size)

    val iso = "Hello".toByteArray(Charsets.ISO_8859_1)
    println(iso.size)

    val utf16 = "Hello".toByteArray(Charsets.UTF_16)
    println(utf16.size)

    val utf16be = "Hello".toByteArray(Charsets.UTF_16BE)
    println(utf16be.size)

    val utf16le = "Hello".toByteArray(Charsets.UTF_16LE)
    println(utf16le.size)

    // Verify content: ASCII "A" in UTF-8 is [65]
    val a = "A".toByteArray(Charsets.UTF_8)
    println(a[0])
}

private fun case_string_encoding() {
    // toByteArray() default (UTF-8)
    val defaultBytes = "hello".toByteArray()
    println(defaultBytes.size)

    // toByteArray(Charsets.UTF_8)
    val utf8Bytes = "hello".toByteArray(Charsets.UTF_8)
    println(utf8Bytes.size)

    // toByteArray(Charsets.ISO_8859_1)
    val isoBytes = "hello".toByteArray(Charsets.ISO_8859_1)
    println(isoBytes.size)

    // toByteArray(Charsets.UTF_16) — includes BOM (2 bytes) + 2 bytes per char = 12 bytes for "hello"
    val utf16Bytes = "hello".toByteArray(Charsets.UTF_16)
    println(utf16Bytes.size)

    // Round-trip: String(ByteArray, Charset) decodes bytes back to string
    val bytes = "hello".toByteArray(Charsets.UTF_8)
    val decoded = String(bytes, Charsets.UTF_8)
    println(decoded)

    // Round-trip equality
    println("hello" == decoded)

    // toByteArray().size for ASCII
    val sizeCheck = "hello".toByteArray().size
    println(sizeCheck)

    // Verify byte values of ASCII "A" in UTF-8
    val aBytes = "A".toByteArray(Charsets.UTF_8)
    println(aBytes[0])

    // ISO-8859-1 byte values are same as UTF-8 for ASCII
    val isoA = "A".toByteArray(Charsets.ISO_8859_1)
    println(isoA[0])
}

private fun case_string_first_last_single() {
    println("hello".first())
    println("hello".last())
    println("x".single())
    println("".firstOrNull())
    println("".lastOrNull())
    println("".singleOrNull())
    try {
        println("".first())
    } catch (e: NoSuchElementException) {
        println("first empty: ${e.message}")
    }
    try {
        println("ab".single())
    } catch (e: IllegalArgumentException) {
        println("single many: ${e.message}")
    }
}

private fun case_string_firstnotnullof() {
    val s = "a1b2c3"

    println(s.firstNotNullOf { c -> if (c.isDigit()) c.digitToInt() else null })
    println(s.firstNotNullOfOrNull { c -> if (c.isDigit()) c.digitToInt() else null })
    println(s.firstNotNullOfOrNull { c -> if (c.isUpperCase()) c else null })

    try {
        s.firstNotNullOf { c -> if (c.isUpperCase()) c else null }
    } catch (e: NoSuchElementException) {
        println("firstNotNullOf none: ${e.message}")
    }
    class FirstNotNullText(var value: String) : CharSequence {
        val events = mutableListOf<String>()
        override val length: Int
            get() { events.add("length:${value.length}"); return value.length }
        override fun get(index: Int): Char {
            events.add("get:$index")
            return value[index]
        }
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = error("unexpected subsequence")
    }
    for (input in listOf("", "abz", "\u0000\uD800\uDC00", "zzz")) {
        for (required in listOf(true, false)) {
            val receiver = FirstNotNullText(input)
            val transform: (Char) -> Int? = { c ->
                receiver.events.add("transform:${c.code}")
                if (c == 'z' || c.code == 0) c.code else null
            }
            try {
                val result: Int? = if (required) receiver.firstNotNullOf(transform) else receiver.firstNotNullOfOrNull(transform)
                println(result)
            } catch (e: NoSuchElementException) { println("missing:${e.message}") }
            println(receiver.events)
        }
    }
    for (replacement in listOf("abz", "a", "")) {
        for (required in listOf(true, false)) {
            val receiver = FirstNotNullText("ab")
            var calls = 0
            val transform: (Char) -> String? = { c ->
                receiver.events.add("transform:${c.code}")
                if (calls++ == 0) receiver.value = replacement
                if (c == 'z') c.toString() else null
            }
            try {
                println(if (required) receiver.firstNotNullOf(transform) else receiver.firstNotNullOfOrNull(transform))
            } catch (e: NoSuchElementException) { println("missing:${e.message}") }
              catch (_: IndexOutOfBoundsException) { println("firstNotNullOf:index-error") }
            println(receiver.events)
        }
    }
    for (required in listOf(true, false)) {
        val receiver = FirstNotNullText("ab")
        val transform: (Char) -> Int? = { c ->
            receiver.events.add("transform:${c.code}")
            if (c == 'b') error("firstNotNullOf:callback")
            null
        }
        try { if (required) receiver.firstNotNullOf(transform) else receiver.firstNotNullOfOrNull(transform) }
        catch (e: IllegalStateException) { println("${e.message}:${receiver.events}") }
    }
    val result: Pair<Char, Int> = "ab".firstNotNullOf { c -> if (c == 'a') c to c.code else null }
    println(result)
    val zero: Char? = "\u0000a".firstNotNullOfOrNull { c -> if (c.code == 0) c else null }
    println(zero?.code)
    fun firstNotNullOfNonlocal(): String {
        "ab".firstNotNullOf<Int> { if (it == 'b') return "firstNotNullOf:return"; null }
        return "missed"
    }
    fun firstNotNullOfOrNullNonlocal(): String {
        "ab".firstNotNullOfOrNull<Int> { if (it == 'b') return "firstNotNullOfOrNull:return"; null }
        return "missed"
    }
    println(firstNotNullOfNonlocal())
    println(firstNotNullOfOrNullNonlocal())
}

private fun case_string_format_byte_short_hex() {
    val b: Byte = -29
    val bm: Byte = -1
    val bp: Byte = 0x7f
    val sm: Short = -1
    val sn: Short = -30000
    val sp: Short = 0x7fff
    val im: Int = -29
    val lm: Long = -29L

    // JVM Formatter masks %x/%o to the boxed type's own width:
    // Byte -> 8 bits, Short -> 16 bits, Int -> 32 bits, Long -> 64 bits.
    println("%x".format(b))
    println("%02x".format(b))
    println("%04x".format(bm))
    println("%X".format(bm))
    println("%x".format(bp))
    println("%08x".format(bm))
    println("%5x".format(bm))
    println("%-8x|".format(bm))
    println("%#x".format(bm))
    println("%#o".format(bm))
    println("%x".format(Byte.MIN_VALUE))
    println("%o".format(Byte.MIN_VALUE))
    println("%o".format(bm))

    println("%x".format(sm))
    println("%02x".format(sn))
    println("%04x".format(sm))
    println("%X".format(sp))
    println("%08x".format(sm))
    println("%x".format(Short.MIN_VALUE))
    println("%o".format(sm))

    println("%x".format(im))
    println("%04x".format(im))
    println("%x".format(lm))
    println("%016x".format(-1L))
    println("%o".format(im))
    println("%o".format(lm))

    // %d keeps the signed value (no masking).
    println("%d".format(b))
    println("%d".format(bm))
    println("%d".format(sm))
    println("%05d".format(b))
    println("%(d".format(b))
    println("%d".format(200.toByte()))

    // Companion-object call form and argument indexing.
    println(String.format("%02x", bm))
    println("%1\$x %1\$x".format(bm))
    println("%2\$x %1\$x".format(bm, sm))
    println("%x %<X".format(bm))
    println("%02x %04x %08x %016x".format(bm, sm, im, -1L))
    println("%5.3s-%02x".format("abcdef", b))
}

private fun caseKuu2020StringFormatLocaleExtension() {
    val locale = Locale("en", "US")
    val nullableLocale: Locale? = null
    println("literal".format(Locale("en")))
    println("%s".format(Locale("en"), "x"))
    println("%s".format(nullableLocale, "nullable"))
    println("%s|%s".format(locale, "a", "b"))
    println("%s".format(null, "null"))
    println("%s".format("a"))
    println("%s|%s".format("a", "b"))
    println(String.format(locale, "%s", "companion"))
    println('a'.uppercase(locale))
    val erased: Any = locale
    println(erased === locale)
}

private fun caseLocaleToStringRepresentations() {
    println(java.util.Locale("en", "US"))
    println(java.util.Locale("tr", "TR"))
    println(java.util.Locale("EN", "us").toString())
    println(java.util.Locale("en", "").toString())
    println(java.util.Locale("", "us").toString())
    println("root=[${java.util.Locale("", "")}]")
    println(java.util.Locale("EN").toString())
    println(java.util.Locale("en_US").toString())
    println(java.util.Locale("en_US", "gb").toString())

    val locale: Any = java.util.Locale("en", "US")
    val nullable: Any? = java.util.Locale("tr", "TR")
    println(locale)
    println(locale.toString())
    println(nullable.toString())
    println("locale=$locale")
    println(listOf(locale, nullable))
    println(listOf(locale, nullable).joinToString("|"))
    println("%s".format(locale))
}

private fun case_string_format_hash_hex_datetime() {
    println(String.format("%h", "abc"))
    println(String.format("%h %h", "abc", null))
    println(String.format("%H", "abc"))
    println(String.format("%8h", "abc"))
    println(String.format("%a", 1.5))
    println(String.format("%s %h", 42, 42))
    println(String.format("%tQ", 1700000000123L))
    println(String.format("%ts", 1700000000123L))
}

private fun case_string_format_previous_arg() {
    println(String.format("%s %<s", "x"))
    println(String.format("%d|%03d|%<d", 7, 8))
    println(String.format("%1\$s %<s", "a"))
    println("%s %s %<s %<s".format("a", "b", "c"))
    println("%s %<s %s".format("a", "b"))
    println("%2\$s %s %<s".format("a", "b", "c"))
    println("%d %<05d %<d".format(42))
    println("%s %<d".format(7))
    println("%s|%<5s|%-<5s".format("x"))
    println("%s %2\$<s".format("a", "b"))
}

private fun case_string_get_or_null() {
    val s = "hello"
    println(s.getOrNull(0))   // h
    println(s.getOrNull(4))   // o
    println(s.getOrNull(5))   // null
    println(s.getOrNull(-1))  // null
}

private class StringNeedleContainsText(
    private val text: String,
    private val trace: StringBuilder,
    private val mode: Int = 0
) : CharSequence {
    private var reads = 0
    override val length: Int get() {
        reads++
        trace.append("length$reads;")
        if (mode == 1 && reads == 2) return 0
        if (mode == 2 && reads == 2) error("length-stop")
        return text.length
    }
    override fun get(index: Int): Char {
        trace.append("get$index;")
        if (mode == 3) error("get-stop")
        return text[index]
    }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence =
        text.subSequence(startIndex, endIndex)
    override fun toString(): String = error("render-stop")
}

private fun case_string_ignore_case_final_sigma() {
    println("ς".startsWith("σ", ignoreCase = true))
    println("ς".endsWith("σ", ignoreCase = true))
    println("aςb".indexOf("σ", ignoreCase = true))
    println("aςb".lastIndexOf("σ", ignoreCase = true))
    val supplementarySearch = "x\uD801\uDC00\uD801\uDC28y"
    println(supplementarySearch.indexOf("\uD801\uDC28", ignoreCase = true))
    println(supplementarySearch.lastIndexOf("\uD801\uDC00", ignoreCase = true))
    println(supplementarySearch.indexOf("\uD801\uDC28", startIndex = 2, ignoreCase = true))
    println(supplementarySearch.lastIndexOf("\uD801\uDC28", startIndex = 2, ignoreCase = true))
    println(supplementarySearch.indexOf("\uD801\uDC28", ignoreCase = false))
    println(supplementarySearch.indexOf("\uD801", startIndex = 2, ignoreCase = true))
    println("x\uD801\uDC00\uD801".contains("\uD801\uDC28", ignoreCase = true))
    val indexedSupplementary: CharSequence = StringBuilder("x\uD801\uDC00")
    println(indexedSupplementary.indexOf("\uD801\uDC28", ignoreCase = true))
    println("ς".contentEquals("σ", ignoreCase = true))
    println("ς".equals("σ", ignoreCase = true))
    println("ς".compareTo("σ", ignoreCase = true))

    val trace = StringBuilder()
    val source: CharSequence = StringNeedleContainsText("aBc", trace)
    val needle: CharSequence = "bc"
    println(source.contains(needle, ignoreCase = true))
    println(trace.toString())
    trace.clear()
    val empty: CharSequence = ""
    println(empty in source)
    println(trace.toString())
    trace.clear()
    println(source.contains("abcd"))
    println(trace.toString())
    trace.clear()
    val drift: CharSequence = StringNeedleContainsText("abc", trace, 1)
    println(drift.contains("c"))
    println(trace.toString())
    trace.clear()
    val failingLength: CharSequence = StringNeedleContainsText("abc", trace, 2)
    try { println(failingLength.contains("c")) }
    catch (e: IllegalStateException) { println(e.message) }
    println(trace.toString())
    trace.clear()
    val failingGet: CharSequence = StringNeedleContainsText("abc", trace, 3)
    try { println(failingGet.contains("a")) }
    catch (e: IllegalStateException) { println(e.message) }
    println(trace.toString())
}

private fun case_string_indexofany() {
    val text: CharSequence = "Kotlin"
    println(text.indexOfAny(charArrayOf('t', 'x'), 0, false))
    println(text.indexOfAny(charArrayOf('k'), 0, true))
    println("abc".indexOfAny(charArrayOf('x'), 0, false))
    println("abc".indexOfAny(charArrayOf('a'), 5, false))
    println("abc".indexOfAny(charArrayOf('B'), 0, true))
    println(text.indexOfAny(listOf("lin", "zz"), 0, false))
    println(text.indexOfAny(listOf("ko"), 0, true))
    println("abc".indexOfAny(listOf("x", "bc"), 0, false))
    println("abc".indexOfAny(listOf(""), 2, false))
    println("abc".indexOfAny(listOf("a"), 5, false))
}

private fun case_string_intern() {
    val a = "he" + "llo"
    println(a.intern() == "hello")
    println("already".intern() == "already")
}

private class FixedLength : CharSequence {
    override val length: Int get() = 7
    override fun get(index: Int): Char = 'x'
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = this
}

private fun String.length(): Int = 42
private fun stringLength(value: String): Int = value.length
private fun sequenceLength(value: CharSequence): Int = value.length
private fun nullableLength(value: String?): Int? = value?.length

// Keep runtime-produced BMP scalar length observations separately from literal length.
private fun caseRuntimeProducedNonAsciiStringLength() {
    println("\u00c9".length)
    println("\u00c9".lowercase().length)
    println("  \u00e9\u00e9  ".trim().length)
}

private fun caseLengthPropertyPreservesReceiverDispatch() {
    val text = "a😀"
    println(stringLength(text))
    println(sequenceLength(text))
    println(sequenceLength(FixedLength()))
    println(nullableLength(text))
    println(nullableLength(null))
    println(text.length())
}

private fun caseCodegenRuntimeBuiltStringCastToCharSequence() {
    val concatenated = "he" + "llo"
    println((concatenated as CharSequence) === concatenated)
    println((concatenated as? CharSequence) != null)
    println((42 as? CharSequence) == null)
}

private fun case_string_lastindexofany() {
    val text: CharSequence = "Kotlin"
    println(text.lastIndexOfAny(charArrayOf('t', 'o'), 5, false))
    println(text.lastIndexOfAny(charArrayOf('k'), 5, true))
    println("abca".lastIndexOfAny(charArrayOf('a'), 2, false))
    println("abc".lastIndexOfAny(charArrayOf('x'), 2, false))
    println("abc".lastIndexOfAny(charArrayOf('C'), 2, true))
    println("abc".lastIndexOfAny(charArrayOf('a'), -1, false))
    println(text.lastIndexOfAny(listOf("ot", "li"), 5, false))
    println(text.lastIndexOfAny(listOf("KO"), 5, true))
    println("abc".lastIndexOfAny(listOf("x", "bc"), 2, false))
    println("abc".lastIndexOfAny(listOf(""), 5, false))
    println("abc".lastIndexOfAny(listOf(""), 2, false))
    println("abc".lastIndexOfAny(listOf("a"), -1, false))
}

private fun case_string_linesequence_lazy() {
    // Test lazy semantics of lineSequence()
    // lineSequence() should be lazy - lines are computed only when consumed

    val largeText = "line1\nline2\nline3\nline4\nline5"

    // Test 1: Take only first element - should not compute all lines
    val firstLine = largeText.lineSequence().first()
    println("First line: $firstLine")

    // Test 2: Take only first 2 elements - should be efficient
    val firstTwoLines = largeText.lineSequence().take(2).toList()
    println("First two lines: $firstTwoLines")

    // Test 3: Compare with lines() which computes all lines immediately
    val allLines = largeText.lines()
    println("All lines: $allLines")

    // Test 4: Empty string handling
    val emptySequence = "".lineSequence()
    println("Empty sequence first: ${emptySequence.firstOrNull()}")
    println("Empty sequence toList: ${emptySequence.toList()}")

    // Test 5: Single line without newline
    val singleLine = "single line"
    println("Single line sequence: ${singleLine.lineSequence().toList()}")
    println("Single line lines: ${singleLine.lines()}")
}

// STDLIB-STRING-????: String materialization basics (toList / toCharArray / withIndex).
private fun case_string_materialization() {
    println("abc".toList())
    println("abc".toCharArray()[0])
    println("ab".withIndex().toList())
}

private fun case_string_replace_first_char_char_sequence() {
    println("hello".replaceFirstChar { it.uppercase() })
    println("hello".replaceFirstChar { it.uppercaseChar() })
    println("hello".replaceFirstChar(Char::titlecase))

    // KUU-654: Char.lowercase()/uppercase() return String, so they must bind to
    // replaceFirstChar((Char) -> CharSequence).
    println("aBc".replaceFirstChar { it.lowercase() })
    println("aBc".replaceFirstChar { it.uppercase() })
    println("".replaceFirstChar { it.lowercase() })
    println("x".replaceFirstChar { "YY" })
    println("aBc".replaceFirstChar { it.lowercaseChar() })
    println("aBc".replaceFirstChar { it.uppercaseChar() })
}

private fun case_string_replace_first_range() {
    // replaceFirst
    println("abcabc".replaceFirst("abc", "X"))
    println("hello".replaceFirst("l", "L"))

    // replaceRange(range) — IntRange, inclusive end
    println("hello".replaceRange(0..2, "HE"))
    println("kotlin".replaceRange(1..4, "ava"))

    // replaceRange(startIndex, endIndex) — exclusive end (STDLIB-TEXT-FN-062)
    println("hello".replaceRange(0, 3, "HE"))
    println("kotlin".replaceRange(1, 5, "ava"))
}

private fun case_string_sequence_bool() {
    println("hello".asSequence().toList())
    println("a".singleOrNull())
    println("ab".singleOrNull())
    println("".singleOrNull())
    println("true".toBooleanStrict())
    println("false".toBooleanStrict())
    try { "yes".toBooleanStrict() } catch (e: IllegalArgumentException) { println("caught: ${e.message}") }
    for (input in listOf("true", "false", "TRUE", "False", "", " true", "false ", "ｔｒｕｅ")) {
        println(input.toBooleanStrictOrNull())
        try { println(input.toBooleanStrict()) } catch (e: IllegalArgumentException) { println("caught: ${e.message}") }
    }
}

private fun case_string_single_predicate_early_exit() {
    var calls = 0
    val failure = runCatching { "abacad".single { calls++; it == 'a' } }.exceptionOrNull()
    println("${failure?.javaClass?.simpleName} ${failure?.message} $calls")

    calls = 0
    println("${"abacad".singleOrNull { calls++; it == 'a' }} $calls")

    calls = 0
    println("${"xyz".single { calls++; it == 'y' }} $calls")

    calls = 0
    println("${"xyz".singleOrNull { calls++; it == 'q' }} $calls")

    val missing = runCatching { "xyz".single { it == 'q' } }.exceptionOrNull()
    println("${missing?.javaClass?.simpleName} ${missing?.message}")

    calls = 0
    val cs: CharSequence = StringBuilder("abacad")
    println("${cs.singleOrNull { calls++; it == 'a' }} $calls")
}

private fun case_string_split() {
    println("a,b,c".split(","))
    println("a,b,c,d".split(",", limit = 2))
    println("aXbxc".split("x", ignoreCase = true))
    println("aXbxc".split("x", ignoreCase = true, limit = 2))
    println("a,b,c".splitToSequence(",").toList())
    println("abc".split(""))
    println("abc".splitToSequence("").toList())
    println("abc".split("", limit = 2))
    println("abc".split("", ignoreCase = true))
    fun observeSplitLimit(label: String, action: () -> Any?) {
        try {
            println("$label accepted=" + action())
        } catch (failure: IllegalArgumentException) {
            println("$label:" + failure.message)
        } catch (failure: Throwable) {
            println("$label unexpected=" + failure.message)
        }
    }
    val chars: CharSequence = StringBuilder("a,b,c")
    observeSplitLimit("fixed") { "a,b,c".split(",", limit = -1) }
    observeSplitLimit("fixed-ignore-case") { "aXbxc".split("x", ignoreCase = true, limit = -2) }
    observeSplitLimit("fixed-empty") { "abc".split("", limit = Int.MIN_VALUE) }
    observeSplitLimit("char") { "a,b,c".split(',', limit = -1) }
    observeSplitLimit("multi-string") { "a,b;c".split(",", ";", limit = -2) }
    observeSplitLimit("char-sequence") { chars.split(",", limit = -1) }
    observeSplitLimit("char-sequence-char") { chars.split(',', limit = -2) }
    // Negative lazy-sequence limits are rejected at creation, not iteration.
    observeSplitLimit("sequence") { "a,b,c".splitToSequence(",", limit = -1); "created" }
    observeSplitLimit("char-sequence-sequence") { chars.splitToSequence(',', limit = -2); "created" }
}

private fun trimMarginLexical(s: String): String {
    fun String.trimMargin(marginPrefix: String): String = "lexical:" + marginPrefix
    return s.trimMargin(marginPrefix = "!")
}
private fun trimMarginGeneric(s: String): String {
    fun <T> String.trimMargin(value: T): String = "generic"
    return s.trimMargin<Int>(1)
}
private fun caseTrimMarginOverloadResolution() {
    val raw = "\n  |first\n  |second\n"
    val absent: String? = null
    println(raw.trimMargin())
    println("\n  >yes\n".trimMargin(marginPrefix = ">"))
    println(absent?.trimMargin())
    println(trimMarginLexical(raw))
    println(trimMarginGeneric(raw))
}

private fun case_string_substring_slice_range() {
    // substring(startIndex)
    println("hello".substring(2))
    println("hello".substring(0))
    println("hello".substring(5) + "|")

    // substring(startIndex, endIndex)
    println("hello".substring(1, 3))
    println("hello".substring(0, 5))
    println("hello".substring(2, 2) + "|")


    @Suppress("DEPRECATION")
    run {
        // subSequence delegates to substring; toString() keeps kotlinc parity
        // because the stdlib subSequence returns CharSequence (no CharSequence.plus).
        println("hello".subSequence(1, 3).toString())
        println("hello".subSequence(2, 2).toString() + "|")
    }

    // Structural String has its own IntRange overload, including named and empty ranges.
    println("hello".substring(range = 1..3))
    println("hello".substring(1 until 1) + "|")
    val maybe: String? = "hello"
    println(maybe?.substring(0..1))

    // Range subSequence uses the CharSequence extension, including lexical shadowing.
    println("hello".subSequence(range = 1..3))
    println("hello".subSequence(1 until 1).toString() + "|")
    val missing: String? = null
    println(missing?.subSequence(0..1))
    run {
        fun String.subSequence(range: IntRange): CharSequence = "lexical:" + range.first
        println("hello".subSequence(1..2))
    }

    // slice(IntRange)
    println("hello".slice(1..3))
    println("hello".slice(0 until 2))
    println("hello".slice(1 until 1) + "|")

    // slice(Iterable<Int>)
    println("hello".slice(listOf(0, 2, 4)))
    println("hello".slice(listOf<Int>()) + "|")
    for (mode in listOf("empty", "indices", "size-throws", "iterator-throws", "bad-index")) {
        val trace = StringBuilder()
        val values = when (mode) {
            "empty" -> emptyList<Int>()
            "bad-index" -> listOf(0, 9)
            else -> listOf(2, 0, 2)
        }
        val indices: Iterable<Int> = object : Collection<Int> by values {
            override val size: Int
                get() {
                    trace.append("S;")
                    if (mode == "size-throws") throw IllegalStateException("size")
                    return values.size
                }
            override fun iterator(): Iterator<Int> {
                trace.append("I;")
                if (mode == "empty" || mode == "iterator-throws") throw IllegalStateException("iterator")
                val cursor = values.iterator()
                return object : Iterator<Int> {
                    override fun hasNext(): Boolean { trace.append("H;"); return cursor.hasNext() }
                    override fun next(): Int { trace.append("N;"); return cursor.next() }
                }
            }
        }
        try {
            println("hello".slice(indices) + "|")
        } catch (e: IllegalStateException) {
            println(e.message)
        } catch (_: IndexOutOfBoundsException) {
            println("bounds")
        }
        println(trace.toString())
    }
    var calls = 0
    val once: Iterable<Int> = object : Iterable<Int> {
        override fun iterator(): Iterator<Int> {
            calls += 1
            if (calls > 1) error("second iterator")
            return listOf(2, 0, 2).iterator()
        }
    }
    println("hello".slice(once))
    println(calls)

    // removeRange
    println("hello".removeRange(1, 3))
    println("hello".removeRange(1..2))
    println("hello".removeRange(2, 2))

    // replaceRange
    println("hello".replaceRange(1, 3, "XY"))
    println("hello".replaceRange(1..2, "XY"))
    println("hello".replaceRange(2, 2, "Z"))
    val replacement: CharSequence = StringBuilder("XY")
    println("hello".replaceRange(1, 3, replacement))

    // empty string
    println("".substring(0) + "|")
    println("".slice(0 until 0) + "|")

    // BMP Unicode (each character is a single UTF-16 code unit)
    val u = "こんにちは"
    println(u.substring(1, 3))
    println(u.slice(1..2))
    println(u.removeRange(1, 3))
    println(u.replaceRange(1, 3, "X"))

    // invalid indices throw IndexOutOfBoundsException
    try {
        "hello".substring(-1)
    } catch (e: IndexOutOfBoundsException) {
        println("substring negative ioobe")
    }
    try {
        "hello".substring(0, 10)
    } catch (e: IndexOutOfBoundsException) {
        println("substring endGtLength ioobe")
    }
    try {
        "hello".substring(3, 1)
    } catch (e: IndexOutOfBoundsException) {
        println("substring startGtEnd ioobe")
    }
    try {
        "hello".slice(listOf(0, 9))
    } catch (e: IndexOutOfBoundsException) {
        println("slice index ioobe")
    }

    // chaining
    println("hello world".substring(0, 5).slice(1..3))
    println("hello world".substring(6).removeRange(0, 2))
}

private fun case_string_tobytearray() {
    // Basic encodeToByteArray
    val abc = "abc".encodeToByteArray()
    println(abc.size)
    println(abc[0])
    println(abc[1])
    println(abc[2])

    // Empty string
    val empty = "".encodeToByteArray()
    println(empty.size)

    // ASCII printable characters
    val hello = "hello".encodeToByteArray()
    println(hello.size)
    println(hello.joinToString(","))

    // Digits
    val digits = "0123456789".encodeToByteArray()
    println(digits.size)
    println(digits[0])
    println(digits[9])

    // Special ASCII characters
    val special = "!@#".encodeToByteArray()
    println(special.size)
    println(special[0])
    println(special[1])
    println(special[2])

    // Newline and tab
    val whitespace = "\n\t\r".encodeToByteArray()
    println(whitespace.size)
    println(whitespace[0])
    println(whitespace[1])
    println(whitespace[2])

    // Multi-byte UTF-8 (2-byte: e.g. ñ = C3 B1)
    val twoByte = "\u00F1".encodeToByteArray()
    println(twoByte.size)
    println(twoByte[0])
    println(twoByte[1])

    // Multi-byte UTF-8 (3-byte: e.g. あ = E3 81 82)
    val threeByte = "あ".encodeToByteArray()
    println(threeByte.size)
    println(threeByte[0])
    println(threeByte[1])
    println(threeByte[2])

    // Multi-byte UTF-8 (4-byte: e.g. 𝄞 U+1D11E)
    val fourByte = "\uD834\uDD1E".encodeToByteArray()
    println(fourByte.size)
    println(fourByte[0])
    println(fourByte[1])
    println(fourByte[2])
    println(fourByte[3])

    // Mixed ASCII and multi-byte
    val mixed = "aあb".encodeToByteArray()
    println(mixed.size)

    // encodeToByteArray with startIndex and endIndex
    val partial = "Hello, World!".encodeToByteArray(0, 5)
    println(partial.size)
    println(partial.joinToString(","))

    // encodeToByteArray partial from middle
    val mid = "Hello, World!".encodeToByteArray(7, 12)
    println(mid.size)
    println(mid.joinToString(","))

    // encodeToByteArray with same start and end (empty result)
    val emptySlice = "Hello".encodeToByteArray(2, 2)
    println(emptySlice.size)

    // encodeToByteArray full range
    val full = "Hi".encodeToByteArray(0, 2)
    println(full.size)
    println(full.joinToString(","))

    // toByteArray alias
    val tba = "abc".toByteArray()
    println(tba.size)
    println(tba[0])

    // Verify encodeToByteArray and toByteArray produce same result
    val s = "test"
    val a = s.encodeToByteArray()
    val b = s.toByteArray()
    println(a.size == b.size)
    println(a.contentEquals(b))

    // String with null byte
    val withNull = "a\u0000b".encodeToByteArray()
    println(withNull.size)
    println(withNull[0])
    println(withNull[1])
    println(withNull[2])

    // Longer string
    val long = "The quick brown fox jumps over the lazy dog".encodeToByteArray()
    println(long.size)
}

private fun case_string_to_list_receivers() {
    // String literal receiver and Char collection representation.
    println("hello".toList())
    println("hello".toList().toSet().sorted())
    println("hello".toList().associateWith { it.code })
    println("hello".groupBy { it }.mapValues { it.value.size })
    class GroupText(var value: String) : CharSequence {
        val events = mutableListOf<String>()
        override val length: Int
            get() { events.add("length:${value.length}"); return value.length }
        override fun get(index: Int): Char {
            events.add("get:$index")
            return value[index]
        }
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = error("unused")
    }
    for (scenario in listOf("", "\u0000ab", "ab")) {
        for (transform in listOf(false, true)) {
            val receiver: CharSequence = GroupText(scenario)
            val trace = receiver as GroupText
            val selector: (Char) -> Int = { ch ->
                trace.events.add("key:${ch.code}")
                if (ch == 'a') trace.value = "abc"
                ch.code % 2
            }
            if (transform) {
                val grouped = receiver.groupBy(selector) { ch ->
                    trace.events.add("value:${ch.code}")
                    ch.code
                }
                println(grouped)
            } else {
                val grouped = receiver.groupBy(selector)
                println(grouped.mapValues { entry -> entry.value.map { it.code } })
            }
            println(trace.events)
        }
    }
    val failing: CharSequence = GroupText("abc")
    val trace = failing as GroupText
    try {
        failing.groupBy({ ch -> trace.events.add("key:${ch.code}"); ch.code % 2 }) { ch ->
            trace.events.add("value:${ch.code}")
            if (ch == 'b') error("group-value-failure")
            ch.code
        }
    } catch (error: IllegalStateException) { println(error.message) }
    println(trace.events)
    val source = mutableMapOf('h' to 1, 'i' to 2)
    val viaEntries = mutableMapOf<Char, Int>()
    for (entry in source.entries) {
        viaEntries[entry.key] = entry.value
    }
    println(viaEntries)

    // empty string yields an empty list
    println("".toList())

    // CharSequence receiver resolves to the same conversion
    val cs: CharSequence = "abc"
    println(cs.toList())
}

private fun caseKuu1259NumericUnaryMemberCalls() {
    println("[kuu1259_numeric_unary_member_calls]")
    val b: Byte = (-128).toByte()
    println(b.unaryPlus())
    println(b.unaryMinus())
    val nb: Byte? = b
    println(nb?.unaryPlus())
    println(nb?.unaryMinus())
    val zb: Byte? = null
    println(zb?.unaryPlus())
    println(zb?.unaryMinus())
    val s: Short = (-32768).toShort()
    println(s.unaryPlus())
    println(s.unaryMinus())
    val ns: Short? = s
    println(ns?.unaryPlus())
    println(ns?.unaryMinus())
    val zs: Short? = null
    println(zs?.unaryPlus())
    println(zs?.unaryMinus())
    val i: Int = Int.MIN_VALUE
    println(i.unaryPlus())
    println(i.unaryMinus())
    val ni: Int? = i
    println(ni?.unaryPlus())
    println(ni?.unaryMinus())
    val zi: Int? = null
    println(zi?.unaryPlus())
    println(zi?.unaryMinus())
    val l: Long = Long.MIN_VALUE
    println(l.unaryPlus())
    println(l.unaryMinus())
    val nl: Long? = l
    println(nl?.unaryPlus())
    println(nl?.unaryMinus())
    val zl: Long? = null
    println(zl?.unaryPlus())
    println(zl?.unaryMinus())
    val f: Float = 5.5f
    println(f.unaryPlus())
    println(f.unaryMinus())
    val nf: Float? = f
    println(nf?.unaryPlus())
    println(nf?.unaryMinus())
    val zf: Float? = null
    println(zf?.unaryPlus())
    println(zf?.unaryMinus())
    val d: Double = 5.5
    println(d.unaryPlus())
    println(d.unaryMinus())
    val nd: Double? = d
    println(nd?.unaryPlus())
    println(nd?.unaryMinus())
    val zd: Double? = null
    println(zd?.unaryPlus())
    println(zd?.unaryMinus())
    println(5.unaryPlus())
    println(5.unaryMinus())
    println(5.5.unaryMinus())
    println(0.0.unaryMinus().toRawBits() == (-0.0).toRawBits())
    println(0.0f.unaryMinus().toRawBits() == (-0.0f).toRawBits())
    println((-0.0).unaryMinus().toRawBits() == 0.0.toRawBits())
    println((-0.0f).unaryPlus().toRawBits() == (-0.0f).toRawBits())
    println(Double.POSITIVE_INFINITY.unaryMinus() == Double.NEGATIVE_INFINITY)
    println(Float.NaN.unaryMinus().isNaN())
}

fun probeKuu1277NarrowRotation(b: Byte, s: Short, ub: UByte, us: UShort, count: Int) {
    println(b.rotateLeft(count))
    println(b.rotateRight(count))
    println(s.rotateLeft(count))
    println(s.rotateRight(count))
    println(ub.rotateLeft(count))
    println(ub.rotateRight(count))
    println(us.rotateLeft(count))
    println(us.rotateRight(count))
}
private fun caseKuu1277NarrowRotations() {
    println("[kuu1277_narrow_rotations]")
    probeKuu1277NarrowRotation((-128).toByte(), (-32768).toShort(), 128.toUByte(), 32768.toUShort(), 1)
    probeKuu1277NarrowRotation((-127).toByte(), (-32767).toShort(), 129.toUByte(), 32769.toUShort(), -1)
    probeKuu1277NarrowRotation(1.toByte(), 1.toShort(), 1.toUByte(), 1.toUShort(), 17)
    probeKuu1277NarrowRotation((-1).toByte(), (-1).toShort(), 255.toUByte(), 65535.toUShort(), Int.MAX_VALUE)
    probeKuu1277NarrowRotation(1.toByte(), 1.toShort(), 1.toUByte(), 1.toUShort(), Int.MIN_VALUE)
}

private fun case_string_to_list_list_operations() {
    val chars = "hi".toList()
    println(chars.size)
    println(chars.first())
    println(chars.last())
}

private fun case_string_tobytearray_charset() {
    // No-arg toByteArray (UTF-8 default)
    val utf8Bytes = "abc".toByteArray()
    println(utf8Bytes.size)

    // Explicit Charsets.UTF_8
    val utf8Explicit = "hello".toByteArray(Charsets.UTF_8)
    println(utf8Explicit.size)

    // ISO-8859-1 (Latin-1) — ASCII range is same size
    val latin1Bytes = "hello".toByteArray(Charsets.ISO_8859_1)
    println(latin1Bytes.size)

    // US-ASCII
    val asciiBytes = "hello".toByteArray(Charsets.US_ASCII)
    println(asciiBytes.size)

    // UTF-16BE — 2 bytes per BMP char, no BOM
    val utf16beBytes = "ab".toByteArray(Charsets.UTF_16BE)
    println(utf16beBytes.size)

    // UTF-16LE — 2 bytes per BMP char, no BOM
    val utf16leBytes = "ab".toByteArray(Charsets.UTF_16LE)
    println(utf16leBytes.size)

    // Non-ASCII bytes must retain Kotlin's signed Byte representation.
    val utf8NonASCII = "é".toByteArray(Charsets.UTF_8)
    println(utf8NonASCII.contentToString())
    println(utf8NonASCII[0])
    println(utf8NonASCII[0].toInt())

    val latin1NonASCII = "é".toByteArray(Charsets.ISO_8859_1)
    println(latin1NonASCII.contentToString())

    val utf16NonASCII = "é".toByteArray(Charsets.UTF_16)
    println(utf16NonASCII.contentToString())

    // encodeToByteArray (always UTF-8)
    val encoded = "hello".encodeToByteArray()
    println(encoded.size)
}

private fun case_string_trimstart_trimend_predicate() {
    println("[" + "xxhelloxy".trim { it == 'x' || it == 'y' } + "]")
    println("[" + "xxhelloxy".trimStart { it == 'x' || it == 'y' } + "]")
    println("[" + "xxhelloxy".trimEnd { it == 'x' || it == 'y' } + "]")
    println("[" + "".trim { it == 'x' } + "]")
    println("[" + "aba".trim { it == 'a' } + "]")
}

// Unicode edge cases: lone surrogate halves in Char case conversion, simple
// (not full) case mapping, Char-wise ignoreCase replace, Final_Sigma, split by
// UTF-16 code units, and surrogate-safe commonPrefixWith/commonSuffixWith.
private fun case_string_unicode_case_split_edges() {
    // Char.uppercase/lowercase/titlecase on a surrogate half is the identity.
    val emoji = "😀x"
    println(emoji[0].uppercase()[0].code)
    println(emoji[1].lowercase()[0].code)
    println(emoji.replaceFirstChar { it.titlecase() } == emoji)

    // uppercaseChar/lowercaseChar use the simple mapping.
    println('İ'.lowercaseChar().code)
    println('ᾀ'.uppercaseChar().code)
    println('ß'.uppercaseChar().code)
    println("İ".equals("i", ignoreCase = true))
    println("\uD801\uDC00".equals("\uD801\uDC28", ignoreCase = true))
    println("\uD801\uDCB0".equals("\uD801\uDCD8", ignoreCase = true))
    println("\uD801\uDC00".equals("\uD801\uDC28", ignoreCase = false))
    println("\uD801\uDC00".equals("\uD801\uDC29", ignoreCase = true))
    println("x\uD801\uDC00Y".equals("X\uD801\uDC28y", ignoreCase = true))
    println("\uD801".equals("\uD801", ignoreCase = true))
    println("\uDC00".equals("\uDC28", ignoreCase = true))
    println("ß".equals("SS", ignoreCase = true))

    // replace(Char, Char, ignoreCase) compares like Char.equals(ignoreCase).
    println("ςσΣ".replace('σ', '*', ignoreCase = true))
    println("ıi".replace('i', '*', ignoreCase = true))

    // Final_Sigma.
    println("ΟΔΟΣ".lowercase())
    println("Σ".lowercase())
    println("ΣΟ".lowercase())
    println("ΟΣ Ο".lowercase())

    // split compares UTF-16 code units: no canonical equivalence, no full folding.
    println("café".split("é").size)
    println("café".split("é").size)
    println("café".split("é").size)
    println("straße".split("SS", ignoreCase = true).size)
    println("aéb".split("é").size)
    println("a,b,,c".split(",").size)
    println("a,b,,c".split(",", limit = 2))
    println("aXbxc".split("x", ignoreCase = true))

    // commonPrefixWith/commonSuffixWith never split a surrogate pair.
    println("x😀".commonPrefixWith("x😁").length)
    println("a🈀".commonSuffixWith("b😀").length)
    println("ab😀".commonPrefixWith("ab😀c"))
}

private fun case_string_views_sequences() {
    val text = "ab\ncd"
    val chars = "abc"
    val charSequence: CharSequence = chars

    var linesCount = 0
    for (line in text.lines()) {
        linesCount += 1
    }
    println(linesCount)

    println(text.lineSequence().toList().size)
    println(chars.asSequence().toList().size)
    chars.asIterable()
    chars.withIndex()
    charSequence.withIndex()
    println("views-ok")
}

private fun case_string_withindex() {
    for (iv in "hello".withIndex()) {
        println(iv)
    }

    for (iv in "".withIndex()) {
        println(iv)
    }
    class IndexedRetryText(var value: String) : CharSequence {
        var failures = 1
        val events = mutableListOf<String>()
        override val length: Int
            get() { events.add("length:${value.length}"); return value.length }
        override fun get(index: Int): Char {
            events.add("get:$index")
            if (failures > 0) { failures--; error("indexed-read-failure") }
            return value[index]
        }
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = error("unused")
    }
    val source: CharSequence = IndexedRetryText("\u0000ab")
    val trace = source as IndexedRetryText
    val indexed = source.withIndex()
    println(trace.events)
    val first = indexed.iterator()
    val independent = indexed.iterator()
    try { first.next() }
    catch (error: IllegalStateException) { println(error.message) }
    println(first.hasNext())
    println(first.hasNext())
    val afterFailure = first.next()
    println("${afterFailure.index}:${afterFailure.value.code}")
    val other = independent.next()
    println("${other.index}:${other.value.code}")
    val last = first.next()
    println("${last.index}:${last.value.code}")
    println(first.hasNext())
    try { first.next() }
    catch (_: IndexOutOfBoundsException) { println("indexed-exhausted") }
    trace.value = "\u0000abcd"
    println(first.hasNext())
    val afterGrowth = first.next()
    println("${afterGrowth.index}:${afterGrowth.value.code}")
    println(trace.events)
    println("done")
}

private fun case_string_zipwithnext_transform() {
    val s = "abcde"

    println(s.zipWithNext())

    val pairs = s.zipWithNext { a, b -> "$a$b" }
    println(pairs)

    println("".zipWithNext { a, b -> "$a$b" })
    println("x".zipWithNext { a, b -> "$a$b" })
}

private fun case_string_replace_remove_ranges() {
    // replaceFirst — only the first occurrence is replaced
    println("hello world hello".replaceFirst("hello", "hi"))
    println("hello world".replaceFirst("xyz", "abc"))

    // removeRange(startIndex, endIndex) — exclusive end
    println("hello world".removeRange(5, 11))
    println("hello world".removeRange(0, 6))
    println("hello".removeRange(2, 2))

    // removeRange(range) — IntRange, end is inclusive
    println("hello world".removeRange(5..10))
    println("hello world".removeRange(0..5))

    // replaceRange(range, replacement) — replaces chars in the given inclusive range
    println("hello world".replaceRange(0..4, "bye"))
    println("hello world".replaceRange(6..10, "Kotlin"))

    // replaceRange(startIndex, endIndex, replacement) — exclusive end (STDLIB-TEXT-FN-062)
    println("hello world".replaceRange(0, 5, "bye"))
    println("hello world".replaceRange(6, 11, "Kotlin"))
    println("hello".replaceRange(1, 4, "EL"))
    println("hello".replaceRange(0, 0, "HH"))
}

private fun case_string_replace_ignore_case() {
    println("abcABC".replaceFirst("abc", "X", ignoreCase = true))
    println("HELLO world HELLO".replaceFirst("hello", "hi", ignoreCase = true))
    println("hello".replaceFirst("xyz", "Z", ignoreCase = true))
    for (source in listOf("", "aAa", "A\u0000\uD83D\uDE00\uD800a\uDC00", "ςσΣ", "ıiIİ")) {
        for (needle in listOf("", "!", "A", "Aa", "\u0000", "\uD83D\uDE00", "\uD800", "\uDC00", "Σσ", "Ii")) {
            for (ignore in listOf(false, true)) {
                println(source.replaceFirst(needle, "", ignoreCase = ignore).map { it.code })
                println(source.replaceFirst(needle, "\uDC00\u0000", ignoreCase = ignore).map { it.code })
            }
        }
    }
    val noNeedleMatchSource: String = StringBuilder("A\u0000B").toString()
    println(noNeedleMatchSource.replaceFirst("!", "?") === noNeedleMatchSource)
}

private fun case_string_replace_first_kotlin_char_folding() {
    println("ςσΣ".replaceFirst('Σ', 'X', ignoreCase = true))
    for (source in listOf("", "\u0000A\uD83D\uDE00\uD800a\uDC00", "aAa", "ςσΣ", "ıiIİ")) {
        for (needle in charArrayOf('!', 'A', '\u0000', '\uD83D', '\uDE00', '\uD800', '\uDC00', 'Σ', 'I')) {
            for (ignore in listOf(false, true)) {
                println(source.replaceFirst(needle, needle, ignoreCase = ignore).map { it.code })
                println(source.replaceFirst(needle, '\uD800', ignoreCase = ignore).map { it.code })
            }
        }
    }
    val noMatchSource: String = StringBuilder("A\u0000B").toString()
    println(noMatchSource.replaceFirst('!', '?') === noMatchSource)
    println("Σςσ".replaceFirst('ς', 'X', ignoreCase = true))
    println("ıiIİ".replaceFirst('I', 'X', ignoreCase = true))
    println("İIıi".replaceFirst('i', 'X', ignoreCase = true))
    println("aAa".replaceFirst('A', 'X', ignoreCase = true))
    println("ςσΣ".replaceFirst('Σ', 'X'))
    println("ςσ".replaceFirst('Σ', 'X', ignoreCase = false))
    println("🙂ςσΣ".replaceFirst('Σ', 'X', ignoreCase = true))
    val surrogate = "🙂\uD800\uD800".replaceFirst('\uD800', 'X', ignoreCase = true)
    println("${surrogate[0].code},${surrogate[1].code},${surrogate[2].code},${surrogate[3].code}")
}

class MigrationNumberMoney0(private val cents: Int) : Number() {
    override fun toDouble(): Double = cents / 100.0
    override fun toFloat(): Float = (cents / 100.0).toFloat()
    override fun toLong(): Long = (cents / 100).toLong()
    override fun toInt(): Int = cents / 100
    override fun toShort(): Short = (cents / 100).toShort()
    override fun toByte(): Byte = (cents / 100).toByte()
}

fun migrationNumberDescribe(n: Number): Double = n.toDouble()

private fun case_number_coexist() {
    val n: Number = 42
    println(n.toInt())

    val m: Number = MigrationNumberMoney0(750)
    println(migrationNumberDescribe(m))
}

@Suppress("DEPRECATION", "DEPRECATION_ERROR")
private fun case_number_primitive_char() {
    val n: Number = 65
    println(n.toChar())
    val d: Number = 65.9
    println(d.toChar())
    val l: Number = 66L
    println(l.toChar())
    val f: Number = 67.5f
    println(f.toChar())
    val b: Number = (-1).toByte()
    println(b.toChar().code)
    val s: Number = (-1).toShort()
    println(s.toChar().code)
}

@Suppress("DEPRECATION", "DEPRECATION_ERROR")
fun <T : Number> migrationNumberFirstChar(a: T, b: T): Char = if (a.toInt() >= b.toInt()) a.toChar() else b.toChar()

private fun case_number_generic_char() {
    println(migrationNumberFirstChar(66, 65))
}

class MigrationNumberMoney3(private val cents: Int) : Number() {
    override fun toDouble(): Double = cents / 100.0
    override fun toFloat(): Float = (cents / 100.0).toFloat()
    override fun toLong(): Long = (cents / 100).toLong()
    override fun toInt(): Int = cents / 100
    override fun toShort(): Short = (cents / 100).toShort()
    override fun toByte(): Byte = (cents / 100).toByte()
}

@Suppress("DEPRECATION", "DEPRECATION_ERROR")
private fun case_number_subclass_default_char() {
    val n: Number = 66
    println(n.toChar())
    val m: Number = MigrationNumberMoney3(6700)
    println(m.toChar())
}

fun <T : Number?> migrationNullableNumberConvert(value: T): Int? = value?.toInt()
fun <T : Number?> migrationNullableNumberConvertAfterNullCheck(value: T): Int? =
    if (value == null) null else value.toInt()

private fun case_number_nullable_generic() {
    println(migrationNullableNumberConvert<Int?>(null))
    println(migrationNullableNumberConvert<Int?>(42))
    println(migrationNullableNumberConvertAfterNullCheck<Int?>(null))
    println(migrationNullableNumberConvertAfterNullCheck<Int?>(42))
}

private fun case_string_decimal_parsing_byte() {
    println("42".toByte())
    println("-42".toByte())
    println("+42".toByte())
    println("42".toByteOrNull())
    println("+42".toByteOrNull())
    println("127".toByteOrNull())
    println("128".toByteOrNull())
    println("abc".toByteOrNull())
    println(" 42 ".toByteOrNull())
    try { "999".toByte() } catch (e: Throwable) { println("overflow") }
    try { "abc".toByte() } catch (e: Throwable) { println("invalid") }
    try { " 42 ".toByte() } catch (e: Throwable) { println("whitespace") }
}

private fun case_string_decimal_parsing_short() {
    println("1000".toShort())
    println("-1000".toShort())
    println("+1000".toShort())
    println("32767".toShortOrNull())
    println("-32768".toShortOrNull())
    println("32768".toShortOrNull())
    println("40000".toShortOrNull())
    println("abc".toShortOrNull())
    println(" 1000 ".toShortOrNull())
    try { "40000".toShort() } catch (e: Throwable) { println("overflow") }
    try { "abc".toShort() } catch (e: Throwable) { println("invalid") }
    try { " 1000 ".toShort() } catch (e: Throwable) { println("whitespace") }
}

private fun case_numeric_boundary_conversion_truncation() {
    println(200.toByte())
    println(255.toByte())
    println(256.toByte())
    println(1000.toByte())
    println(40000.toShort())
    println(70000.toShort())
    println(65536.toShort())
    println(4294967296L.toInt())
    println(4294967297L.toInt())
    println(Long.MAX_VALUE.toInt())
    println(Long.MIN_VALUE.toInt())
    println((-1).toLong())
    println(Int.MIN_VALUE.toLong())
    val b: Byte = -1
    println(b.toInt())
    val s: Short = -1
    println(s.toInt())
}

private fun case_numeric_boundary_char_numeric_conversions_preserve_code_unit_semantics() {
    val high = '\uD800'
    val max = '\uFFFF'
    println(high.toByte())
    println(high.toShort())
    println(high.toInt())
    println(high.toLong())
    println(max.code)
    println(max.code.toUInt())
    println(max.code.toULong())
}

private fun case_numeric_boundary_float_to_int() {
    println(Double.NaN.toInt())
    println(Double.POSITIVE_INFINITY.toInt())
    println(Double.NEGATIVE_INFINITY.toInt())
    println(1e20.toInt())
    println((-1e20).toInt())
    println(3.99.toInt())
    println((-3.99).toInt())
    println(Double.NaN.toLong())
    println(Double.POSITIVE_INFINITY.toLong())
    println(Double.NEGATIVE_INFINITY.toLong())
    println(1e30.toLong())
    println((-1e30).toLong())
    println(Float.NaN.toInt())
    println(Float.POSITIVE_INFINITY.toInt())
    println(1e20f.toInt())
}

@Suppress("DEPRECATION", "DEPRECATION_ERROR")
private fun case_numeric_boundary_float_double_bundled_conversions() {
    println(Double.NaN.toInt())
    println(Double.POSITIVE_INFINITY.toLong())
    println((-0.5).toInt())
    println(Float.NaN.toInt())
    println(Float.POSITIVE_INFINITY.toLong())
    println(3.99f.toDouble())
    println(65536.0.toChar().code)
    println(65536.0f.toChar().code)
}

private fun case_numeric_boundary_int_source_backed_conversions() {
    val value: Int = 16777217
    println(value.toDouble() == 16777217.0)
    println(value.toChar().code)
    println((-1).toUInt())
    println(Int.MIN_VALUE.toShort())
    val nullable: Int? = value
    println(nullable?.toDouble())
    println(nullable?.toChar()?.code)
}

@Suppress("DEPRECATION", "DEPRECATION_ERROR")
private fun case_numeric_boundary_byte_short_suppressed_to_char() {
    println(65.toByte().toChar())
    println(66.toShort().toChar())
}

private fun case_numeric_boundary_char_arithmetic_basics() {
    println('A'.code)
    println('0'.code)
    println('Z' + 1)
    println('B' - 1)
    println('Z' - 'A')
    println('9' - '0')
    println(65.toChar())
    println(65.toChar().code)
}

private fun case_string_decimal_parsing_long() {
    println("9999999999".toLong())
    println("-9999999999".toLong())
    println("+9999999999".toLong())
    println("9999999999".toLongOrNull())
    println("99999999999999999999".toLongOrNull())
    println("abc".toLongOrNull())
    println(" 9999999999 ".toLongOrNull())
    try { "99999999999999999999".toLong() } catch (e: Throwable) { println("overflow") }
    try { "abc".toLong() } catch (e: Throwable) { println("invalid") }
    try { " 9999999999 ".toLong() } catch (e: Throwable) { println("whitespace") }
}

private fun case_string_decimal_parsing_unsigned() {
    println("255".toUByteOrNull())
    println("256".toUByteOrNull())
    println("65535".toUShortOrNull())
    println("65536".toUShortOrNull())
    println("4294967295".toUIntOrNull())
    println("4294967296".toUIntOrNull())
    // Compare ULong values by equality so we do not depend on signed raw rendering.
    println("18446744073709551615".toULongOrNull() == ULong.MAX_VALUE)
    println("18446744073709551616".toULongOrNull() == null)
    println(" 255 ".toUByteOrNull())
}

private fun case_string_decimal_parsing_float() {
    println("0.5".toFloat())
    println("-2.0".toFloat())
    println("+1.5".toFloat())
    println(" 0.5 ".toFloat())
    println("NaN".toFloat())
    println("Infinity".toFloat())
    println("1f".toFloat())
    println("1.5d".toFloat())
    println("0.5".toFloatOrNull())
    println("1f".toFloatOrNull())
    println("1.5d".toFloatOrNull())
    println("inf".toFloatOrNull())
    println("nan".toFloatOrNull())
    println("infinity".toFloatOrNull())
    println("-nan".toFloatOrNull())
    println("INFINITY".toFloatOrNull())
    println("abc".toFloatOrNull())
    println(" ".toFloatOrNull())
    try { "abc".toFloat() } catch (e: Throwable) { println("invalid") }
    try { "inf".toFloat() } catch (e: Throwable) { println("invalid-inf") }
    try { "  ".toFloat() } catch (e: Throwable) { println("empty") }
}

private fun case_string_decimal_parsing_boolean() {
    println("true".toBoolean())
    println("TRUE".toBoolean())
    println("True".toBoolean())
    println("false".toBoolean())
    println("False".toBoolean())
    println("yes".toBoolean())
    println("1".toBoolean())
    println("".toBoolean())
}

private fun case_string_decimal_parsing_strict_boolean() {
    println("true".toBooleanStrict())
    println("false".toBooleanStrict())
    try { "True".toBooleanStrict() } catch (e: Throwable) { println("mixed-case") }
    try { "FALSE".toBooleanStrict() } catch (e: Throwable) { println("uppercase") }
    try { "yes".toBooleanStrict() } catch (e: Throwable) { println("non-boolean") }
}

private fun case_string_decimal_parsing_nullable_strict_boolean() {
    println("true".toBooleanStrictOrNull())
    println("false".toBooleanStrictOrNull())
    println("True".toBooleanStrictOrNull())
    println("FALSE".toBooleanStrictOrNull())
    println("yes".toBooleanStrictOrNull())
    println("".toBooleanStrictOrNull())
}

private fun case_string_signed_long_radix_boundaries() {
    println("-8000000000000000".toLong(16))
    println("-8000000000000000".toLongOrNull(16))
    println("+7FFFFFFFFFFFFFFF".toLongOrNull(16))
    println("8000000000000000".toLongOrNull(16))
    println("-8000000000000001".toLongOrNull(16))
    println("٢Ｆ".toLongOrNull(16))
    println("𝟙".toLongOrNull())
    println("²".toLongOrNull())
    println("7\uD800".toLongOrNull())
    println("00".toLongOrNull(2))
    println("z".toLongOrNull(36))
    println("2".toLongOrNull(2))
    println("-".toLongOrNull())
    println("+".toLongOrNull())
    println("".toLongOrNull())
    println(" 1".toLongOrNull())
    println("−1".toLongOrNull())
    println("-0".toLongOrNull())
    println("-9223372036854775808".toLong())
    println("9223372036854775808".toLongOrNull())
    println(("٠".repeat(2048) + "١").toLongOrNull())
    try { "".toLongOrNull(1) } catch (e: IllegalArgumentException) { println(e.message) }
    try { "1".toLong(37) } catch (e: IllegalArgumentException) { println(e.message) }
    try { "bad!".toLong() } catch (e: NumberFormatException) { println(e.message) }
    try { "bad!".toLong(16) } catch (e: NumberFormatException) { println(e.message) }
}

private fun string_unsigned_int_radix_boundaries_throwing(text: String, radix: Int) {
    try { println(text.toUInt(radix)) }
    catch (e: NumberFormatException) { println("NFE:" + e.message) }
    catch (e: IllegalArgumentException) { println("IAE:" + e.message) }
}
private fun string_unsigned_int_radix_boundaries_nullable(text: String, radix: Int) {
    try { println(text.toUIntOrNull(radix)) }
    catch (e: IllegalArgumentException) { println("IAE:" + e.message) }
}
private fun case_string_unsigned_int_radix_boundaries() {
    println("4294967295".toUInt())
    println("4294967296".toUIntOrNull())
    println("2147483648".toUIntOrNull())
    string_unsigned_int_radix_boundaries_throwing("+ffffffff", 16)
    string_unsigned_int_radix_boundaries_nullable("100000000", 16)
    string_unsigned_int_radix_boundaries_nullable("zik0zj", 36)
    string_unsigned_int_radix_boundaries_nullable("1z141z3", 36)
    string_unsigned_int_radix_boundaries_nullable("1z141z4", 36)
    string_unsigned_int_radix_boundaries_nullable("11111111111111111111111111111111", 2)
    string_unsigned_int_radix_boundaries_nullable("100000000000000000000000000000000", 2)
    string_unsigned_int_radix_boundaries_nullable("٢Ｆ", 16)
    string_unsigned_int_radix_boundaries_nullable("𝟙", 10)
    string_unsigned_int_radix_boundaries_nullable("²", 10)
    string_unsigned_int_radix_boundaries_nullable("7\uD800", 10)
    string_unsigned_int_radix_boundaries_nullable("−1", 10)
    string_unsigned_int_radix_boundaries_nullable("-0", 10)
    string_unsigned_int_radix_boundaries_nullable("-1", 10)
    string_unsigned_int_radix_boundaries_nullable("+0", 10)
    string_unsigned_int_radix_boundaries_nullable("+", 10)
    string_unsigned_int_radix_boundaries_nullable("", 10)
    string_unsigned_int_radix_boundaries_nullable(" 1", 10)
    string_unsigned_int_radix_boundaries_nullable("2", 2)
    string_unsigned_int_radix_boundaries_nullable("٠".repeat(2048) + "١", 10)
    string_unsigned_int_radix_boundaries_nullable("", 1)
    string_unsigned_int_radix_boundaries_throwing("1", 37)
    string_unsigned_int_radix_boundaries_throwing("4294967296", 10)
}

private fun string_unsigned_long_radix_boundaries_throwing(text: String, radix: Int) {
    try { println(text.toULong(radix)) }
    catch (e: NumberFormatException) { println("NFE:" + e.message) }
    catch (e: IllegalArgumentException) { println("IAE:" + e.message) }
}
private fun string_unsigned_long_radix_boundaries_nullable(text: String, radix: Int) {
    try { println(text.toULongOrNull(radix)) }
    catch (e: IllegalArgumentException) { println("IAE:" + e.message) }
}
private fun string_unsigned_long_radix_boundaries_show(value: Any?) {
    println(value)
    println(value is ULong)
}
private fun case_string_unsigned_long_radix_boundaries() {
    println("18446744073709551615".toULong())
    println("18446744073709551616".toULongOrNull())
    println("9223372036854775807".toULongOrNull())
    println("9223372036854775808".toULongOrNull())
    println("9223372036854775809".toULongOrNull())
    string_unsigned_long_radix_boundaries_show("9223372036854775808".toULongOrNull())
    string_unsigned_long_radix_boundaries_show("18446744073709551615".toULongOrNull())
    string_unsigned_long_radix_boundaries_show("18446744073709551616".toULongOrNull())
    string_unsigned_long_radix_boundaries_throwing("+ffffffffffffffff", 16)
    string_unsigned_long_radix_boundaries_nullable("10000000000000000", 16)
    string_unsigned_long_radix_boundaries_nullable("3w5e11264sgsf", 36)
    string_unsigned_long_radix_boundaries_nullable("3w5e11264sgsg", 36)
    string_unsigned_long_radix_boundaries_nullable("1".repeat(64), 2)
    string_unsigned_long_radix_boundaries_nullable("1" + "0".repeat(64), 2)
    string_unsigned_long_radix_boundaries_nullable("٢Ｆ", 16)
    string_unsigned_long_radix_boundaries_nullable("𝟙", 10)
    string_unsigned_long_radix_boundaries_nullable("²", 10)
    string_unsigned_long_radix_boundaries_nullable("7\uD800", 10)
    string_unsigned_long_radix_boundaries_nullable("−1", 10)
    string_unsigned_long_radix_boundaries_nullable("-0", 10)
    string_unsigned_long_radix_boundaries_nullable("-1", 10)
    string_unsigned_long_radix_boundaries_nullable("+0", 10)
    string_unsigned_long_radix_boundaries_nullable("+", 10)
    string_unsigned_long_radix_boundaries_nullable("", 10)
    string_unsigned_long_radix_boundaries_nullable(" 1", 10)
    string_unsigned_long_radix_boundaries_nullable("2", 2)
    string_unsigned_long_radix_boundaries_nullable("٠".repeat(2048) + "١", 10)
    string_unsigned_long_radix_boundaries_nullable("", 1)
    string_unsigned_long_radix_boundaries_throwing("1", 37)
    string_unsigned_long_radix_boundaries_throwing("18446744073709551616", 10)
}

class ConcatOverrideFoo(val x: Int) {
    override fun toString(): String = "Foo(" + x + ")"
}
private fun caseClassConcatenationAndInterpolationCallOverriddenToString() {
    val f = ConcatOverrideFoo(1)
    println("concat=" + f)
    println("interp=$f")
}

class NullableConcatFoo(val x: Int) {
    override fun toString(): String = "Foo(" + x + ")"
}
private fun caseNullableClassConcatenationPrintsNullForActualNull() {
    val nonNull: NullableConcatFoo? = NullableConcatFoo(1)
    println("a=" + nonNull)
    val absent: NullableConcatFoo? = null
    println("b=" + absent)
}

private fun caseNullableStringPlusAndCompoundAssignRenderNullLiteral() {
    var local: String? = null
    local += 42
    println(local)

    val nullableLeft: String? = null
    println(nullableLeft + 42)

    val nullableRight: String? = null
    println("prefix" + nullableRight)
}

open class Base {
    override fun toString(): String = "Base!"
}
class Derived : Base()
class Foo(val x: Int) {
    override fun toString(): String = "Foo(" + x + ")"
}
private fun caseInheritedAndAnyErasedClassToStringUseOverrides() {
    val derived: Derived = Derived()
    println("derived=" + derived)
    println(derived)
    val erased: Any = Foo(1)
    println("any=" + erased)
    println("method=" + erased.toString())
}

open class Code(val x: String) {
    override fun toString() = "$x"
    fun foo(): String = x
}
object K : Code("K")
object Own {
    override fun toString(): String = "Own"
}
private fun caseInheritedObjectToStringAcrossStringPaths() {
    println(K)
    println(K.toString())
    println("$K")
    val r = K
    println(r.toString())
    println(K.x)
    println(K.foo())
    println(Own)
    println(Own.toString())
}

private fun dispatchProbeLength(value: CharSequence): Int = value.length
private fun CharSequence.dispatchProbeLengthExtension(): Int = this.length

private class DispatchProbeCharSequence(private val content: String) : CharSequence {
    override val length: Int
        get() = content.length
    override fun get(index: Int): Char = content[index]
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence =
        content.substring(startIndex, endIndex)
}

private fun caseCharSequenceLengthAcrossImplementations() {
    println(dispatchProbeLength("hello"))
    println("world".dispatchProbeLengthExtension())
    println(StringBuilder("xyz").dispatchProbeLengthExtension())
    println(dispatchProbeLength(DispatchProbeCharSequence("custom")))
    println(DispatchProbeCharSequence("custom").dispatchProbeLengthExtension())
    val empty: CharSequence = ""; println(empty.lastIndex)
    val builder = StringBuilder("xy"); val selected: CharSequence = builder
    println(selected.lastIndex); builder.append('z'); println(selected.lastIndex)
    val counted = MigratedIfEmptyCountingCharSequence("abc")
    val getter = CharSequence::lastIndex
    println(getter.get(counted)); println(counted.lengthReads); println(counted.getCalls)
}

private fun dispatchProbeGetAt(value: CharSequence, index: Int): Char = value[index]

private fun caseCharSequenceGetAcrossImplementations() {
    println(dispatchProbeGetAt("hello", 1))
    println(dispatchProbeGetAt(StringBuilder("xyz"), 2))
    println(dispatchProbeGetAt(DispatchProbeCharSequence("custom"), 3))
}

private fun caseListOfStringJoinToStringDispatchesCharSequenceLength() {
    println(listOf("A", "B").joinToString("|"))
}

open class Animal {
    override fun toString(): String = "Animal"
}
class Dog : Animal() {
    override fun toString(): String = "Dog"
}
private fun casePolymorphicClassToStringUsesVirtualDispatchInConcatAndPrintln() {
    val a: Animal = Dog()
    println("poly=" + a)
    println(a)
}

private fun caseSortedResultJoinToStringBindsIterableExtension() {
    println(listOf(0.0, -0.0, 2.0).sorted().joinToString(","))
    val s = listOf(3.0, 1.0, 2.0).sorted()
    println(s.joinToString(","))
    println(listOf("b", "a").sorted().joinToString(","))
}

private fun caseStringBuilderCodePointMethodsUseUTF16() {
    val builder = StringBuilder("A\uD83D\uDE00B")
    println(builder.length)
    println(builder.codePointAt(0))
    println(builder.codePointAt(1))
    println(builder.codePointAt(2))
    println(builder.codePointBefore(3))
    println(builder.codePointBefore(4))
    println(builder.codePointCount(0, 4))
    println(builder.codePointCount(1, 3))
    println(builder.codePointCount(1, 2))
}

private fun caseEdgeSubstringAfterLastEdgeCases() {
    // String delimiter — keep the segment after the last delimiter.
    println("path/to/file.txt".substringAfterLast("/"))
    println("a.b.c".substringAfterLast("."))
    // Char delimiter overload.
    println("path/to/file.txt".substringAfterLast('/'))
    println("a.b.c".substringAfterLast('.'))
    // No delimiter present — default missingDelimiterValue is the receiver.
    println("nodelimiter".substringAfterLast("."))
    println("nodelimiter".substringAfterLast('.'))
    // No delimiter present — explicit fallback wins.
    println("nodelimiter".substringAfterLast(".", "<none>"))
    println("nodelimiter".substringAfterLast('.', "<none>"))
    // Multi-scalar delimiter: start = lastIndex + delimiter.length.
    println("a::b::c".substringAfterLast("::"))
    // Unicode receiver/delimiter resolve on scalar boundaries.
    println("こんにちは。世界".substringAfterLast("。"))
}

private fun caseEdgeSubstringAfterEdgeCases() {
    // String delimiter — keep the segment after the first delimiter.
    println("path/to/file.txt".substringAfter("/"))
    println("a.b.c".substringAfter("."))
    // Char delimiter overload.
    println("path/to/file.txt".substringAfter('/'))
    println("a.b.c".substringAfter('.'))
    // No delimiter present — default missingDelimiterValue is the receiver.
    println("nodelimiter".substringAfter("."))
    println("nodelimiter".substringAfter('.'))
    // No delimiter present — explicit fallback wins.
    println("nodelimiter".substringAfter(".", "<none>"))
    println("nodelimiter".substringAfter('.', "<none>"))
    // Multi-scalar delimiter: slice resumes past the whole first match.
    println("a::b::c".substringAfter("::"))
    // Unicode receiver/delimiter resolve on scalar boundaries.
    println("こんにちは。世界".substringAfter("。"))
}

private class ContentEqualsText(
    private val label: String,
    private val text: String,
    private val trace: StringBuilder,
    private val mode: Int = 0
) : CharSequence {
    private var reads = 0
    override val length: Int get() {
        reads++
        trace.append("$label.length$reads;")
        if (mode == 1) error("length-stop")
        if (mode == 2 && reads == 2) return 1
        return text.length
    }
    override fun get(index: Int): Char {
        trace.append("$label.get$index;")
        if (mode == 3 && index == 1) error("get-stop")
        return text[index]
    }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence =
        text.subSequence(startIndex, endIndex)
    override fun toString(): String = error("render-stop")
}

private fun caseEdgeStringContentEqualsEdgeCases() {
    val a: String? = "hello"
    val b: String? = "hello"
    val c: String? = "HELLO"
    val d: String? = null
    val e: String? = null

    // Basic contentEquals
    println(a.contentEquals(b))
    println(a.contentEquals(c))
    println(a.contentEquals(d))
    println(d.contentEquals(e))

    // contentEquals with ignoreCase
    println(a.contentEquals(c, true))
    println(a.contentEquals(c, false))
    println(d.contentEquals(e, true))

    val trace = StringBuilder()
    val self: CharSequence? = ContentEqualsText("self", "abc", trace, 1)
    println(self.contentEquals(self))
    println(self.contentEquals(self, true))
    println(self.contentEquals(null))
    println(trace.toString())
    trace.clear()
    val left: CharSequence? = ContentEqualsText("L", "Ab", trace)
    val right: CharSequence? = ContentEqualsText("R", "ab", trace)
    println(left.contentEquals(right))
    println(trace.toString())
    trace.clear()
    println(left.contentEquals(right, true))
    println(trace.toString())
    trace.clear()
    val drift: CharSequence? = ContentEqualsText("L", "ab", trace, 2)
    val different: CharSequence? = ContentEqualsText("R", "ax", trace)
    println(drift.contentEquals(different))
    println(trace.toString())
    trace.clear()
    val failing: CharSequence? = ContentEqualsText("L", "ab", trace, 3)
    val same: CharSequence? = ContentEqualsText("R", "ab", trace)
    try { println(failing.contentEquals(same)) }
    catch (e: IllegalStateException) { println(e.message) }
    println(trace.toString())
}

private fun caseEdgeNumberFormatExceptionCatch() {
    try {
        val n = "xyz".toInt()
        println("unexpected: $n")
    } catch (e: NumberFormatException) {
        println("NumberFormatException")
        println("caught-nfe")
    }

    try {
        val n = "abc".toLong()
        println("unexpected: $n")
    } catch (e: NumberFormatException) {
        println("NumberFormatException")
        println("caught-nfe-long")
    }

    try {
        val n = "bad".toDouble()
        println("unexpected: $n")
    } catch (e: NumberFormatException) {
        println("NumberFormatException")
        println("caught-nfe-double")
    }

    try {
        val n = "xyz".toInt()
        println("unexpected: $n")
    } catch (e: IllegalArgumentException) {
        println("IllegalArgumentException")
        println("caught-iae")
    }
}

private fun caseEdgeStringHOFFilter() {
    fun filterStringNonlocal(): String {
        "abc".filter { if (it == 'b') return "filter-return"; true }
        return "missed"
    }
    fun filterNotStringNonlocal(): String {
        "abc".filterNot { if (it == 'b') return "filterNot-return"; false }
        return "missed"
    }
    println(filterStringNonlocal())
    println(filterNotStringNonlocal())
    println("hello".filter { it == 'l' })
    println("hello".filter { it == 'z' })
    println("aaa".filter { it == 'a' })
    println("".filter { it == 'a' })
    class FilterBuilderText(var value: String) : CharSequence {
        val events = mutableListOf<String>()
        override val length: Int
            get() { events.add("length:${value.length}"); return value.length }
        override fun get(index: Int): Char {
            events.add("get:$index")
            return value[index]
        }
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = error("unexpected subsequence")
    }
    for (input in listOf("", "ab", "\u0000\uD800\uDC00", "zzz")) {
        val receiver = FilterBuilderText(input)
        val selected: CharSequence = receiver.filter { char ->
            receiver.events.add("predicate:${char.code}")
            char != 'z'
        }
        println(selected.map { it.code })
        println("${selected is StringBuilder}:${selected === receiver}:${receiver.events}")
        if (selected is StringBuilder) {
            selected.append('!')
            println(selected.map { it.code })
        }
        println(receiver.value.map { it.code })
        val second: CharSequence = receiver.filter { false }
        val third: CharSequence = receiver.filter { false }
        println("${second is StringBuilder}:${second === third}")
    }
    for (replacement in listOf("abz", "a")) {
        val receiver = FilterBuilderText("ab")
        try {
            val selected = receiver.filter { char ->
                receiver.events.add("predicate:${char.code}")
                receiver.value = replacement
                true
            }
            println(selected.map { it.code })
        } catch (_: IndexOutOfBoundsException) { println("filter:index-error") }
        println(receiver.events)
    }
    // Each inline builder-producing wrapper propagates failure without further reads.
    for (kind in 0..2) {
        val receiver: CharSequence = FilterBuilderText("\u0000ab")
        val trace = receiver as FilterBuilderText
        val predicate: (Char) -> Boolean = { char ->
            trace.events.add("callback:${char.code}")
            if (char == 'a') error("predicate-failure")
            kind != 2
        }
        try {
            when (kind) {
                0 -> receiver.filter(predicate)
                1 -> receiver.filterIndexed { index, char ->
                    trace.events.add("index:$index")
                    predicate(char)
                }
                else -> receiver.filterNot(predicate)
            }
            println("unexpected")
        } catch (error: IllegalStateException) { println(error.message) }
        println(trace.events)
    }
    val filterDestinationText = FilterBuilderText("ab")
    val filterDestination = StringBuilder("seed")
    println(filterDestinationText.filterTo(filterDestination) { it == 'a' } === filterDestination)
    println(filterDestination.toString())
    val filterStringResult: String = "ab".filter { it == 'a' }
    println(filterStringResult)
    fun filterBuilderNonlocal(): String {
        val source: CharSequence = "ab"
        source.filter { if (it == 'a') return "filter:nonlocal"; false }
        return "missed"
    }
    println(filterBuilderNonlocal())
    println("hello".filterNot { it == 'l' })
    println("".filterNot { it == 'a' })
    class FilterNotText(var value: String) : CharSequence {
        val events = mutableListOf<String>()
        override val length: Int
            get() { events.add("length:${value.length}"); return value.length }
        override fun get(index: Int): Char {
            events.add("get:$index")
            return value[index]
        }
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = error("unexpected subsequence")
    }
    for (input in listOf("", "ab", "\u0000\uD800\uDC00", "zzz")) {
        val receiver = FilterNotText(input)
        val selected: CharSequence = receiver.filterNot { char ->
            receiver.events.add("predicate:${char.code}")
            char == 'z'
        }
        println(selected.map { it.code })
        println("${selected is StringBuilder}:${selected === receiver}:${receiver.events}")
        if (selected is StringBuilder) {
            selected.append('!')
            println(selected.map { it.code })
        }
        println(receiver.value.map { it.code })
        val second: CharSequence = receiver.filterNot { true }
        val third: CharSequence = receiver.filterNot { true }
        println("${second is StringBuilder}:${second === third}")
    }
    for (replacement in listOf("abz", "a", "")) {
        for (useDestination in listOf(false, true)) {
            val receiver = FilterNotText("ab")
            var calls = 0
            val predicate: (Char) -> Boolean = { char ->
                receiver.events.add("predicate:${char.code}")
                if (calls++ == 0) receiver.value = replacement
                false
            }
            try {
                val destination = StringBuilder()
                val selected: CharSequence = if (useDestination) receiver.filterNotTo(destination, predicate) else receiver.filterNot(predicate)
                println(selected.map { it.code })
                println("${selected is StringBuilder}:${selected === destination}")
            } catch (_: IndexOutOfBoundsException) { println("filterNot:index-error") }
            println(receiver.events)
        }
    }
    class FilterNotAppendDestination(private val receiver: FilterNotText, private val replacement: String) : Appendable {
        val result = StringBuilder()
        override fun append(value: Char): Appendable {
            receiver.events.add("append:${value.code}")
            if (result.length == 0) receiver.value = replacement
            result.append(value)
            return this
        }
        override fun append(value: CharSequence?): Appendable = error("unexpected append sequence")
        override fun append(value: CharSequence?, startIndex: Int, endIndex: Int): Appendable = error("unexpected append range")
    }
    for (replacement in listOf("abz", "")) {
        val receiver = FilterNotText("ab")
        val destination = FilterNotAppendDestination(receiver, replacement)
        try {
            println(receiver.filterNotTo(destination) { char ->
                receiver.events.add("predicate:${char.code}")
                false
            } === destination)
            println(destination.result.map { it.code })
        } catch (_: IndexOutOfBoundsException) { println("filterNot:append-index-error") }
        println(receiver.events)
    }
    val filterNotString: String = "ab".filterNot { it != 'a' }
    println(filterNotString)
    fun filterNotNonlocal(): String {
        val source: CharSequence = "ab"
        source.filterNot { if (it == 'a') return "filterNot:nonlocal"; true }
        return "missed"
    }
    println(filterNotNonlocal())
    println("abcde".filterIndexed { i, c -> i % 2 == 0 })
    println("".filterIndexed { i, c -> true })
    class FilterIndexedText(var value: String) : CharSequence {
        val events = mutableListOf<String>()
        override val length: Int
            get() { events.add("length:${value.length}"); return value.length }
        override fun get(index: Int): Char {
            events.add("get:$index")
            return value[index]
        }
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = error("unexpected subsequence")
    }
    for (input in listOf("", "ab", "\u0000\uD800\uDC00", "zzz")) {
        val receiver = FilterIndexedText(input)
        val selected: CharSequence = receiver.filterIndexed { index, char ->
            receiver.events.add("predicate:$index:${char.code}")
            char != 'z'
        }
        println(selected.map { it.code })
        println("${selected is StringBuilder}:${selected === receiver}:${receiver.events}")
        if (selected is StringBuilder) {
            selected.append('!')
            println(selected.map { it.code })
        }
        println(receiver.value.map { it.code })
        val second: CharSequence = receiver.filterIndexed { _, _ -> false }
        val third: CharSequence = receiver.filterIndexed { _, _ -> false }
        println("${second is StringBuilder}:${second === third}")
    }
    for (replacement in listOf("abz", "a", "")) {
        for (useDestination in listOf(false, true)) {
            val receiver = FilterIndexedText("ab")
            val predicate: (Int, Char) -> Boolean = { index, char ->
                receiver.events.add("predicate:$index:${char.code}")
                if (index == 0) receiver.value = replacement
                true
            }
            try {
                val destination = StringBuilder()
                val selected: CharSequence = if (useDestination) receiver.filterIndexedTo(destination, predicate) else receiver.filterIndexed(predicate)
                println(selected.map { it.code })
                println("${selected is StringBuilder}:${selected === destination}")
            } catch (_: IndexOutOfBoundsException) { println("filterIndexed:index-error") }
            println(receiver.events)
        }
    }
    class FilterIndexedAppendDestination(private val receiver: FilterIndexedText, private val replacement: String) : Appendable {
        val result = StringBuilder()
        override fun append(value: Char): Appendable {
            receiver.events.add("append:${value.code}")
            if (result.length == 0) receiver.value = replacement
            result.append(value)
            return this
        }
        override fun append(value: CharSequence?): Appendable = error("unexpected append sequence")
        override fun append(value: CharSequence?, startIndex: Int, endIndex: Int): Appendable = error("unexpected append range")
    }
    for (replacement in listOf("abz", "")) {
        val receiver = FilterIndexedText("ab")
        val destination = FilterIndexedAppendDestination(receiver, replacement)
        try {
            println(receiver.filterIndexedTo(destination) { index, char ->
                receiver.events.add("predicate:$index:${char.code}")
                true
            } === destination)
            println(destination.result.map { it.code })
        } catch (_: IndexOutOfBoundsException) { println("filterIndexed:append-index-error") }
        println(receiver.events)
    }
    val filterIndexedString: String = "ab".filterIndexed { index, _ -> index == 0 }
    println(filterIndexedString)
    fun filterIndexedNonlocal(): String {
        val source: CharSequence = "ab"
        source.filterIndexed { index, _ -> if (index == 0) return "filterIndexed:nonlocal"; false }
        return "missed"
    }
    println(filterIndexedNonlocal())
}

private fun caseEdgeStringHOFMap() {
    println("abc".map { it })
    println("".map { it })
    class MapText(var value: String, private val firstLength: Int? = null) : CharSequence {
        val events = mutableListOf<String>()
        private var reads = 0
        override val length: Int
            get() {
                val current = if (reads++ == 0) firstLength ?: value.length else value.length
                events.add("length:$current")
                return current
            }
        override fun get(index: Int): Char {
            events.add("get:$index")
            return value[index]
        }
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = error("unexpected subsequence")
    }
    for (input in listOf("", "abz", "\u0000\uD800\uDC00")) {
        val receiver = MapText(input)
        val result: List<Pair<Char, Int>> = receiver.map { c ->
            receiver.events.add("transform:${c.code}")
            c to c.code
        }
        println(result.map { it.second })
        println(receiver.events)
        val nullable: List<String?> = receiver.map { c -> if (c == 'a' || c.code == 0) null else c.code.toString() }
        println(nullable)
    }
    for (replacement in listOf("abz", "a", "")) {
        val receiver = MapText("ab")
        var calls = 0
        try {
            val result: List<Int?> = receiver.map { c ->
                receiver.events.add("transform:${c.code}")
                if (calls++ == 0) receiver.value = replacement
                if (c == 'a') null else c.code
            }
            println(result)
        } catch (_: IndexOutOfBoundsException) { println("map:index-error") }
        println(receiver.events)
    }
    for (first in listOf(0, 1, 3)) {
        val receiver = MapText("ab", first)
        try { println(receiver.map { c -> receiver.events.add("transform:${c.code}"); c.code }) }
        catch (_: IndexOutOfBoundsException) { println("map:length-index-error") }
        println(receiver.events)
    }
    val mapFailureReceiver = MapText("ab")
    try { mapFailureReceiver.map { c -> mapFailureReceiver.events.add("transform:${c.code}"); if (c == 'b') error("map:callback"); c } }
    catch (e: IllegalStateException) { println("${e.message}:${mapFailureReceiver.events}") }
    val mapIdentityReceiver: CharSequence = "ab"
    val m1 = mapIdentityReceiver.map { it.code }
    val m2 = mapIdentityReceiver.map { it.code }
    println("${m1 === m2}:${m1 is MutableList<*>}")
    if (m1 is MutableList<Int>) { m1.add(33); println(m1); println(m2) }
    fun mapNonlocal(): String {
        mapIdentityReceiver.map { if (it == 'b') return "map:return"; it.code }
        return "missed"
    }
    println(mapNonlocal())
    class FlatMapDestination(private val failBulk: Boolean) : AbstractMutableCollection<Int>() {
        val values = mutableListOf<Int>()
        val trace = mutableListOf<String>()
        override val size: Int get() = values.size
        override fun iterator(): MutableIterator<Int> = values.toMutableList().iterator()
        override fun add(element: Int): Boolean {
            trace.add("add:$element")
            return values.add(element)
        }
        override fun addAll(elements: Collection<Int>): Boolean {
            trace.add("bulk:${elements.size}")
            if (failBulk) error("flat-bulk-failure")
            for (element in elements) values.add(element)
            return false
        }
    }
    for (indexed in listOf(false, true)) {
        for (fail in listOf(false, true)) {
            val destination = FlatMapDestination(fail)
            val source: CharSequence = MapText("abc")
            val trace = destination.trace
            fun transformed(ch: Char): Iterable<Int> {
                trace.add("transform:${ch.code}")
                if (ch == 'a') return emptyList()
                if (ch == 'b') return listOf(2, 3)
                return object : Iterable<Int> {
                    private var used = false
                    override fun iterator(): Iterator<Int> {
                        trace.add("one-shot")
                        if (used) error("second iterator")
                        used = true
                        return listOf(4, 5).iterator()
                    }
                }
            }
            try {
                val returned = if (indexed) source.flatMapIndexedTo(destination) { index, ch ->
                    trace.add("index:$index")
                    transformed(ch)
                } else source.flatMapTo(destination) { ch -> transformed(ch) }
                println(returned === destination)
            } catch (error: IllegalStateException) { println(error.message) }
            println(destination.values)
            println(trace)
        }
        val alias = FlatMapDestination(false)
        alias.values.add(7)
        val source: CharSequence = "x"
        if (indexed) source.flatMapIndexedTo(alias) { _, _ -> alias }
        else source.flatMapTo(alias) { alias }
        println(alias.values)
        println(alias.trace)
    }
    println("abc".mapIndexed { i, c -> i })
    class MapIndexedText(var value: String, private val firstLength: Int? = null) : CharSequence {
        val events = mutableListOf<String>()
        private var reads = 0
        override val length: Int
            get() {
                val current = if (reads++ == 0) firstLength ?: value.length else value.length
                events.add("length:$current")
                return current
            }
        override fun get(index: Int): Char {
            events.add("get:$index")
            return value[index]
        }
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = error("unexpected subsequence")
    }
    for (input in listOf("", "abz", "\u0000\uD800\uDC00")) {
        val receiver = MapIndexedText(input)
        val result: List<Pair<Int, Int>> = receiver.mapIndexed { index, c ->
            receiver.events.add("transform:$index:${c.code}")
            index to c.code
        }
        println(result)
        println(receiver.events)
        val nullable: List<String?> = receiver.mapIndexed { index, c -> if (index % 2 == 0) null else c.toString() }
        println(nullable)
    }
    for (replacement in listOf("abz", "a", "")) {
        val receiver = MapIndexedText("ab")
        try {
            val result: List<Int?> = receiver.mapIndexed { index, c ->
                receiver.events.add("transform:$index:${c.code}")
                if (index == 0) receiver.value = replacement
                if (index == 0) null else c.code
            }
            println(result)
        } catch (_: IndexOutOfBoundsException) { println("mapIndexed:index-error") }
        println(receiver.events)
    }
    for (first in listOf(0, 1, 3)) {
        val receiver = MapIndexedText("ab", first)
        try { println(receiver.mapIndexed { index, c -> receiver.events.add("transform:$index:${c.code}"); index }) }
        catch (_: IndexOutOfBoundsException) { println("mapIndexed:length-index-error") }
        println(receiver.events)
    }
    val mapIndexedFailureReceiver = MapIndexedText("ab")
    try { mapIndexedFailureReceiver.mapIndexed { index, c -> mapIndexedFailureReceiver.events.add("transform:$index:${c.code}"); if (index == 1) error("mapIndexed:callback"); c } }
    catch (e: IllegalStateException) { println("${e.message}:${mapIndexedFailureReceiver.events}") }
    fun mapIndexedNonlocal(): String {
        val receiver: CharSequence = "ab"
        receiver.mapIndexed { index, _ -> if (index == 1) return "mapIndexed:return"; index }
        return "missed"
    }
    println(mapIndexedNonlocal())
    println("abc".mapNotNull { if (it != 'b') it else null })
    println("xyz".mapNotNull { if (it == 'a') it else null })
    println("".mapNotNull { it })
    class MapNotNullText(var value: String) : CharSequence {
        val events = mutableListOf<String>()
        override val length: Int
            get() { events.add("length:${value.length}"); return value.length }
        override fun get(index: Int): Char {
            events.add("get:$index")
            return value[index]
        }
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = error("unexpected subsequence")
    }
    for (input in listOf("", "abz", "\u0000\uD800\uDC00", "zzz")) {
        val receiver = MapNotNullText(input)
        val result: List<Int> = receiver.mapNotNull { c ->
            receiver.events.add("transform:${c.code}")
            if (c == 'z') null else c.code
        }
        println(result)
        println(receiver.events)
        val allNull: List<String> = receiver.mapNotNull { null }
        println(allNull)
    }
    for (replacement in listOf("abz", "a", "")) {
        val receiver = MapNotNullText("ab")
        var calls = 0
        try {
            val result: List<String> = receiver.mapNotNull { c ->
                receiver.events.add("transform:${c.code}")
                if (calls++ == 0) receiver.value = replacement
                if (c == 'a') null else c.toString()
            }
            println(result)
        } catch (_: IndexOutOfBoundsException) { println("mapNotNull:index-error") }
        println(receiver.events)
    }
    val receiver = MapNotNullText("ab")
    try {
        receiver.mapNotNull<Int> { c -> receiver.events.add("transform:${c.code}"); if (c == 'b') error("mapNotNull:callback"); null }
    } catch (e: IllegalStateException) { println("${e.message}:${receiver.events}") }
    val pairResults: List<Pair<Char, Int>> = "ab".mapNotNull { c -> if (c == 'a') c to c.code else null }
    println(pairResults)
    fun mapNotNullNonlocal(): String {
        val receiver: CharSequence = "ab"
        receiver.mapNotNull<Int> { if (it == 'b') return "mapNotNull:return"; null }
        return "missed"
    }
    println(mapNotNullNonlocal())
}

private fun scanCharSequenceWithNone(source: CharSequence): String {
    val none = source.none { if (it == 'x') return "nonlocal"; it == 'y' }
    return if (none) "none" else "matched"
}

private fun caseEdgeStringHOFAggregates() {
    println("abc".all { it != 'z' })
    println("abc".all { it == 'a' })
    println("".all { it == 'a' })
    println("abc".any { it == 'b' })
    println("abc".any { it == 'z' })
    println("".any { it == 'a' })
    println("abc".none { it == '0' })
    println("abc".none { it == 'b' })
    println("".none { it == 'a' })
    println(scanCharSequenceWithNone("abx"))
    println(scanCharSequenceWithNone("ab"))
    println(scanCharSequenceWithNone("aby"))
    println(scanCharSequenceWithNone(""))
    println("hello".count { it == 'l' })
    println("hello".count { it == 'z' })
    println("".count { it == 'a' })
    class SelectorMinText(var value: String, private val replacement: String?, private val mutateAt: Int) : CharSequence {
        val visits = mutableListOf<String>()
        private var calls = 0
        override val length: Int
            get() { visits.add("length:${value.length}"); return value.length }
        override fun get(index: Int): Char {
            visits.add("get:$index")
            return value[index]
        }
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = error("unused")
        fun selected(ch: Char) {
            visits.add("selector:${ch.code}")
            calls++
            if (calls == mutateAt && replacement != null) value = replacement
        }
    }
    val minScenarios = listOf(
        Triple("", null, 0), Triple("\u0000", null, 0),
        Triple("ab", "abc", 1), Triple("ab", "abc", 2),
        Triple("abc", "a", 2), Triple("\u0000ab", null, 0)
    )
    for ((initial, replacement, at) in minScenarios) {
        for (kind in 0..3) {
            for (nullable in listOf(false, true)) {
                val receiver: CharSequence = SelectorMinText(initial, replacement, at)
                val trace = receiver as SelectorMinText
                try {
                    when (kind) {
                        0 -> {
                            val selector: (Char) -> Double = { ch -> trace.selected(ch); if (ch == '\u0000') -0.0 else if (ch == 'b') Double.NaN else ch.code.toDouble() }
                            val minimum = if (nullable) receiver.minOfOrNull(selector) else receiver.minOf(selector)
                            println(minimum?.toBits())
                        }
                        1 -> {
                            val selector: (Char) -> Float = { ch -> trace.selected(ch); if (ch == '\u0000') -0.0f else if (ch == 'b') Float.NaN else ch.code.toFloat() }
                            val minimum = if (nullable) receiver.minOfOrNull(selector) else receiver.minOf(selector)
                            println(minimum?.toBits())
                        }
                        2 -> {
                            val selector: (Char) -> String = { ch -> trace.selected(ch); ch.code.toString() }
                            println(if (nullable) receiver.minOfOrNull<String>(selector) else receiver.minOf<String>(selector))
                        }
                        else -> {
                            val selector: (Char) -> String? = { ch -> trace.selected(ch); if (ch == '\u0000') null else ch.code.toString() }
                            val order = Comparator<String?> { lhs, rhs ->
                                trace.visits.add("compare:$lhs:$rhs")
                                if (lhs == null) { if (rhs == null) 0 else -1 }
                                else if (rhs == null) 1 else lhs.compareTo(rhs)
                            }
                            println(if (nullable) receiver.minOfWithOrNull(order, selector) else receiver.minOfWith(order, selector))
                        }
                    }
                } catch (_: IndexOutOfBoundsException) { println("selector-min:index-error") }
                catch (error: NoSuchElementException) { println("selector-min:empty:${error.message}") }
                println(trace.visits)
            }
        }
    }
    val minFailure = SelectorMinText("abc", null, 0)
    val failingSelector: (Char) -> Double = { ch ->
        minFailure.selected(ch)
        if (ch == 'b') error("minimum-selector-failure")
        ch.code.toDouble()
    }
    try { minFailure.minOf(failingSelector) }
    catch (error: IllegalStateException) { println(error.message) }
    println(minFailure.visits)
    val compareFailure = SelectorMinText("abc", null, 0)
    val failingOrder = Comparator<String> { lhs, rhs ->
        compareFailure.visits.add("compare:$lhs:$rhs")
        error("minimum-compare-failure")
    }
    try { compareFailure.minOfWith(failingOrder) { ch -> compareFailure.selected(ch); ch.code.toString() } }
    catch (error: IllegalStateException) { println(error.message) }
    println(compareFailure.visits)
    val nulOnly: CharSequence = "\u0000"
    val nulMixed: CharSequence = "\u0000a\u0000"
    println(nulOnly.max().code)
    println(nulMixed.max().code)
    val empty: CharSequence = ""
    println(empty.maxOrNull())
    try { empty.max(); println("unexpected") }
    catch (error: NoSuchElementException) { println("max-empty:${error.message}") }

    class TracedExtremaText(private val value: String) : CharSequence {
        val events = mutableListOf<String>()
        override val length: Int
            get() { events.add("length"); return value.length }
        override fun get(index: Int): Char {
            events.add("get:$index")
            return value[index]
        }
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = error("unexpected subsequence")
    }
    val maxText = TracedExtremaText("baab")
    println(maxText.max())
    println(maxText.events)
    val maxNullableText = TracedExtremaText("baab")
    println(maxNullableText.maxOrNull())
    println(maxNullableText.events)
}

private fun caseEdgeStringHOFFindFindLast() {
    println("hello".find { it == 'l' })
    println("hello".find { it == 'z' })
    println("".find { it == 'a' })
    println("hello".findLast { it == 'l' })
    println("hello".findLast { it == 'z' })
    println("".findLast { it == 'a' })
    class FindText(initial: String) : CharSequence {
        var value = initial
        val events = mutableListOf<String>()
        override val length: Int
            get() { events.add("length:${value.length}"); return value.length }
        override fun get(index: Int): Char {
            events.add("get:$index")
            return value[index]
        }
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = error("unexpected subsequence")
    }
    for (pair in listOf("ab" to "abz", "abc" to "a", "abc" to "abc", "" to "z", "\u0000a" to "\u0000a")) {
        for (reverse in listOf(false, true)) {
            val receiver = FindText(pair.first)
            var calls = 0
            val predicate: (Char) -> Boolean = { char ->
                receiver.events.add("predicate:${char.code}")
                if (calls++ == 0) receiver.value = pair.second
                char == 'z' || char == '\u0000'
            }
            try {
                val found = if (reverse) receiver.findLast(predicate) else receiver.find(predicate)
                println(found?.code)
            } catch (_: IndexOutOfBoundsException) { println("find:index-error") }
            println(receiver.events)
        }
    }
    for (reverse in listOf(false, true)) {
        val receiver = FindText("ab")
        val predicate: (Char) -> Boolean = { char ->
            receiver.events.add("predicate:${char.code}")
            error("find:callback")
        }
        try {
            if (reverse) receiver.findLast(predicate) else receiver.find(predicate)
        } catch (error: IllegalStateException) { println(error.message) }
        println(receiver.events)
    }
    fun findReturn(): String {
        "ab".find { if (it == 'a') return "find:nonlocal"; false }
        return "missed"
    }
    fun findLastReturn(): String {
        "ab".findLast { if (it == 'b') return "findLast:nonlocal"; false }
        return "missed"
    }
    println(findReturn())
    println(findLastReturn())
}

class Solver {
    private fun calibrationValue(row: String): Int = "${row.first { it.isDigit() }}${row.last { it.isDigit() }}".toInt()

    private fun calibrationWithLocals(row: String): Int {
        val first = row.first { it.isDigit() }
        val last = row.last { it.isDigit() }
        return "$first$last".toInt()
    }

    fun run(): Int = calibrationValue("a1b2")
    fun runWithLocals(): Int = calibrationWithLocals("a1b2")
    fun solvePart1(): Int = listOf("1abc2", "pqr3stu8vwx", "a1b2c3d4e5f", "treb7uchet").sumOf { calibrationValue(it) }
    fun solvePart2(): Int = listOf("219", "823", "123", "214", "49872", "18234", "76").sumOf { calibrationValue(it) }
}

private fun caseEdgeStringHOFFirstLastSingle() {
    println(Solver().run())
    println(Solver().runWithLocals())
    println(Solver().solvePart1())
    println(Solver().solvePart2())

    println("abc".first())
    println("abc".last())
    println("a".single())
    println("abc".first { it > 'a' })
    println("abc".last { it < 'c' })
    println("abc".single { it == 'b' })

    val firstVisits = mutableListOf<Int>()
    val text = "a\uD83D\uDF1Fb"
    println(text.first { c -> firstVisits.add(c.code); c == 'b' }.code)
    println(firstVisits)
    val lastVisits = mutableListOf<Int>()
    println(text.last { c -> lastVisits.add(c.code); c == 'a' }.code)
    println(lastVisits)
    fun nonLocal(): String {
        "abc".first { c -> if (c == 'b') return "short"; false }
        return "unexpected"
    }
    println(nonLocal())
}

private fun caseEdgeStringHOFNullable() {
    println("abc".firstOrNull())
    println("".firstOrNull())
    println("abc".lastOrNull())
    println("".lastOrNull())
    println("a".singleOrNull())
    println("".singleOrNull())
    println("ab".singleOrNull())
    println("abc".singleOrNull())
    println("abc".firstOrNull { it == 'b' })
    println("abc".firstOrNull { it == 'z' })
    println("abc".lastOrNull { it < 'c' })
    println("abc".lastOrNull { it == 'z' })
    println("abc".singleOrNull { it == 'b' })
    println("abc".singleOrNull { it > 'a' })
    println("abc".getOrNull(1))
    println("abc".getOrNull(-1))
    println("abc".getOrNull(3))
    println("hello🌟".lastOrNull())

    class SelectorText(initial: String, private val atZero: String?) : CharSequence {
        var value = initial
        val events = mutableListOf<String>()
        override val length: Int
            get() { events.add("length:${value.length}"); return value.length }
        override fun get(index: Int): Char {
            events.add("get:$index")
            val c = value[index]
            if (index == 0 && atZero != null) value = atZero
            return c
        }
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = error("unused")
    }
    for ((initial, atZero) in listOf("" to null, "\u0000" to null, "baC" to null, "ab" to "abz", "abc" to "a", "\uD800\u0000\uDC00" to null)) {
        for (maximum in listOf(false, true)) {
            for (nullable in listOf(false, true)) {
                val receiver: CharSequence = SelectorText(initial, atZero)
                val trace = receiver as SelectorText
                val selector: (Char) -> Int = { ch -> trace.events.add("key:${ch.code}"); ch.code % 2 }
                try {
                    val result = if (maximum) {
                        if (nullable) receiver.maxByOrNull(selector) else receiver.maxBy(selector)
                    } else {
                        if (nullable) receiver.minByOrNull(selector) else receiver.minBy(selector)
                    }
                    println("by:${result?.code}")
                } catch (_: IndexOutOfBoundsException) { println("by:index-error") }
                catch (error: NoSuchElementException) { println("by:empty:${error.message}") }
                println(trace.events)
            }
        }
    }
    fun selectorExit(source: CharSequence, maximum: Boolean): String {
        if (maximum) source.maxBy<Int> { return "max-exit" }
        else source.minBy<Int> { return "min-exit" }
        return "unexpected"
    }
    println(selectorExit("ab", true))
    println(selectorExit("ab", false))
    val failingSelector: CharSequence = "ab"
    try { failingSelector.maxBy<Int> { error("max-key") } }
    catch (error: IllegalStateException) { println(error.message) }
    try { failingSelector.minBy<Int> { error("min-key") } }
    catch (error: IllegalStateException) { println(error.message) }

    val visited = mutableListOf<Char>()
    println("abc".firstOrNull { c -> visited.add(c); false })
    println(visited)
    visited.clear()
    println("abc".lastOrNull { c -> visited.add(c); false })
    println(visited)
    try {
        "abc".first { it == 'z' }
        println("unexpected")
    } catch (e: NoSuchElementException) {
        println(e.message)
    }
    try {
        "abc".last { it == 'z' }
        println("unexpected")
    } catch (e: NoSuchElementException) {
        println(e.message)
    }
    val minNul: CharSequence = "\u0000"
    val minMixed: CharSequence = "\u0000a\u0000"
    println(minNul.min().code)
    println(minMixed.min().code)
    val minCodeUnits: CharSequence = "\uD800\u0000\uDC00"
    println(minCodeUnits.min().code)
    println(minCodeUnits.minOrNull()?.code)
    val minSurrogates: CharSequence = "\uDC00\uD800"
    println(minSurrogates.min().code)
    println(minSurrogates.minOrNull()?.code)
    val minEmpty: CharSequence = ""
    println(minEmpty.minOrNull())
    try { minEmpty.min(); println("unexpected") }
    catch (error: NoSuchElementException) { println("min-empty:${error.message}") }
    class MutableMinText(initial: String, private val mutate: String) : CharSequence {
        var value = initial
        val events = mutableListOf<String>()
        override val length: Int
            get() { events.add("length:${value.length}"); return value.length }
        override fun get(index: Int): Char {
            events.add("get:$index")
            val c = value[index]
            if (index == 1) value = mutate
            return c
        }
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = error("unexpected subsequence")
    }
    for (pair in listOf("cd" to "cda", "cde" to "c", "baab" to "baab")) {
        val required = MutableMinText(pair.first, pair.second)
        try { println("min:${required.min().code}") }
        catch (_: IndexOutOfBoundsException) { println("min:index-error") }
        println(required.events)
        val nullable = MutableMinText(pair.first, pair.second)
        try { println("minOrNull:${nullable.minOrNull()?.code}") }
        catch (_: IndexOutOfBoundsException) { println("minOrNull:index-error") }
        println(nullable.events)
    }
}

private fun caseEdgeStringHOFPartition() {
    val p1 = "hello".partition { it == 'l' }
    println(p1.first)
    println(p1.second)
    val p2 = "".partition { it == 'a' }
    println(p2.first)
    println(p2.second)
    val p3 = "aaa".partition { it == 'a' }
    println(p3.first)
    println(p3.second)
    val p4 = "bbb".partition { it == 'a' }
    println(p4.first)
    println(p4.second)
    class PartitionText(var value: String) : CharSequence {
        val events = mutableListOf<String>()
        override val length: Int
            get() { events.add("length:${value.length}"); return value.length }
        override fun get(index: Int): Char {
            events.add("get:$index")
            return value[index]
        }
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = error("unexpected subsequence")
    }
    for (input in listOf("", "abz", "\u0000\uD800\uDC00", "zzz")) {
        val receiver = PartitionText(input)
        val pair: Pair<CharSequence, CharSequence> = receiver.partition { c ->
            receiver.events.add("predicate:${c.code}")
            c == 'z'
        }
        println("${pair.first.map { it.code }}:${pair.second.map { it.code }}")
        println("${pair.first is StringBuilder}:${pair.second is StringBuilder}:${pair.first === pair.second}:${receiver.events}")
        if (pair.first is StringBuilder && pair.second is StringBuilder) {
            (pair.first as StringBuilder).append('!')
            (pair.second as StringBuilder).append('?')
            println("${pair.first.map { it.code }}:${pair.second.map { it.code }}")
        }
        println(receiver.value.map { it.code })
    }
    for (replacement in listOf("abz", "a", "")) {
        val receiver = PartitionText("ab")
        var calls = 0
        try {
            val pair = receiver.partition { c ->
                receiver.events.add("predicate:${c.code}")
                if (calls++ == 0) receiver.value = replacement
                c == 'z'
            }
            println("${pair.first.map { it.code }}:${pair.second.map { it.code }}")
        } catch (_: IndexOutOfBoundsException) { println("partition:index-error") }
        println(receiver.events)
    }
    val receiver = PartitionText("ab")
    try {
        receiver.partition { c -> receiver.events.add("predicate:${c.code}"); if (c == 'b') error("partition:callback"); true }
    } catch (e: IllegalStateException) { println("${e.message}:${receiver.events}") }
    val stringPair: Pair<String, String> = "az".partition { it == 'z' }
    println("${stringPair.first}:${stringPair.second}")
    fun partitionSequenceNonlocal(): String {
        val receiver: CharSequence = "ab"
        receiver.partition { if (it == 'b') return "partition:sequence-return"; false }
        return "missed"
    }
    fun partitionStringNonlocal(): String {
        "ab".partition { if (it == 'b') return "partition:string-return"; false }
        return "missed"
    }
    println(partitionSequenceNonlocal())
    println(partitionStringNonlocal())
}

private fun caseEdgeStringHOFReduce() {
    println("abc".reduce { acc, c -> if (acc == 'b') acc else c })
    println("x".reduce { acc, c -> acc })
    println("abc".reduce { acc, c -> acc })
    class ForwardText(initial: String, private val atZero: String?) : CharSequence {
        var value = initial
        val events = mutableListOf<String>()
        override val length: Int
            get() { events.add("length:${value.length}"); return value.length }
        override fun get(index: Int): Char {
            events.add("get:$index")
            val char = value[index]
            if (index == 0 && atZero != null) value = atZero
            return char
        }
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = error("unexpected subsequence")
    }
    val scenarios = listOf(
        Triple("ab", "abz", null), Triple("abc", "a", null), Triple("abc", "", null),
        Triple("ab", null, "abz"), Triple("abc", null, "a"), Triple("abc", null, null),
        Triple("\u0000", null, null), Triple("a\u0000", null, null), Triple("", "z", null)
    )
    for ((initial, atZero, atCallback) in scenarios) {
        for (nullable in listOf(false, true)) {
            val receiver = ForwardText(initial, atZero)
            var calls = 0
            val operation: (Char, Char) -> Char = { acc, char ->
                receiver.events.add("op:${acc.code}:${char.code}")
                if (calls++ == 0 && atCallback != null) receiver.value = atCallback
                char
            }
            try {
                val result = if (nullable) receiver.reduceOrNull(operation) else receiver.reduce(operation)
                println(result?.code)
            } catch (_: IndexOutOfBoundsException) { println("reduce:index-error") }
            catch (error: UnsupportedOperationException) { println(error.message) }
            println(receiver.events)
        }
    }
    for (nullable in listOf(false, true)) {
        val receiver = ForwardText("ab", null)
        val operation: (Char, Char) -> Char = { acc, char ->
            receiver.events.add("op:${acc.code}:${char.code}")
            error("reduce:callback")
        }
        try {
            if (nullable) receiver.reduceOrNull(operation) else receiver.reduce(operation)
        } catch (error: IllegalStateException) { println(error.message) }
        println(receiver.events)
    }
    fun reduceForwardReturn(): String {
        "ab".reduce { _, _ -> return "reduce:nonlocal" }
        return "missed"
    }
    fun reduceForwardNullableReturn(): String {
        "ab".reduceOrNull { _, _ -> return "reduceOrNull:nonlocal" }
        return "missed"
    }
    println(reduceForwardReturn())
    println(reduceForwardNullableReturn())
    val codeUnits: CharSequence = "\uD800\u0000\uDC00"
    println(codeUnits.reduce { _, _ -> '\u0000' }.code)
    println(codeUnits.reduceOrNull { _, _ -> '\u0000' }?.code)
    println(codeUnits.reduce { _, value -> value }.code)
    println(codeUnits.reduceOrNull { _, value -> value }?.code)
    fun customForwardReturn(): String {
        val receiver: CharSequence = ForwardText("ab", "abz")
        receiver.reduce { _, value -> return "reduce:typed:" + value }
        return "missed"
    }
    println(customForwardReturn())
}

private fun caseEdgeStringHOFTakeDropWhile() {
    println("abcde".takeWhile { it != 'c' })
    println("".takeWhile { it != 'c' })
    println("abcde".takeWhile { it != 'z' })
    println("".dropWhile { it == 'a' })
    println("aaabbc".dropWhile { it == 'a' })
    println("abcde".dropWhile { it == 'z' })
    println("aaaaa".dropWhile { it == 'a' })
    fun stringTakeWhileExit(source: String): String {
        source.takeWhile { if (it == 'b') return "take-exit"; true }
        return "unexpected"
    }
    fun stringTakeLastWhileExit(source: String): String {
        source.takeLastWhile { if (it == 'b') return "take-last-exit"; true }
        return "unexpected"
    }
    fun stringDropWhileExit(source: String): String {
        source.dropWhile { if (it == 'b') return "drop-exit"; true }
        return "unexpected"
    }
    fun stringDropLastWhileExit(source: String): String {
        source.dropLastWhile { if (it == 'b') return "drop-last-exit"; true }
        return "unexpected"
    }
    println(stringTakeWhileExit("abc"))
    println(stringTakeLastWhileExit("abc"))
    println(stringDropWhileExit("abc"))
    println(stringDropLastWhileExit("abc"))
    val whileText: String = "\u0000ab\uD800"
    for (kind in 0..3) {
        val visits = mutableListOf<Int>()
        val predicate: (Char) -> Boolean = { ch -> visits.add(ch.code); ch != 'a' }
        val result: String = when (kind) {
            0 -> whileText.takeWhile(predicate)
            1 -> whileText.takeLastWhile(predicate)
            2 -> whileText.dropWhile(predicate)
            else -> whileText.dropLastWhile(predicate)
        }
        println(result.map { it.code })
        println(visits)
    }
    val exceptionText: String = "abc"
    try { exceptionText.takeLastWhile { if (it == 'b') error("while-predicate-failure"); true } }
    catch (error: IllegalStateException) { println(error.message) }
}

private fun caseStringPredicateSliceBoundaries() {
    fun checkSlice(text: String, stop: Int, fail: Boolean) {
        for (kind in 0..3) {
            val visits = mutableListOf<Int>()
            val failure = IllegalStateException("predicate")
            val predicate: (Char) -> Boolean = { ch ->
                visits.add(ch.code)
                if (fail && visits.size == stop) throw failure
                visits.size != stop
            }
            try {
                val result: String = when (kind) {
                    0 -> text.takeWhile(predicate)
                    1 -> text.takeLastWhile(predicate)
                    2 -> text.dropWhile(predicate)
                    else -> text.dropLastWhile(predicate)
                }
                println(result.map { it.code })
            } catch (caught: IllegalStateException) {
                println(caught === failure)
            }
            println(visits)
        }
    }
    checkSlice("", 1, true)
    checkSlice("abc", 1, false)
    checkSlice("\u0000\uD83D\uDE00\u0000", 3, false)
    checkSlice("\uDC00a\uD800", 2, false)
    checkSlice("\uD800\u0000\uDC00", 4, false)
    checkSlice("\u0000\uD83D\uDE00\u0000", 2, true)
}

private fun caseEdgeStringPureKotlinAccessors() {
    val s = "hello"
    println(s.first())
    println(s.last())
    println(s.getOrNull(-1))
    println(s.getOrNull(0))
    println(s.getOrNull(4))
    println(s.getOrNull(5))

    val singleChar = "x"
    println(singleChar.single())
    println(singleChar.singleOrNull())
    println(s.singleOrNull())

    try {
        "".first()
    } catch (e: NoSuchElementException) {
        println("NoSuchElementException")
        println("empty-first-caught")
    }

    try {
        "".last()
    } catch (e: NoSuchElementException) {
        println("NoSuchElementException")
        println("empty-last-caught")
    }

    try {
        "abc".single()
    } catch (e: IllegalArgumentException) {
        println("IllegalArgumentException")
        println("multi-single-caught")
    }

    val t: String? = "True"
    val f: String? = "False"
    val n: String? = null
    println(t.toBoolean())
    println(f.toBoolean())
    println(n.toBoolean())
    println("true".toBooleanStrict())
    println("false".toBooleanStrict())
    println("invalid".toBooleanStrictOrNull())

    try {
        "not-bool".toBooleanStrict()
    } catch (e: IllegalArgumentException) {
        println("IllegalArgumentException")
        println("strict-bool-caught")
    }
}

private fun caseEdgeStringPureKotlinNumberParsing() {
    println("42".toInt())
    println("invalid".toIntOrNull())
    println("123456789012".toLong())
    println("bad".toLongOrNull())
    println("100".toShort())
    println("32767".toShort())
    println("7fff".toShort(16))
    println("bad".toShortOrNull())
    println("40000".toShortOrNull())
    println("120".toByte())
    println("7f".toByte(16))
    println("bad".toByteOrNull())
    println("200".toByteOrNull())
    println("255".toUByte())
    println("ff".toUByte(16))
    println("bad".toUByteOrNull())
    println("256".toUByteOrNull())
    println("65535".toUShort())
    println("ffff".toUShort(16))
    println("bad".toUShortOrNull())
    println("65536".toUShortOrNull())
    println("4000000000".toUInt())
    println("bad".toUIntOrNull())
    println("10000000000000000000".toULong())
    println("bad".toULongOrNull())

    try {
        "128".toByte()
    } catch (e: NumberFormatException) {
        println("NumberFormatException")
        println("byte-out-of-range-caught")
    }

    try {
        "32768".toShort()
    } catch (e: NumberFormatException) {
        println("NumberFormatException")
        println("short-out-of-range-caught")
    }
}

@OptIn(ExperimentalEncodingApi::class)
fun encodeRange(source: ByteArray): String = Base64.Default.encode(source, 1, 4)

@OptIn(ExperimentalEncodingApi::class)
fun encodeToByteArrayRange(source: ByteArray): ByteArray =
    Base64.Default.encodeToByteArray(source, 1, 4)

@OptIn(ExperimentalEncodingApi::class)
fun encodeIntoByteArrayRange(source: ByteArray): String {
    val destination = ByteArray(8)
    val count = Base64.Default.encodeIntoByteArray(source, destination, 2, 1, 4)
    return count.toString() + ":" + destination.decodeToString(2, 2 + count)
}

@OptIn(ExperimentalEncodingApi::class)
fun encodeToAppendableRange(source: ByteArray, destination: Appendable): Appendable =
    Base64.Default.encodeToAppendable(source, destination, 1, 4)

@OptIn(ExperimentalEncodingApi::class)
fun decodeByteArrayRange(source: ByteArray): ByteArray = Base64.Default.decode(source, 1, 5)

@OptIn(ExperimentalEncodingApi::class)
fun decodeIntoByteArrayRange(source: ByteArray): String {
    val destination = ByteArray(6)
    val count = Base64.Default.decodeIntoByteArray(source, destination, 2, 1, 5)
    return count.toString() + ":" + destination.decodeToString(2, 2 + count)
}

@OptIn(ExperimentalEncodingApi::class)
fun decodeCharSequenceRange(source: CharSequence): ByteArray = Base64.Default.decode(source, 1, 5)

@OptIn(ExperimentalEncodingApi::class)
fun decodeIntoCharSequenceRange(source: CharSequence): String {
    val destination = ByteArray(6)
    val count = Base64.Default.decodeIntoByteArray(source, destination, 2, 1, 5)
    return count.toString() + ":" + destination.decodeToString(2, 2 + count)
}

@OptIn(ExperimentalEncodingApi::class)
private fun caseEdgeBase64RangeAndDestinationAPIs() {
    val source = "xfoob".encodeToByteArray()
    val encodedText = "xZm9vyy"
    println(encodeRange(source))
    println(encodeToByteArrayRange(source).decodeToString())
    println(encodeIntoByteArrayRange(source))
    println(encodeToAppendableRange(source, StringBuilder("prefix:")).toString())
    println(decodeByteArrayRange(encodedText.encodeToByteArray()).decodeToString())
    println(decodeIntoByteArrayRange(encodedText.encodeToByteArray()))
    println(decodeCharSequenceRange(encodedText).decodeToString())
    println(decodeIntoCharSequenceRange(encodedText))
}

@OptIn(ExperimentalStdlibApi::class)
private fun caseEdgeEncodingEdgeCases() {
    val original = "こんにちは"
    val encoded = original.encodeToByteArray()
    println(encoded.decodeToString())

    val ascii = "ABC".encodeToByteArray()
    println(String(ascii, Charsets.US_ASCII))

    val hex = 255.toHexString()
    println(hex)
    println(hex.hexToInt())
    println("ffff".hexToShort())
    println("ff".hexToUByte().toInt())
    println("ffff".hexToUShort().toInt())
    println("ff".toUByteOrNull(16)?.toInt() ?: -1)
    println("100".toUByteOrNull(16)?.toInt() ?: -1)
    println("ffff".toUShortOrNull(16)?.toInt() ?: -1)
    println("10000".toUShortOrNull(16)?.toInt() ?: -1)
    println("ffffffff".toUIntOrNull(16)?.toLong() ?: -1L)
    println("100000000".toUIntOrNull(16)?.toLong() ?: -1L)
    println("ffffffffffffffff".toULongOrNull(16) ?: 0uL)
    println("10000000000000000".toULongOrNull(16) ?: 1uL)
    println("ffffffff".hexToUInt())
    println("ffffffffffffffff".hexToULong())
    val ubytes = "00ff".hexToUByteArray()
    println(ubytes.size)
    println(ubytes[1])
    try {
        println("gg".hexToInt())
    } catch (e: Throwable) {
        println("${e::class.simpleName}")
        println("caught")
    }
}

private fun caseEdgeDecodeToStringRangeEdgeCases() {
    val bytes = "abcdef".encodeToByteArray()
    println(bytes.decodeToString(1, 4))
    println(bytes.decodeToString(0, 6, true))

    val malformed = byteArrayOf((-61).toByte(), 40.toByte())
    println(malformed.decodeToString(0, 2, false).length > 0)
    try {
        println(malformed.decodeToString(0, 2, true))
    } catch (e: Exception) {
        println("${e::class.simpleName}")
        println("caught: ${e.message}")
        println(e is kotlin.text.CharacterCodingException)
    }
}

fun firstFromSequence(value: CharSequence): String {
    return value.firstNotNullOf<String> { ch -> if (ch == 'b') "bee" else null }
}

private fun caseEdgeKotlinTextFirstNotNullOfEdgeCases() {
    println(firstFromSequence("abc"))
    println("kotlin".firstNotNullOf<String> { ch -> if (ch == 't') "tea" else null })
    try {
        println("abc".firstNotNullOf<String> { ch -> null })
    } catch (e: Throwable) {
        println("${e::class.simpleName}")
        println("missing")
    }
}

fun EdgeKotlinTextFirstNotNullOfOrNullEdgeCasesfirstFromSequence(value: CharSequence): String? {
    return value.firstNotNullOfOrNull<String> { ch -> if (ch == 'b') "bee" else null }
}

private fun caseEdgeKotlinTextFirstNotNullOfOrNullEdgeCases() {
    println(EdgeKotlinTextFirstNotNullOfOrNullEdgeCasesfirstFromSequence("abc"))
    println("kotlin".firstNotNullOfOrNull<String> { ch -> if (ch == 't') "tea" else null })
    println("abc".firstNotNullOfOrNull<String> { ch -> null } ?: "missing")
}

fun reduceFromSequence(value: CharSequence): Char {
    return value.reduceRightIndexed { index, ch, acc -> if (index == 1) ch else acc }
}

private fun caseEdgeKotlinTextReduceRightIndexedEdgeCases() {
    println(reduceFromSequence("abc"))
    println("abcd".reduceRightIndexed { index, ch, acc -> if (index == 0) ch else acc })
    try {
        println("".reduceRightIndexed { index, ch, acc -> if (index == 0) ch else acc })
    } catch (e: Throwable) {
        println("${e::class.simpleName}")
        println("empty")
    }
}

fun EdgeKotlinTextReduceRightIndexedOrNullEdgeCasesreduceFromSequence(value: CharSequence): Char? {
    return value.reduceRightIndexedOrNull { index, ch, acc -> if (index == 1) ch else acc }
}

private fun caseEdgeKotlinTextReduceRightIndexedOrNullEdgeCases() {
    println(EdgeKotlinTextReduceRightIndexedOrNullEdgeCasesreduceFromSequence("abc") ?: 'x')
    println("abcd".reduceRightIndexedOrNull { index, ch, acc -> if (index == 0) ch else acc } ?: 'x')
    println("".reduceRightIndexedOrNull { index, ch, acc -> if (index == 0) ch else acc } ?: 'x')
    class IndexedRightText(initial: String) : CharSequence {
        var value = initial
        val events = mutableListOf<String>()
        override val length: Int
            get() { events.add("length:${value.length}"); return value.length }
        override fun get(index: Int): Char {
            events.add("get:$index")
            return value[index]
        }
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = error("unexpected subsequence")
    }
    for (pair in listOf("abc" to "abcz", "abcd" to "a", "abc" to "abc", "\u0000" to "", "\u0000a" to "\u0000a", "" to "z")) {
        for (nullable in listOf(false, true)) {
            val receiver = IndexedRightText(pair.first)
            var calls = 0
            val operation: (Int, Char, Char) -> Char = { index, char, acc ->
                receiver.events.add("op:$index:${char.code}:${acc.code}")
                if (calls++ == 0) receiver.value = pair.second
                char
            }
            try {
                val result = if (nullable) receiver.reduceRightIndexedOrNull(operation) else receiver.reduceRightIndexed(operation)
                println(result?.code)
            } catch (_: IndexOutOfBoundsException) {
                println("reduceRightIndexed:index-error")
            } catch (error: UnsupportedOperationException) {
                println(error.message)
            }
            println(receiver.events)
        }
    }
    for (nullable in listOf(false, true)) {
        val receiver = IndexedRightText("ab")
        val operation: (Int, Char, Char) -> Char = { index, char, acc ->
            receiver.events.add("op:$index:${char.code}:${acc.code}")
            error("reduceRightIndexed:callback")
        }
        try {
            if (nullable) receiver.reduceRightIndexedOrNull(operation) else receiver.reduceRightIndexed(operation)
        } catch (error: IllegalStateException) { println(error.message) }
        println(receiver.events)
    }
    fun reduceRightIndexedReturn(): String {
        "ab".reduceRightIndexed { _, _, _ -> return "reduceRightIndexed:nonlocal" }
        return "missed"
    }
    fun reduceRightIndexedNullableReturn(): String {
        "ab".reduceRightIndexedOrNull { _, _, _ -> return "reduceRightIndexedOrNull:nonlocal" }
        return "missed"
    }
    println(reduceRightIndexedReturn())
    println(reduceRightIndexedNullableReturn())
}

fun EdgeKotlinTextReduceRightOrNullEdgeCasesreduceFromSequence(value: CharSequence): Char? {
    return value.reduceRightOrNull { ch, acc -> if (ch == 'b') ch else acc }
}

private fun caseEdgeKotlinTextReduceRightOrNullEdgeCases() {
    println(EdgeKotlinTextReduceRightOrNullEdgeCasesreduceFromSequence("abc") ?: 'x')
    println("abcd".reduceRightOrNull { ch, acc -> if (ch == 'a') ch else acc } ?: 'x')
    println("".reduceRightOrNull { ch, acc -> if (ch == 'a') ch else acc } ?: 'x')
    class RightText(initial: String) : CharSequence {
        var value = initial
        val events = mutableListOf<String>()
        override val length: Int
            get() { events.add("length:${value.length}"); return value.length }
        override fun get(index: Int): Char {
            events.add("get:$index")
            return value[index]
        }
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = error("unexpected subsequence")
    }
    for (pair in listOf("abc" to "abcz", "abcd" to "a", "abc" to "abc", "\u0000" to "", "\u0000a" to "\u0000a", "" to "z")) {
        for (nullable in listOf(false, true)) {
            val receiver = RightText(pair.first)
            var calls = 0
            val operation: (Char, Char) -> Char = { char, acc ->
                receiver.events.add("op:${char.code}:${acc.code}")
                if (calls++ == 0) receiver.value = pair.second
                char
            }
            try {
                val result = if (nullable) receiver.reduceRightOrNull(operation) else receiver.reduceRight(operation)
                println(result?.code)
            } catch (_: IndexOutOfBoundsException) {
                println("reduceRight:index-error")
            } catch (error: UnsupportedOperationException) {
                println(error.message)
            }
            println(receiver.events)
        }
    }
    for (nullable in listOf(false, true)) {
        val receiver = RightText("ab")
        val operation: (Char, Char) -> Char = { char, acc ->
            receiver.events.add("op:${char.code}:${acc.code}")
            error("reduceRight:callback")
        }
        try {
            if (nullable) receiver.reduceRightOrNull(operation) else receiver.reduceRight(operation)
        } catch (error: IllegalStateException) { println(error.message) }
        println(receiver.events)
    }
    fun reduceRightReturn(): String {
        "ab".reduceRight { _, _ -> return "reduceRight:nonlocal" }
        return "missed"
    }
    fun reduceRightNullableReturn(): String {
        "ab".reduceRightOrNull { _, _ -> return "reduceRightOrNull:nonlocal" }
        return "missed"
    }
    println(reduceRightReturn())
    println(reduceRightNullableReturn())
}

fun EdgeKotlinTextSumByEdgeCasessumFromSequence(value: CharSequence): Int {
    return value.sumBy { if (it == 'a') 10 else 1 }
}

private fun caseEdgeKotlinTextSumByEdgeCases() {
    println(EdgeKotlinTextSumByEdgeCasessumFromSequence("aba"))
    println("bbb".sumBy { ch -> if (ch == 'b') 3 else 0 })
    println("".sumBy { 1 })
}

fun EdgeKotlinTextSumByDoubleEdgeCasessumFromSequence(value: CharSequence): Double {
    return value.sumByDouble { if (it == 'a') 1.5 else 0.25 }
}

private fun caseEdgeKotlinTextSumByDoubleEdgeCases() {
    println(EdgeKotlinTextSumByDoubleEdgeCasessumFromSequence("aba"))
    println("bbb".sumByDouble { ch -> if (ch == 'b') 2.0 else 0.0 })
    println("".sumByDouble { 1.0 })
    class SumText(var value: String) : CharSequence {
        val events = mutableListOf<String>()
        override val length: Int
            get() { events.add("length:${value.length}"); return value.length }
        override fun get(index: Int): Char {
            events.add("get:$index")
            return value[index]
        }
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = error("unused")
    }
    for (replace in listOf("abc", "")) {
        for (double in listOf(false, true)) {
            val receiver: CharSequence = SumText("ab")
            val trace = receiver as SumText
            if (double) {
                println(receiver.sumByDouble { ch ->
                    trace.events.add("sum:${ch.code}")
                    if (ch == 'a') trace.value = replace
                    ch.code.toDouble()
                })
            } else {
                println(receiver.sumBy { ch ->
                    trace.events.add("sum:${ch.code}")
                    if (ch == 'a') trace.value = replace
                    ch.code
                })
            }
            println(trace.events)
        }
    }
    val extrema: CharSequence = "\u0000ab"
    println(extrema.sumBy { Int.MAX_VALUE })
    println(extrema.sumByDouble { if (it == '\u0000') Double.NaN else 1.0 }.isNaN())
    println(extrema.sumByDouble { if (it == 'a') Double.POSITIVE_INFINITY else Double.NEGATIVE_INFINITY }.isNaN())
    println(extrema.sumByDouble { -0.0 }.toBits())
    fun sumExit(source: CharSequence): String {
        source.sumBy { if (it == 'b') return "sum-exit"; 0 }
        return "unexpected"
    }
    fun sumDoubleExit(source: CharSequence): String {
        source.sumByDouble { if (it == 'b') return "sum-double-exit"; 0.0 }
        return "unexpected"
    }
    println(sumExit("abc"))
    println(sumDoubleExit("abc"))
    val fail: CharSequence = SumText("abc")
    val failTrace = fail as SumText
    try { fail.sumBy { ch -> failTrace.events.add("sum:${ch.code}"); if (ch == 'b') error("sum-selector-failure"); 1 } }
    catch (error: IllegalStateException) { println(error.message) }
    println(failTrace.events)
}

fun pairCount(value: CharSequence): Int {
    return value.zipWithNext().size
}

fun labels(value: CharSequence): List<String> {
    return value.zipWithNext { a, b -> "" + a + b }
}

private fun caseEdgeKotlinTextCharSequenceZipWithNextEdgeCases() {
    val cs: CharSequence = "abcd"
    val pairs = cs.zipWithNext()
    println(pairs.size)

    val transformed = cs.zipWithNext { a, b -> "" + a + b }
    println(transformed.size)
    println(transformed[0])
    println(transformed[2])

    println(pairCount("xy"))
    println(labels("xy")[0])
}

fun merge(a: String, b: CharSequence): List<String> {
    return a.zip(b) { x, y -> "" + x + y }
}

private fun caseEdgeKotlinTextCharSequenceZipEdgeCases() {
    // String.zip: basic count
    println("abc".zip("xyz").size)

    // Truncation at shorter string
    println("ab".zip("xyz").size)
    println("xyz".zip("ab").size)

    // Empty source returns empty list
    println("".zip("xyz").size)

    // Transform variant
    val joined = "abc".zip("XYZ") { a, b -> "" + a + b }
    println(joined.size)
    println(joined[0])
    println(joined[2])

    // CharSequence receiver
    val cs: CharSequence = "hello"
    println(cs.zip("hi").size)
    val csJoined = cs.zip("HI") { a, b -> "" + a + b }
    println(csJoined[0])
    println(csJoined[1])

    // Via helper function
    println(merge("abc", "123")[1])
}

private fun caseEdgeKotlinTextReplaceRangeEdgeCases() {
    // normal replace range
    println("abcde".replaceRange(1..3, "XY"))

    // replace empty range (insertion)
    println("abcde".replaceRange(2..1, "Z"))

    // replace whole string
    println("abc".replaceRange(0..2, "XYZ"))

    // out-of-range start: should throw
    try {
        println("abc".replaceRange(5..5, "X"))
    } catch (e: Throwable) {
        println("${e::class.simpleName}")
        println("oob-replaceRange-start")
    }

    // out-of-range end: should throw
    try {
        println("abc".replaceRange(0..10, "X"))
    } catch (e: Throwable) {
        println("${e::class.simpleName}")
        println("oob-replaceRange-end")
    }
    val accessTrace = mutableListOf<String>()
    fun poison(role: String): CharSequence = object : CharSequence {
        override val length: Int
            get() { accessTrace.add("$role:length"); throw IllegalStateException("$role:length") }
        override fun get(index: Int): Char {
            accessTrace.add("$role:get:$index")
            throw IllegalStateException("$role:get")
        }
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence {
            accessTrace.add("$role:subSequence")
            throw IllegalStateException("$role:subSequence")
        }
        override fun toString(): String {
            accessTrace.add("$role:toString")
            throw IllegalStateException("$role:toString")
        }
    }
    val poisonedSource = poison("source")
    val poisonedReplacement = poison("replacement")
    fun observeReversed(action: () -> CharSequence) {
        accessTrace.clear()
        try {
            action()
            println("unexpected")
        } catch (error: IndexOutOfBoundsException) {
            println(error.message)
        } catch (error: IllegalStateException) {
            println(error.message)
        }
        println(accessTrace)
    }
    observeReversed { poisonedSource.replaceRange(4, 2, poisonedReplacement) }
    observeReversed { poisonedSource.replaceRange(4..1, poisonedReplacement) }
    val utf16: CharSequence = "A😀B"
    println(utf16.replaceRange(1, 3, StringBuilder("X")).toString())
    println(utf16.replaceRange(1..2, "X").toString())
    println(utf16.replaceRange(1, 1, "!").toString())
    println(utf16.replaceRange(3..2, "!").toString())
}

private fun caseCharSequenceReplaceRangeAppendTrace() {
    for (mode in listOf("plain", "grow", "shrink", "throw-length", "throw-get", "invalid-start", "invalid-end", "utf16")) {
        val trace = mutableListOf<String>()
        fun observed(role: String, initial: String): CharSequence = object : CharSequence {
            var text = initial
            var reads = 0
            override val length: Int
                get() {
                    trace.add("$role:length")
                    reads++
                    if (role == "replacement" && mode == "throw-length" && reads == 2) error("length failed")
                    return text.length
                }
            override fun get(index: Int): Char {
                trace.add("$role:get:$index")
                if (role == "replacement" && mode == "throw-get" && index == 1) error("get failed")
                val value = text[index]
                if (role == "source" && index == 0 && mode == "grow") text += "z"
                if (role == "source" && index == 0 && mode == "shrink") text = text.substring(0, 1)
                return value
            }
            override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = error("unexpected slice")
            override fun toString(): String = error("unexpected render")
        }
        val source = observed("source", if (mode == "utf16") "A\uD83D\uDE00B" else "abcd")
        val replacement = observed("replacement", if (mode == "utf16") "\uD83D\uDE00" else "XY")
        val start = if (mode == "invalid-start") -1 else 1
        val end = if (mode == "invalid-end") 7 else if (mode == "utf16") 3 else 2
        try {
            val result = source.replaceRange(start, end, replacement)
            println(result.toString())
            println(result is StringBuilder)
        } catch (failure: IndexOutOfBoundsException) {
            println(failure.message)
        } catch (failure: IllegalStateException) {
            println(failure.message)
        }
        println(trace)
    }
}

private fun caseStringReplaceRangeCustomReplacementTrace() {
    for (mode in listOf("display-only", "render-throws", "throw-length", "throw-get", "invalid-start", "invalid-end", "reversed", "utf16", "range")) {
        val trace = mutableListOf<String>()
        val replacement: CharSequence = object : CharSequence {
            val text = if (mode == "utf16") "\uD83D\uDE00" else "XY"
            var reads = 0
            override val length: Int
                get() {
                    trace.add("length")
                    reads++
                    if (mode == "throw-length" && reads == 2) error("length failed")
                    return text.length
                }
            override fun get(index: Int): Char {
                trace.add("get:$index")
                if (mode == "throw-get" && index == 1) error("get failed")
                return text[index]
            }
            override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = error("unexpected slice")
            override fun toString(): String {
                trace.add("render")
                if (mode == "display-only") return "display"
                error("render failed")
            }
        }
        val source: String = if (mode == "utf16") "A\uD83D\uDE00B" else "abcd"
        val start = if (mode == "invalid-start") -1 else 1
        val end = when (mode) {
            "invalid-end" -> 7
            "reversed" -> 0
            "utf16" -> 3
            else -> 2
        }
        try {
            val result: String = if (mode == "range") source.replaceRange(1..2, replacement) else source.replaceRange(start, end, replacement)
            println(result)
        } catch (failure: IndexOutOfBoundsException) {
            println(failure.message)
        } catch (failure: IllegalStateException) {
            println(failure.message)
        }
        println(trace)
    }
}

fun marker(value: String) {
    println(value.replace("\n", "/"))
}

private fun caseEdgeKotlinTextReplaceIndentByMarginEdgeCases() {
    marker("\n    |alpha\n    |  beta\n    gamma\n".replaceIndentByMargin("> ", "|"))
    marker("\n    |alpha\n    |\n    |beta\n".replaceIndentByMargin("--", "|"))
    marker("  >left\n    >right".replaceIndentByMargin("--", ">"))
    marker("|alpha\n|beta".replaceIndentByMargin())
    marker("|alpha\n|beta".replaceIndentByMargin(">>"))
    marker("plain\n  |mark".replaceIndentByMargin("++", "|"))
    try {
        marker("|line".replaceIndentByMargin(">", "   "))
    } catch (e: IllegalArgumentException) {
        println("IllegalArgumentException")
        println(e.message)
    }

    marker("\r\n\u2003\u00A0\r\n  alpha\r\n  beta\r\n".replaceIndent(">"))
    marker("\u2003\n  |x\n\u00A0".replaceIndentByMargin(">", "|"))
    marker("\u00A0\n  ".prependIndent(">"))
    for (source in listOf(
        "",
        "\n\u2003\n\n",
        "\r\n\u00A0\u2003alpha\r\t\u3000beta\n",
        "\u001C\u2028\u0000x\n\u2029 y",
        "\uFEFFx\n  y",
        "  \uD83D\uDF1Fx\n \uD83D\uDF1Fy",
        "\tleft\n\n\t\tlast"
    )) {
        println(source.replaceIndent("> ").map { it.code })
        println(source.trimIndent().map { it.code })
    }
}

fun trimPrefix(value: CharSequence): String {
    return value.removePrefix("foo").toString()
}

fun trimAround(value: CharSequence): String {
    return value.removeSurrounding("foo").toString()
}

private class CharBoundaryText(
    private val value: String,
    private val trace: StringBuilder,
    private val mode: Int = 0
) : CharSequence {
    private var reads = 0
    override val length: Int get() {
        reads++
        trace.append("length$reads;")
        if (mode == 1 && reads == 2) return 1
        if (mode == 2 && reads == 2) error("length-stop")
        return value.length
    }
    override fun get(index: Int): Char {
        trace.append("get$index;")
        if (mode == 3) error("get-stop")
        return value[index]
    }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence =
        value.subSequence(startIndex, endIndex)
    override fun toString(): String = error("render-stop")
}

private fun caseEdgeKotlinTextRemovePrefixSuffixCharSequenceEdgeCases() {
    val cs: CharSequence = "foofoobarfoo"

    // CharSequence receiver: removePrefix
    println(cs.removePrefix("foo"))

    // CharSequence receiver: removeSuffix
    println(cs.removeSuffix("foo"))

    // CharSequence receiver: removeSurrounding(delimiter)
    println(cs.removeSurrounding("foo"))

    // CharSequence receiver: removeSurrounding(prefix, suffix)
    println(cs.removeSurrounding("foo", "foo"))

    // String argument passed to a CharSequence parameter
    println(trimPrefix("foofoobar"))

    // String argument passed to a CharSequence parameter
    println(trimAround("foofoobarfoo"))

    val trace = StringBuilder()
    val custom: CharSequence = CharBoundaryText("Ab", trace)
    println(custom.startsWith('a', ignoreCase = true))
    println(trace.toString())
    trace.clear()
    println(custom.endsWith('B', ignoreCase = false))
    println(trace.toString())
    trace.clear()
    val empty: CharSequence = CharBoundaryText("", trace)
    println(empty.startsWith('a'))
    println(empty.endsWith('a'))
    println(trace.toString())
    trace.clear()
    val drift: CharSequence = CharBoundaryText("ab", trace, 1)
    println(drift.endsWith('a'))
    println(trace.toString())
    trace.clear()
    val lengthFailure: CharSequence = CharBoundaryText("ab", trace, 2)
    try { println(lengthFailure.endsWith('b')) }
    catch (e: IllegalStateException) { println(e.message) }
    println(trace.toString())
    trace.clear()
    val getFailure: CharSequence = CharBoundaryText("ab", trace, 3)
    try { println(getFailure.startsWith('a')) }
    catch (e: IllegalStateException) { println(e.message) }
    println(trace.toString())
}

fun String.findDelimiter(delimiter: String): Int = indexOf(delimiter)

private class SequenceBoundaryText(
    private val label: String,
    private val value: String,
    private val trace: StringBuilder,
    private val mode: Int = 0
) : CharSequence {
    private var reads = 0
    override val length: Int get() {
        reads++
        trace.append("$label.length$reads;")
        if (mode == 1 && reads == 2) return 1
        if (mode == 2 && reads == 2) error("length-stop")
        return value.length
    }
    override fun get(index: Int): Char {
        trace.append("$label.get$index;")
        if (mode == 3) error("get-stop")
        return value[index]
    }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence =
        value.subSequence(startIndex, endIndex)
    override fun toString(): String = error("render-stop")
}

private fun caseEdgeKotlinTextStringSearchDefaultArgumentsAndImplicitReceiver() {
    println("hello".findDelimiter("ll"))
    println("hello".lastIndexOf('l'))
    println("hello".lastIndexOf('l', 2))
    println("hello".lastIndexOf('x'))

    val trace = StringBuilder()
    val text: CharSequence = SequenceBoundaryText("T", "Abc", trace)
    val prefix: CharSequence = SequenceBoundaryText("P", "ab", trace)
    println(text.startsWith(prefix, ignoreCase = true))
    println(trace.toString())
    trace.clear()
    println(text.startsWith(prefix, startIndex = -1))
    println(trace.toString())
    trace.clear()
    val empty: CharSequence = SequenceBoundaryText("E", "", trace)
    println(text.startsWith(empty, startIndex = 3))
    println(trace.toString())
    trace.clear()
    val suffix: CharSequence = SequenceBoundaryText("S", "bc", trace, 1)
    println(text.endsWith(suffix))
    println(trace.toString())
    trace.clear()
    val failingSuffix: CharSequence = SequenceBoundaryText("S", "bc", trace, 2)
    try { println(text.endsWith(failingSuffix)) }
    catch (e: IllegalStateException) { println(e.message) }
    println(trace.toString())
    trace.clear()
    val failingText: CharSequence = SequenceBoundaryText("T", "abc", trace, 3)
    try { println(failingText.startsWith(prefix, ignoreCase = true)) }
    catch (e: IllegalStateException) { println(e.message) }
    println(trace.toString())
}

fun findInParam(s: String): Int {
    return s.indexOfFirst { it == 'l' }
}

private fun caseEdgeKotlinTextIndexOfFirstPredicateEdgeCases() {
    // first matching char found
    println("hello".indexOfFirst { it == 'l' })

    // no match returns -1
    println("hello".indexOfFirst { it == 'z' })

    // first char matches: returns 0
    println("abc".indexOfFirst { it == 'a' })

    // last char matches: returns length - 1
    println("abc".indexOfFirst { it == 'c' })

    // empty string: returns -1
    println("".indexOfFirst { it == 'x' })

    // via function parameter (CharSequence receiver)
    println(findInParam("hello world"))
    class IndexedFirstText(initial: String, private val rendered: String?, private val atGet: String?) : CharSequence {
        var value = initial
        val events = mutableListOf<String>()
        override val length: Int
            get() { events.add("length:${value.length}"); return value.length }
        override fun get(index: Int): Char {
            events.add("get:$index")
            val char = value[index]
            if (index == 0 && atGet != null) value = atGet
            return char
        }
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = error("unexpected subsequence")
        override fun toString(): String {
            events.add("toString")
            return rendered ?: error("rendered")
        }
    }
    val firstInputs = listOf(
        Triple("az", "aa", null), Triple("aa", "za", null), Triple("az", null, null),
        Triple("ab", "ab", "abz"), Triple("abc", "abc", "a"),
        Triple("", "z", null), Triple("\u0000a", "aa", null), Triple("\uD800x", "x", null)
    )
    for ((initial, rendered, atGet) in firstInputs) {
        val receiver = IndexedFirstText(initial, rendered, atGet)
        try {
            println(receiver.indexOfFirst { char ->
                receiver.events.add("predicate:${char.code}")
                char == 'z' || char == '\u0000' || char == '\uD800'
            })
        } catch (_: IndexOutOfBoundsException) { println("first:index-error") }
        catch (error: IllegalStateException) { println(error.message) }
        println(receiver.events)
    }
    for (replacement in listOf("abz", "a")) {
        val receiver = IndexedFirstText("ab", "ab", null)
        try {
            println(receiver.indexOfFirst { char ->
                receiver.events.add("predicate:${char.code}")
                if (char == 'a') receiver.value = replacement
                char == 'z'
            })
        } catch (_: IndexOutOfBoundsException) { println("first:index-error") }
        println(receiver.events)
    }
    val failure = IndexedFirstText("ab", "ab", null)
    try {
        failure.indexOfFirst { char ->
            failure.events.add("predicate:${char.code}")
            error("first:callback")
        }
    } catch (error: IllegalStateException) { println(error.message) }
    println(failure.events)
    fun indexedFirstNonlocal(): String {
        "ab".indexOfFirst { if (it == 'a') return "first:nonlocal"; false }
        return "missed"
    }
    println(indexedFirstNonlocal())
}

fun firstAny(value: CharSequence, chars: CharArray, start: Int, ignore: Boolean): Int {
    return value.indexOfAny(chars, start, ignore)
}

private fun caseEdgeKotlinTextIndexOfAnyCharsEdgeCases() {
    println(firstAny("Kotlin", charArrayOf('t', 'x'), 0, false))
    println(firstAny("Kotlin", charArrayOf('k'), 0, true))
    println(firstAny("abc", charArrayOf('x'), 0, false))
    println(firstAny("abc", charArrayOf('a'), 5, false))
    println("abc".indexOfAny(charArrayOf('B'), 0, true))
    class IndexedSearchText(var value: String, private val replacement: String?, private val failAt: Int) : CharSequence {
        val trace = mutableListOf<String>()
        private var reads = 0
        override val length: Int
            get() { trace.add("length:${value.length}"); return value.length }
        override fun get(index: Int): Char {
            trace.add("get:$index")
            reads++
            if (reads == failAt) error("indexed-search-get-failure")
            val ch = value[index]
            if (reads == 1 && replacement != null) value = replacement
            return ch
        }
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = error("unused")
        override fun toString(): String = error("indexed-search-rendered")
    }
    for (start in listOf(-1, 0, 1, 99)) {
        for (needles in listOf(charArrayOf(), charArrayOf('B'), charArrayOf('b', '\u0000'), charArrayOf('\uD800'))) {
            val receiver: CharSequence = IndexedSearchText("a\u0000b\uD800", null, 0)
            val trace = receiver as IndexedSearchText
            println(receiver.indexOfAny(needles, start, true))
            println(trace.trace)
        }
    }
    for (replacement in listOf("abz", "a")) {
        val receiver: CharSequence = IndexedSearchText("ab", replacement, 0)
        val trace = receiver as IndexedSearchText
        try { println(receiver.indexOf('z', 0, false)) }
        catch (_: IndexOutOfBoundsException) { println("indexed-search:index-error") }
        println(trace.trace)
    }
    val failure: CharSequence = IndexedSearchText("abc", null, 2)
    val failureTrace = failure as IndexedSearchText
    try { println(failure.indexOfAny(charArrayOf(), 0, false)) }
    catch (error: IllegalStateException) { println(error.message) }
    println(failureTrace.trace)
}

fun firstAny(value: CharSequence, strings: Collection<String>, start: Int, ignore: Boolean): Int {
    return value.indexOfAny(strings, start, ignore)
}

private class ContainsObservedText(
    private val label: String,
    private val text: String,
    private val trace: StringBuilder,
    private val mode: Int = 0
) : CharSequence {
    private var reads = 0
    override val length: Int get() {
        reads++
        trace.append("$label.length$reads;")
        if (mode == 1 && reads == 2) return 0
        if (mode == 2 && reads == 2) error("length-stop")
        return text.length
    }
    override fun get(index: Int): Char {
        trace.append("$label.get$index;")
        if (mode == 3) error("get-stop")
        return text[index]
    }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence =
        text.subSequence(startIndex, endIndex)
    override fun toString(): String = error("render-stop")
}

private fun caseEdgeKotlinTextIndexOfAnyStringsEdgeCases() {
    println(firstAny("Kotlin", listOf("lin", "zz"), 0, false))
    println(firstAny("Kotlin", listOf("ko"), 0, true))
    println("abc".indexOfAny(listOf("x", "bc"), 0, false))
    println("abc".indexOfAny(listOf(""), 2, false))
    println("abc".indexOfAny(listOf("a"), 5, false))

    val trace = StringBuilder()
    val source: CharSequence = ContainsObservedText("T", "aBc", trace)
    val needle: CharSequence = ContainsObservedText("N", "bc", trace)
    println(source.contains(needle, ignoreCase = true))
    println(trace.toString())
    trace.clear()
    val empty: CharSequence = ContainsObservedText("E", "", trace)
    println(empty in source)
    println(trace.toString())
    trace.clear()
    val longNeedle: CharSequence = ContainsObservedText("N", "abcd", trace)
    println(source.contains(longNeedle))
    println(trace.toString())
    trace.clear()
    val drift: CharSequence = ContainsObservedText("T", "abc", trace, 1)
    val last: CharSequence = ContainsObservedText("N", "c", trace)
    println(drift.contains(last))
    println(trace.toString())
    trace.clear()
    val failingLength: CharSequence = ContainsObservedText("T", "abc", trace, 2)
    try { println(failingLength.contains(last)) }
    catch (e: IllegalStateException) { println(e.message) }
    println(trace.toString())
    trace.clear()
    val failingNeedle: CharSequence = ContainsObservedText("N", "a", trace, 3)
    try { println(source.contains(failingNeedle)) }
    catch (e: IllegalStateException) { println(e.message) }
    println(trace.toString())
}

fun lastAny(value: CharSequence, chars: CharArray, start: Int, ignore: Boolean): Int {
    return value.lastIndexOfAny(chars, start, ignore)
}

private fun caseEdgeKotlinTextLastIndexOfAnyCharsEdgeCases() {
    println(lastAny("Kotlin", charArrayOf('t', 'o'), 5, false))
    println(lastAny("Kotlin", charArrayOf('k'), 5, true))
    println("abca".lastIndexOfAny(charArrayOf('a'), 2, false))
    println("abc".lastIndexOfAny(charArrayOf('x'), 2, false))
    println("abc".lastIndexOfAny(charArrayOf('C'), 2, true))
    println("abc".lastIndexOfAny(charArrayOf('a'), -1, false))
    class ReverseSearchText(var value: String, private val firstLength: Int?, private val replacement: String?, private val failAt: Int) : CharSequence {
        val trace = mutableListOf<String>()
        private var lengths = 0
        private var reads = 0
        override val length: Int
            get() {
                lengths++
                val size = if (lengths == 1 && firstLength != null) firstLength else value.length
                trace.add("length:$size")
                return size
            }
        override fun get(index: Int): Char {
            trace.add("get:$index")
            reads++
            if (reads == failAt) error("reverse-search-get-failure")
            val ch = value[index]
            if (reads == 1 && replacement != null) value = replacement
            return ch
        }
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = error("unused")
        override fun toString(): String = error("reverse-search-rendered")
    }
    for (first in listOf(0, 1, 7)) {
        for (single in listOf(false, true)) {
            val receiver: CharSequence = ReverseSearchText("a\u0000B\uD800", first, null, 0)
            val trace = receiver as ReverseSearchText
            println(if (single) receiver.lastIndexOf('b', ignoreCase = true) else receiver.lastIndexOfAny(charArrayOf('b', '\u0000'), ignoreCase = true))
            println(trace.trace)
        }
    }
    for (start in listOf(-1, 0, 2, 99)) {
        val receiver: CharSequence = ReverseSearchText("a\u0000b", null, null, 0)
        val trace = receiver as ReverseSearchText
        println(receiver.lastIndexOf('b', start, false))
        println(receiver.lastIndexOfAny(charArrayOf(), start, false))
        println(trace.trace)
    }
    val changing: CharSequence = ReverseSearchText("abc", null, "", 0)
    val changingTrace = changing as ReverseSearchText
    try { println(changing.lastIndexOfAny(charArrayOf('z'), 99, false)) }
    catch (_: IndexOutOfBoundsException) { println("reverse-search:index-error") }
    println(changingTrace.trace)
    val failing: CharSequence = ReverseSearchText("abc", null, null, 2)
    val failingTrace = failing as ReverseSearchText
    try { println(failing.lastIndexOfAny(charArrayOf(), 99, false)) }
    catch (error: IllegalStateException) { println(error.message) }
    println(failingTrace.trace)
}

fun lastAny(value: CharSequence, strings: Collection<String>, start: Int, ignore: Boolean): Int {
    return value.lastIndexOfAny(strings, start, ignore)
}

private fun caseEdgeKotlinTextLastIndexOfAnyStringsEdgeCases() {
    println(lastAny("Kotlin", listOf("ot", "li"), 5, false))
    println(lastAny("Kotlin", listOf("KO"), 5, true))
    println("abc".lastIndexOfAny(listOf("x", "bc"), 2, false))
    println("abc".lastIndexOfAny(listOf(""), 5, false))
    println("abc".lastIndexOfAny(listOf(""), 2, false))
    println("abc".lastIndexOfAny(listOf("a"), -1, false))
    println("abc".lastIndexOfAny(listOf("C"), 2, true))
}

fun findAny(value: CharSequence, strings: Collection<String>, start: Int, ignore: Boolean): Pair<Int, String>? {
    return value.findAnyOf(strings, start, ignore)
}

fun EdgeKotlinTextFindAnyOfStringsEdgeCasesrender(match: Pair<Int, String>?): String {
    if (match == null) return "null"
    return match.first.toString() + ":" + match.second
}

private fun caseEdgeKotlinTextFindAnyOfStringsEdgeCases() {
    println(EdgeKotlinTextFindAnyOfStringsEdgeCasesrender(findAny("Kotlin", listOf("lin", "ot"), 0, false)))
    println(EdgeKotlinTextFindAnyOfStringsEdgeCasesrender(findAny("Kotlin", listOf("KO"), 0, true)))
    println(EdgeKotlinTextFindAnyOfStringsEdgeCasesrender("abc".findAnyOf(listOf("x", "bc"), 0, false)))
    println(EdgeKotlinTextFindAnyOfStringsEdgeCasesrender("abc".findAnyOf(listOf(""), 5, false)))
    println(EdgeKotlinTextFindAnyOfStringsEdgeCasesrender("abc".findAnyOf(listOf("a"), 5, false)))
    println(EdgeKotlinTextFindAnyOfStringsEdgeCasesrender("abc".findAnyOf(listOf("bc", "b"), 0, false)))
    println(EdgeKotlinTextFindAnyOfStringsEdgeCasesrender("abc".findAnyOf(listOf("a"), -1, false)))
}

fun findLastAny(value: CharSequence, strings: Collection<String>, start: Int, ignore: Boolean): Pair<Int, String>? {
    return value.findLastAnyOf(strings, start, ignore)
}

fun EdgeKotlinTextFindLastAnyOfStringsEdgeCasesrender(match: Pair<Int, String>?): String {
    if (match == null) return "null"
    return match.first.toString() + ":" + match.second
}

private fun caseEdgeKotlinTextFindLastAnyOfStringsEdgeCases() {
    println(EdgeKotlinTextFindLastAnyOfStringsEdgeCasesrender(findLastAny("Kotlin", listOf("ot", "li"), 5, false)))
    println(EdgeKotlinTextFindLastAnyOfStringsEdgeCasesrender(findLastAny("Kotlin", listOf("KO"), 5, true)))
    println(EdgeKotlinTextFindLastAnyOfStringsEdgeCasesrender("abc".findLastAnyOf(listOf("x", "bc"), 2, false)))
    println(EdgeKotlinTextFindLastAnyOfStringsEdgeCasesrender("abc".findLastAnyOf(listOf(""), 5, false)))
    println(EdgeKotlinTextFindLastAnyOfStringsEdgeCasesrender("abc".findLastAnyOf(listOf(""), 2, false)))
    println(EdgeKotlinTextFindLastAnyOfStringsEdgeCasesrender("abc".findLastAnyOf(listOf("a"), -1, false)))
    println(EdgeKotlinTextFindLastAnyOfStringsEdgeCasesrender("abc".findLastAnyOf(listOf("C"), 2, true)))
    println(EdgeKotlinTextFindLastAnyOfStringsEdgeCasesrender("abc".findLastAnyOf(listOf("bc", "b"), 2, false)))
    println(EdgeKotlinTextFindLastAnyOfStringsEdgeCasesrender("abc".findLastAnyOf(listOf("a"), 5, false)))
}

private fun caseEdgeKotlinTextSubstringEdgeCases() {
    // normal substring
    println("hello world".substring(6))
    println("hello world".substring(0, 5))

    // empty result (start == end)
    println("hello".substring(2, 2))

    // single char
    println("hello".substring(1, 2))

    // whole string
    println("hi".substring(0, 2))

    // substring on empty string, start=0 end=0 OK
    println("".substring(0, 0))
    val substringUnits: String = "A\u0000\uD83D\uDE00\uD800X\uDC00"
    for (begin in 0..substringUnits.length) {
        println(substringUnits.substring(begin).map { it.code })
        for (end in begin..substringUnits.length) {
            println(substringUnits.substring(begin, end).map { it.code })
        }
    }
    for (badStart in listOf(Int.MIN_VALUE, -1, substringUnits.length + 1, Int.MAX_VALUE)) {
        try { println(substringUnits.substring(badStart)) }
        catch (e: IndexOutOfBoundsException) { println(e::class.simpleName) }
    }
    for ((begin, end) in listOf(Int.MIN_VALUE to Int.MAX_VALUE, 0 to Int.MIN_VALUE, Int.MAX_VALUE to Int.MIN_VALUE, 1 to 0, 0 to Int.MAX_VALUE, substringUnits.length + 1 to substringUnits.length)) {
        try { println(substringUnits.substring(begin, end)) }
        catch (e: IndexOutOfBoundsException) { println(e::class.simpleName) }
    }

    // out-of-range start: negative
    try {
        println("hello".substring(-1))
    } catch (e: Throwable) {
        println("${e::class.simpleName}")
        println("oob-substring-neg")
    }

    // out-of-range end beyond length
    try {
        println("hello".substring(0, 99))
    } catch (e: Throwable) {
        println("${e::class.simpleName}")
        println("oob-substring-end")
    }

    // start > end
    try {
        println("hello".substring(3, 1))
    } catch (e: Throwable) {
        println("${e::class.simpleName}")
        println("oob-substring-startgtend")
    }
}

private fun caseEdgeKotlinTextIndexOfEdgeCases() {
    // indexOf: found
    println("hello world".indexOf("world"))

    // indexOf: not found
    println("hello".indexOf("xyz"))

    // indexOf: empty string target (always returns 0)
    println("hello".indexOf(""))

    // indexOf: empty source
    println("".indexOf("x"))

    // indexOf with startIndex
    println("abcabc".indexOf("a", 1))

    // indexOf with startIndex at end
    println("abc".indexOf("c", 3))

    class StringNeedleText(var value: String, private val firstLength: Int?, private val replacement: String?, private val failLengthAt: Int) : CharSequence {
        val trace = mutableListOf<String>()
        private var lengths = 0
        private var reads = 0
        override val length: Int
            get() {
                lengths++
                val size = if (lengths == 1 && firstLength != null) firstLength else value.length
                trace.add("length:$size")
                if (lengths == failLengthAt) error("string-search-length-failure")
                return size
            }
        override fun get(index: Int): Char {
            trace.add("get:$index")
            val ch = value[index]
            reads++
            if (reads == 1 && replacement != null) value = replacement
            return ch
        }
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = error("unused")
        override fun toString(): String = error("string-search-rendered")
    }
    for (start in listOf(-1, 0, 2, 99)) {
        for (needle in listOf("", "B", "a\u0000", "\uD800")) {
            val receiver: CharSequence = StringNeedleText("a\u0000b\uD800", null, null, 0)
            val trace = receiver as StringNeedleText
            println(receiver.indexOf(needle, start, true))
            println(trace.trace)
        }
    }
    for (first in listOf(0, 1, 7)) {
        val receiver: CharSequence = StringNeedleText("abc", first, null, 0)
        val trace = receiver as StringNeedleText
        println(receiver.indexOf("b", 0, false))
        println(trace.trace)
    }
    for (replacement in listOf("abzc", "", "a")) {
        for (needle in listOf("ab", "zz")) {
            val receiver: CharSequence = StringNeedleText("ab", null, replacement, 0)
            val trace = receiver as StringNeedleText
            try { println(receiver.indexOf(needle, 0, false)) }
            catch (_: IndexOutOfBoundsException) { println("string-search:index-error") }
            println(trace.trace)
        }
    }
    val failing: CharSequence = StringNeedleText("abc", null, null, 3)
    val failureTrace = failing as StringNeedleText
    try { println(failing.indexOf("", 0, false)) }
    catch (error: IllegalStateException) { println(error.message) }
    println(failureTrace.trace)

    // lastIndexOf: found
    println("abcabc".lastIndexOf("a"))

    // lastIndexOf: not found
    println("hello".lastIndexOf("x"))

    // lastIndexOf: empty target with default startIndex (returns lastIndex,
    // i.e. length - 1, matching kotlinc's default `startIndex = lastIndex`)
    println("hello".lastIndexOf(""))

    // lastIndexOf on empty source
    println("".lastIndexOf("x"))
}

private fun caseEdgeKotlinTextIndexOfIgnoreCaseEdgeCases() {
    println("Hello".indexOf("hello", 0, true))
    println("Hello".lastIndexOf("LO", 4, true))
    println("Hello".indexOf("xyz", 0, true))
    class BackwardNeedleText(var value: String, private val firstLength: Int?, private val replacement: String?, private val failLengthAt: Int) : CharSequence {
        val trace = mutableListOf<String>()
        private var lengths = 0
        private var reads = 0
        override val length: Int
            get() {
                lengths++
                val size = if (lengths == 1 && firstLength != null) firstLength else value.length
                trace.add("length:$size")
                if (lengths == failLengthAt) error("backward-string-length-failure")
                return size
            }
        override fun get(index: Int): Char {
            trace.add("get:$index")
            val ch = value[index]
            reads++
            if (reads == 1 && replacement != null) value = replacement
            return ch
        }
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = error("unused")
        override fun toString(): String = error("backward-string-rendered")
    }
    for (first in listOf(0, 1, 7)) {
        for (needle in listOf("", "B", "a\u0000", "\uD800")) {
            val receiver: CharSequence = BackwardNeedleText("a\u0000b\uD800", first, null, 0)
            val trace = receiver as BackwardNeedleText
            println(receiver.lastIndexOf(needle, ignoreCase = true))
            println(trace.trace)
        }
    }
    for (start in listOf(-1, 0, 2, 99)) {
        val receiver: CharSequence = BackwardNeedleText("abc", null, null, 0)
        val trace = receiver as BackwardNeedleText
        println(receiver.lastIndexOf("", start, false))
        println(receiver.lastIndexOf("bc", start, false))
        println(trace.trace)
    }
    for (replacement in listOf("abzc", "", "a")) {
        for (needle in listOf("ab", "zz")) {
            val receiver: CharSequence = BackwardNeedleText("ab", null, replacement, 0)
            val trace = receiver as BackwardNeedleText
            try { println(receiver.lastIndexOf(needle, 99, false)) }
            catch (_: IndexOutOfBoundsException) { println("backward-string:index-error") }
            println(trace.trace)
        }
    }
    val failing: CharSequence = BackwardNeedleText("abc", null, null, 3)
    val failureTrace = failing as BackwardNeedleText
    try { println(failing.lastIndexOf("", ignoreCase = false)) }
    catch (error: IllegalStateException) { println(error.message) }
    println(failureTrace.trace)
}

private fun caseEdgeKotlinTextTrimEdgeCases() {
    // trim on empty string
    println("".trim())

    // trim all whitespace
    println("   ".trim())

    // trim leading only
    println("  hello".trim())

    // trim trailing only
    println("hello  ".trim())

    // trim both ends
    println("  hello  ".trim())

    // trimStart
    println("  hello  ".trimStart())

    // trimEnd
    println("  hello  ".trimEnd())

    // single char string, is whitespace
    println(" ".trim())

    // single char string, not whitespace
    println("a".trim())

    val spaceText = "\u00A0\u2003a\u2003\u00A0"
    println("|" + spaceText.trim() + "|")
    println("|" + spaceText.trimStart() + "|")
    println("|" + spaceText.trimEnd() + "|")
}

private fun caseEdgeKotlinTextPadEdgeCases() {
    // padStart: already at desired length (no-op)
    println("hello".padStart(5))

    // padStart: shorter than desired length
    println("hi".padStart(5))

    // padStart: target length < string length (no-op)
    println("hello".padStart(3))

    // padStart with custom pad char
    println("hi".padStart(5, '0'))

    // padEnd: shorter than desired length
    println("hi".padEnd(5))

    // padEnd: already long enough
    println("hello".padEnd(3))

    // padEnd with custom char
    println("hi".padEnd(5, '*'))

    // padStart on empty string
    println("".padStart(3, 'x'))

    // padEnd on empty string
    println("".padEnd(3))
}

private fun caseEdgeKotlinTextTakeDropEdgeCases() {
    // take: normal
    println("hello".take(3))

    // take: n == length
    println("hello".take(5))

    // take: n > length (returns full string)
    println("hello".take(100))

    // take: n == 0 (empty)
    println("hello".take(0))

    // drop: normal
    println("hello".drop(2))

    // drop: n == length (empty)
    println("hello".drop(5))

    // drop: n > length (empty)
    println("hello".drop(100))

    // drop: n == 0 (full string)
    println("hello".drop(0))

    // takeLast: normal
    println("hello".takeLast(3))

    // takeLast: n == length
    println("hello".takeLast(5))

    // takeLast: n > length (full string)
    println("hello".takeLast(100))

    // takeLast: n == 0 (empty)
    println("hello".takeLast(0))

    // dropLast: normal
    println("hello".dropLast(2))

    // dropLast: n == length (empty)
    println("hello".dropLast(5))

    // dropLast: n > length (empty)
    println("hello".dropLast(100))

    // dropLast: n == 0 (full string)
    println("hello".dropLast(0))
}

private fun caseEdgeKotlinTextTakeNegativeThrows() {
    try {
        println("hello".take(-1))
    } catch (e: IllegalArgumentException) {
        println("IllegalArgumentException")
        println("iae-take")
    }
}

private fun caseEdgeKotlinTextDropNegativeThrows() {
    try {
        println("hello".drop(-1))
    } catch (e: IllegalArgumentException) {
        println("IllegalArgumentException")
        println("iae-drop")
    }
}

private fun caseEdgeKotlinTextTakeLastNegativeThrows() {
    try {
        println("hello".takeLast(-1))
    } catch (e: IllegalArgumentException) {
        println("IllegalArgumentException")
        println("iae-takeLast")
    }
}

private fun caseEdgeKotlinTextDropLastNegativeThrows() {
    try {
        println("hello".dropLast(-1))
    } catch (e: IllegalArgumentException) {
        println("IllegalArgumentException")
        println("iae-dropLast")
    }
}

private fun caseEdgeKotlinTextSplitEdgeCases() {
    // empty string with single-char delimiter
    println("".split(","))

    // no delimiter in string
    println("hello".split(","))

    // single-char delimiter
    println("a,b,c".split(","))

    // multi-char delimiter
    println("aXXbXXc".split("XX"))

    // delimiter at start and end (trailing empty parts)
    println(",a,b,".split(","))

    // consecutive delimiters
    println("a,,b".split(","))

    // entire string is delimiter
    println(",".split(","))

    // empty delimiter matches at every UTF-16 boundary
    println("abc".split(""))
    println("abc".split("", limit = 2))
    println("abc".split("", ignoreCase = true))
}

private fun caseEdgeKotlinTextSplitToSeqEdgeCases() {
    // empty string
    println("".splitToSequence(",").toList())

    // no delimiter present
    println("hello".splitToSequence(",").toList())

    // normal split
    println("a,b,c".splitToSequence(",").toList())

    // empty delimiter matches at every UTF-16 boundary
    println("abc".splitToSequence("").toList())
}

private fun caseEdgeStringBuilderDeleteRangeEdgeCases() {
    println(StringBuilder("abcdef").deleteRange(1, 4).toString())

    val sb = StringBuilder("012345")
    sb.deleteRange(2, 5)
    println(sb.toString())

    val implicit = with(StringBuilder("abcdef")) {
        deleteRange(0, 2)
        toString()
    }
    println(implicit)
}

private fun caseEdgeStringBuilderInsertEdgeCases() {
    println(StringBuilder("ac").insert(1, "b").toString())

    val sb = StringBuilder("bd")
    sb.insert(0, "a")
    sb.insert(2, "c")
    println(sb.toString())

    val implicit = with(StringBuilder("xz")) {
        insert(1, "y")
        toString()
    }
    println(implicit)
}

private fun caseEdgeStringBuilderInsertRangeEdgeCases() {
    println(StringBuilder("ab").insertRange(1, "WXYZ", 1, 3).toString())

    val sb = StringBuilder("01")
    sb.insertRange(2, "abcd", 0, 2)
    println(sb.toString())

    val implicit = with(StringBuilder("rust")) {
        insertRange(0, "SWIFT", 1, 4)
        toString()
    }
    println(implicit)

    // KUU-641: insertRange must accept any CharSequence, not only String.
    val dst = StringBuilder("abc")
    val src = StringBuilder("XYZ")
    dst.insertRange(1, src, 0, 2)
    println(dst.toString())
}

private fun caseEdgeStringBuilderReverseSurrogatePairs() {
    val paired = StringBuilder("a\uD800\uDC00b")
    paired.reverse()
    println(paired[0] == 'b')
    println(paired[1] == '\uD800')
    println(paired[2] == '\uDC00')
    println(paired[3] == 'a')

    val unpaired = StringBuilder("\uDC00\uD800")
    unpaired.reverse()
    println(unpaired[0] == '\uD800')
    println(unpaired[1] == '\uDC00')

    fun units(text: CharSequence): List<Int> = (0 until text.length).map { text[it].code }
    for (text in listOf("", "abc", "a\uD800\uDC00b", "\uDC00\uD800",
            "\uD800\uDC00\uD801", "\uDC00\uD800\uDC01", "\u0000\uD801\uDC01")) {
        val generic: CharSequence = text
        println(units(text.reversed()))
        val reversed = generic.reversed()
        println(units(reversed))
        println(reversed is StringBuilder)
    }
    val trace = StringBuilder()
    val value = "a\uD800\uDC00b"
    val custom: CharSequence = object : CharSequence {
        override val length: Int get() { trace.append("L;"); return value.length }
        override fun get(index: Int): Char {
            trace.append("G$index;")
            return value[index]
        }
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = error("slice")
        override fun toString(): String = error("render")
    }
    println(units(custom.reversed()))
    println(trace.toString())
    println(StringBuilder("abc").reverse().toString())
    println(StringBuilder("x").reverse().toString())
    println(StringBuilder("").reverse().toString().length)
}

private fun caseEdgeStringBuilderSetRangeEdgeCases() {
    println(StringBuilder("abcd").setRange(1, 3, "XYZ").toString())

    val sb = StringBuilder("012345")
    sb.setRange(2, 5, "AB")
    println(sb.toString())

    val implicit = with(StringBuilder("rust")) {
        setRange(0, 2, "SW")
        toString()
    }
    println(implicit)
}

private fun caseEdgeStringBuilderTypedAppendOverloads() {
    val sb = StringBuilder()
    sb.append("hello")
    sb.append(' ')
    sb.append(true)
    sb.append(' ')
    sb.append(42)
    sb.append(' ')
    sb.append(100L)
    println(sb.toString())

    val sb2 = StringBuilder()
    sb2.append(3.14)
    println(sb2.toString())

    val sb3 = StringBuilder()
    val nullStr: String? = null
    sb3.append(nullStr)
    println(sb3.toString())
}

private fun caseEdgeStringBuilderInsertOOB() {
    try {
        StringBuilder("hello").insert(99, "x")
        println("insert: no exception")
    } catch (e: IndexOutOfBoundsException) {
        println("IndexOutOfBoundsException")
        println("insert: caught")
    }

    try {
        StringBuilder("hello").insert(99, 'x')
        println("insertChar: no exception")
    } catch (e: IndexOutOfBoundsException) {
        println("IndexOutOfBoundsException")
        println("insertChar: caught")
    }

    try {
        StringBuilder("hello").insert(99, true)
        println("insertBoolean: no exception")
    } catch (e: IndexOutOfBoundsException) {
        println("IndexOutOfBoundsException")
        println("insertBoolean: caught")
    }

    try {
        StringBuilder("hello").insert(99, 3.14f)
        println("insertFloat: no exception")
    } catch (e: IndexOutOfBoundsException) {
        println("IndexOutOfBoundsException")
        println("insertFloat: caught")
    }

    try {
        StringBuilder("hello").insert(99, 2.718)
        println("insertDouble: no exception")
    } catch (e: IndexOutOfBoundsException) {
        println("IndexOutOfBoundsException")
        println("insertDouble: caught")
    }
}

private fun caseEdgeStringBuilderCapacityConstructor() {
    val sb = StringBuilder(16)
    sb.append("hello")
    println(sb.toString())

    println(StringBuilder(8).append("world").toString())

    val implicit = with(StringBuilder(4)) {
        append("cap")
        toString()
    }
    println(implicit)
}

private fun caseEdgeStringBuilderIsCharSequenceAndAppendable() {
    val sb = StringBuilder("hello")
    println(sb is CharSequence)
    println(sb is Appendable)
}

@OptIn(ExperimentalEncodingApi::class)
private fun caseEdgeBase64PaddingAndAlphabets() {
    val bytes = "foo".encodeToByteArray()
    val encoded = Base64.Default.encode(bytes)
    println(encoded)
    println(Base64.Default.decode(encoded).decodeToString())
    println(Base64.UrlSafe.encode("\u083e".encodeToByteArray()))
    println(Base64.Mime.decode("Zm9v\r\nYmFy").decodeToString())
    println(Base64.Pem.decode("Zm9v\r\nYmFy").decodeToString())
    val encodedBytes = Base64.Default.encodeToByteArray(bytes)
    println(Base64.Default.encode(Base64.Default.decode(encodedBytes)))
    println(Base64.UrlSafe.encode(Base64.UrlSafe.decode(Base64.UrlSafe.encodeToByteArray("\u083e".encodeToByteArray()))))
    println(Base64.Default.encode(Base64.Mime.decode("Zm9v\r\nYmFy".encodeToByteArray())))
    val foob = "foob".encodeToByteArray()
    println(Base64.UrlSafe.encode(foob))
    val defaultNoPad = Base64.Default.withPadding(Base64.PaddingOption.ABSENT)
    println(defaultNoPad.encode(foob))
    println(Base64.Default.encode(defaultNoPad.decode("Zm9vYg")))
    val urlSafeNoPad = Base64.UrlSafe.withPadding(Base64.PaddingOption.ABSENT_OPTIONAL)
    println(urlSafeNoPad.encode("\u083e!".encodeToByteArray()))
    println(Base64.Default.encode(urlSafeNoPad.decode("4KC-IQ==")))
    val mimeNoPad = Base64.Mime.withPadding(Base64.PaddingOption.ABSENT)
    println(mimeNoPad.encode(foob))
}

private fun caseBuildStringPositionalAndNamedCapacity() {
    val positional = buildString(16) {
        append("hello")
        append(" world")
    }
    val named = buildString(capacity = 4) {
        append("cap")
    }
    println(positional)
    println(named)
    try {
        println(buildString(-1) { append("bad") })
    } catch (e: Throwable) {
        println("caught")
    }
}

private fun caseDeprecatedStringAndCharMembers() {
    println("ABC".decapitalize())
    println("abc".decapitalize())
    println("".decapitalize())
    println('a'.inc())
    println('z'.dec())
}

private fun caseEdgeStringBuilderCapacityReservation() {
    println(StringBuilder(100).capacity())
    val sb = StringBuilder()
    sb.ensureCapacity(200)
    println(sb.capacity())
    sb.append("a😀b")
    sb.ensureCapacity(1)
    println(sb.capacity())
    println(sb.toString())
    sb.trimToSize()
    println(sb.capacity())
    sb.clear()
    println(sb.capacity())
    sb.trimToSize()
    println(sb.capacity())
}

private fun caseSignedRenderingRejectsInvalidRadix() {
    try {
        42.toString(1)
        println("missing-int-low")
    } catch (e: IllegalArgumentException) {
        println("int-low: ${e.message}")
    }
    try {
        42.toString(37)
        println("missing-int-high")
    } catch (e: IllegalArgumentException) {
        println("int-high: ${e.message}")
    }
    try {
        42L.toString(1)
        println("missing-long-low")
    } catch (e: IllegalArgumentException) {
        println("long-low: ${e.message}")
    }
    try {
        42L.toString(37)
        println("missing-long-high")
    } catch (e: IllegalArgumentException) {
        println("long-high: ${e.message}")
    }
}

private fun caseEdgeStringSignedIntRadix() {
    println("-80000000".toInt(16))
    println("+7FFFFFFF".toIntOrNull(16))
    println("80000000".toIntOrNull(16))
    println("-80000001".toIntOrNull(16))
    println("٢Ｆ".toIntOrNull(16))
    println("𝟙".toIntOrNull())
    println("²".toIntOrNull())
    println("7\uD800".toIntOrNull())
    println("00".toIntOrNull(2))
    println("z".toIntOrNull(36))
    println("2".toIntOrNull(2))
    println("-".toIntOrNull())
    println("+".toIntOrNull())
    println("".toIntOrNull())
    println(" 1".toIntOrNull())
    println("−1".toIntOrNull())
    println("-0".toIntOrNull())
    println("-2147483648".toInt())
    println("2147483648".toIntOrNull())
    println(("٠".repeat(2048) + "١").toIntOrNull())
    try { "".toIntOrNull(1) } catch (e: IllegalArgumentException) { println("IllegalArgumentException: ${e.message}") }
    try { "1".toInt(37) } catch (e: IllegalArgumentException) { println("IllegalArgumentException: ${e.message}") }
    try { "bad!".toInt() } catch (e: NumberFormatException) { println("NumberFormatException: ${e.message}") }
    try { "bad!".toInt(16) } catch (e: NumberFormatException) { println("NumberFormatException: ${e.message}") }
}

private fun caseKuu3060JavaRegexPatternMatcher() {
    val matcher = Pattern.compile("[a-z]+").matcher("12word34")
    matcher.region(2, 6)
    println(matcher.find())
    println(matcher.end())
    println(matcher.group())
    println(matcher.start())
    println(matcher.find())

    matcher.reset("a42b")
    println(matcher.find())
    println(matcher.group())
    println(matcher.start())
    println(matcher.end())

    val outOfRegion = Pattern.compile("word").matcher("12word34").region(0, 4)
    println(outOfRegion.find())
    try {
        outOfRegion.end()
        println("missing-match-end")
    } catch (exception: IllegalStateException) {
        println("illegal-state")
    }

    val anchored = Pattern.compile("^word$").matcher("12word34").region(2, 6)
    println(anchored.find())
    println(anchored.group())

    val adapted = Regex("word", RegexOption.IGNORE_CASE).toPattern().matcher("WORD")
    println(adapted.find())
    println(adapted.group())

    val caseInsensitive = Pattern.compile("a+", Pattern.CASE_INSENSITIVE)
    println(caseInsensitive.pattern())
    println(caseInsensitive.flags())
    println(caseInsensitive.matcher("AAA").matches())
    println(Pattern.matches("a+", "aaa"))
    println(Pattern.matches("a+", "baaa"))

    val comma = Pattern.compile(",")
    println(comma.split("a,b,,").joinToString("|"))
    println(comma.split("a,b,,", -1).joinToString("|"))
    println(comma.split("a,b,c", 2).joinToString("|"))
    println(Pattern.compile("^").split("abc").joinToString("|"))
    println(Pattern.compile("").split("abc").joinToString("|"))

    val quotedPattern = Pattern.quote("a.E\\E")
    println(Pattern.compile(quotedPattern).matcher("a.E\\E").matches())
    println(Pattern.compile("[a-z]+").matcher("word42").lookingAt())

    val findAt = Pattern.compile("[a-z]+").matcher("12word34")
    println(findAt.find(2))
    println(findAt.group())
    println(findAt.start())

    println(Pattern.compile("\\d+").matcher("a12b34").replaceAll("x"))
    println(Pattern.compile("\\d+").matcher("a12b34").replaceFirst("x"))
    println(Pattern.compile("x").matcher("x").replaceAll(Matcher.quoteReplacement("$" + "1")))

    val appendMatcher = Pattern.compile("(?<digits>\\d+)").matcher("a12b34")
    val appendBuffer = StringBuilder()
    val namedReplacement = "<" + '$' + "{digits}>"
    while (appendMatcher.find()) appendMatcher.appendReplacement(appendBuffer, namedReplacement)
    appendMatcher.appendTail(appendBuffer)
    println(appendBuffer.toString())
}

private fun caseEdgeRegexSplitWithLimitZeroWidthAndNegativeLimit() {
    println("abc".split(Regex("x*"), 3))
    println("a1b".split(Regex("\\d*"), 5))
    println("abc".split(Regex(""), 3))
    println("axbxc".split(Regex("x*"), 4))
    println("".split(Regex("x*"), 3))
    println("abc".split(Regex("x*"), 2))
    println("a,b,c".split(Regex(","), 2))
    println("abc".split(Regex("b"), 1))

    try {
        "ab".split(Regex("b"), -1)
        println("no-throw")
    } catch (e: IllegalArgumentException) {
        println("IllegalArgumentException")
        println(e.message)
    }
    try {
        println(Regex("b").splitToSequence("ab", -1).toList())
        println("no-throw2")
    } catch (e: IllegalArgumentException) {
        println("IllegalArgumentException")
        println(e.message)
    }
}

private fun caseEdgeRegexReplaceTransformEdgeCases() {
    println(Regex("a").replace("aaa") { "X" })
    println(Regex("a").replace("aaa") { it.value + "!" })
    val regex = Regex("(\\d+)-(\\d+)")
    println(regex.replace("1-2 3-4") { it.groupValues[1] + "+" + it.groupValues[2] })
    println(regex.replace("1-2 3-4") { "X" })
    println(Regex("\\w+").replace("hello world") { it.value.uppercase() })

    var calls = 0
    println(Regex("a").replace("bbb") { calls++; "X" })
    println(Regex("a").replace("") { calls++; "X" })
    println(calls)
    println(Regex("").replace("ab") { "|" })
    println(Regex("").replace("") { "|" })
    println(Regex("a").replace("banana") { "" })
    println(Regex("(a)").replace("aba") { "\$1\\literal" })

    var index = 0
    println(Regex("a").replace("aaa") { index++; it.value + index })
    println(index)
    try {
        Regex("a").replace("aaa") { throw IllegalStateException("transform failed") }
        println("no-throw")
    } catch (e: IllegalStateException) {
        println("IllegalStateException")
        println(e.message)
    }
}

private class RegexLazyInput(var text: String) : CharSequence {
    var lengthReads = 0
    var getReads = 0
    var failGet = false
    override val length: Int get() {
        lengthReads += 1
        return text.length
    }
    override fun get(index: Int): Char {
        getReads += 1
        if (failGet) throw IllegalStateException("regex input read")
        return text[index]
    }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence =
        text.substring(startIndex, endIndex)
}

private fun caseRegexFindAllLazySeed() {
    for (initial in listOf("zz", "aa", "")) {
        val input = RegexLazyInput(initial)
        val matches = Regex("a").findAll(input)
        println("created:${input.lengthReads}:${input.getReads}")
        val iterator = matches.iterator()
        println("iterator:${input.lengthReads}:${input.getReads}")
        input.text = "xaxa"
        val first = mutableListOf<Int>()
        while (iterator.hasNext()) first.add(iterator.next().range.first)
        println(first)
        input.text = "aa"
        val second = mutableListOf<Int>()
        for (match in matches) second.add(match.range.first)
        println(second)
        input.text = "zz"
        println(matches.iterator().hasNext())
    }

    val input = RegexLazyInput("a")
    input.failGet = true
    try {
        val matches = Regex("a").findAll(input)
        println("created:${input.lengthReads}:${input.getReads}")
        val iterator = matches.iterator()
        println("iterator:${input.lengthReads}:${input.getReads}")
        try { println(iterator.hasNext()) }
        catch (e: IllegalStateException) { println(e.message) }
        input.failGet = false
        println(matches.iterator().next().value)
    } catch (e: IllegalStateException) {
        println("early:${e.message}")
    }

    for (start in listOf(-1, 3)) {
        val invalid = RegexLazyInput("ab")
        try {
            Regex("a").findAll(invalid, start)
            println("unexpected")
        } catch (e: IndexOutOfBoundsException) {
            println(e.message)
        }
        println("${invalid.lengthReads}:${invalid.getReads}")
    }
}

private fun caseEdgeRegexKuu770UsesKotlinCompatibleSignatures() {
    val regex = Regex("b")
    val matches: Sequence<MatchResult> = regex.findAll("abcb")
    println(matches.map { it.range.first }.toList())
    println(regex.findAll("abcb", 2).map { it.range.first }.toList())
    println(regex.find("abcb", 2)?.range)
    println(regex.matchAt("abcb", 1)?.value)
    println(regex.matchesAt("abcb", 1))
    println(regex.replace("abcb") { it.value as CharSequence })
    val input: CharSequence = StringBuilder("abcb")
    val replay = regex.findAll(input, 2)
    println(replay.map { it.range.first }.toList())
    println(replay.map { it.range.first }.toList())
    println(regex.findAll(input, 4).count())
    println(Regex("").findAll(input, 2).map { it.range.first }.toList())
    println(regex.replace(input, "X"))
    println(regex.replaceFirst(input, "X"))
}

private fun caseEdgeCompilesRegexRuntimeEdgeCases() {
    val named = Regex("(?<year>\\d{4})-(?<month>\\d{2})")
    val match = named.find("2025-04")
    println(match?.groups?.get("year")?.value)
    println(match?.groups?.get("month")?.value)

    try {
        Regex("(")
        println("unexpected-regex")
    } catch (_: IllegalArgumentException) {
        // JVM PatternSyntaxException is an IllegalArgumentException subtype.
        println("IllegalArgumentException")
        println("invalid-pattern")
    }

    println(Regex("a").toString())
    println(Regex("a").pattern)

    val empty = Regex("")
    println(empty.findAll("ab").count())
    println(empty.replace("ab", "-"))

    val namedReplace = Regex("(?<year>\\d{4})-(?<month>\\d{2})")
    println(namedReplace.replace("2024-05", "$2/$1"))
    println(namedReplace.replace("2024-05", "\${month}/\${year}"))
}

private fun caseEdgeRegexReplacementTemplateThrowsForInvalidGroupReferences() {
    try {
        Regex("a").replace("a", "\$1")
        println("unexpected-replace-index")
    } catch (e: IndexOutOfBoundsException) {
        println("IndexOutOfBoundsException")
        println("replace-index")
    }

    try {
        Regex("a").replace("a", "\$x")
        println("unexpected-replace-dollar")
    } catch (e: IllegalArgumentException) {
        println("IllegalArgumentException")
        println("replace-dollar")
    }

    try {
        Regex("a").replace("a", "\$")
        println("unexpected-replace-missing")
    } catch (e: IllegalArgumentException) {
        println("IllegalArgumentException")
        println("replace-missing")
    }

    try {
        Regex("a").replaceFirst("a", "\$1")
        println("unexpected-first-index")
    } catch (e: IndexOutOfBoundsException) {
        println("IndexOutOfBoundsException")
        println("first-index")
    }

    try {
        Regex("(?<value>a)").replaceFirst("a", "\${missing}")
        println("unexpected-first-name")
    } catch (e: IllegalArgumentException) {
        println("IllegalArgumentException")
        println("first-name")
    }
}

private fun caseEdgeKotlinTextToMutableListEdgeCases() {
    // empty string -> empty mutable list
    println("".toMutableList())

    // single char
    println("a".toMutableList())

    // multiple chars
    println("abc".toMutableList())

    // result is mutable: add grows the list, removeAt shrinks it
    val chars = "abc".toMutableList()
    chars.add('d')
    println(chars.size)
    chars.removeAt(3)
    println(chars)
    chars.removeAt(0)
    println(chars)
    println(chars.size)

    // each call returns an independent copy
    val a = "xy".toMutableList()
    val b = "xy".toMutableList()
    a.add('z')
    println(a.size)
    println(b.size)
    println(b)
}

private class ToCollectionCharWindow : CharSequence {
    override val length: Int get() = 2
    override fun get(index: Int): Char = "qr"[index]
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence =
        "qr".substring(startIndex, endIndex)
}

private fun caseEdgeKotlinTextToCollectionEdgeCases() {
    val list = mutableListOf<Char>('x')
    val returnedList: MutableList<Char> = "ab".toCollection(list)
    println(returnedList)
    println(list)
    println(returnedList.size)

    val cs: CharSequence = "cda"
    val set = mutableSetOf<Char>('c')
    val returnedSet: MutableSet<Char> = cs.toCollection(set)
    println(returnedSet)
    println(returnedSet.size)

    val empty = mutableListOf<Char>('q')
    println("".toCollection(empty))

    val custom: CharSequence = ToCollectionCharWindow()
    val destination = mutableListOf<Any>()
    val returned = custom.toCollection(destination)
    val inferred = custom.toCollection(mutableListOf())
    val first: Char = inferred[0]
    println(returned === destination)
    println(returned)
    println(first)
}

private fun caseEdgeKotlinTextToSortedSetEdgeCases() {
    // Basic: sorted ascending and deduplicated ('l' appears twice).
    val h = "hello".toSortedSet()
    println(h)
    println(h.size)

    // Reverse-ordered input is sorted into ascending order.
    println("cba".toSortedSet())

    // The result honours the Set surface (membership queries).
    println(h.contains('l'))
    println(h.contains('z'))

    // Ordering follows the natural Char (UTF-16 code unit) order, so
    // digits precede letters.
    println("b3a1".toSortedSet())

    // CharSequence receiver resolves to the same extension.
    val cs: CharSequence = "banana"
    val b: Set<Char> = cs.toSortedSet()
    println(b)
    println(b.size)

    // Empty input yields an empty set.
    val e = "".toSortedSet()
    println(e)
    println(e.size)
}

private fun caseEdgeKotlinTextCaseConversionEdgeCases() {
    // lowercase
    println("Hello World".lowercase())
    println("".lowercase())
    println("123".lowercase())

    // uppercase
    println("Hello World".uppercase())
    println("".uppercase())

    // lowercase on already-lower
    println("hello".lowercase())

    // uppercase on already-upper
    println("HELLO".uppercase())

    // mixed with digits and symbols
    println("Abc123!".lowercase())
    println("Abc123!".uppercase())
}

private fun caseEdgeKotlinTextUppercaseUnicodeScalars() {
    println("aZ|é|𐐨|𐓘|ß|ﬃ|ıi|İ|ςσ".uppercase())
    val text = "\uD800a𐐨\uDC00z\u0000\uE800\uE000ß".uppercase()
    var i = 0
    while (i < text.length) {
        if (i > 0) print(",")
        print(text[i].code)
        i++
    }
    println()
}

private fun caseEdgeKotlinTextCaseInsensitiveOrderEdgeCases() {
    println(String.CASE_INSENSITIVE_ORDER.compare("alpha", "ALPHA"))
    println(String.CASE_INSENSITIVE_ORDER.compare("apple", "banana") < 0)
    println(String.CASE_INSENSITIVE_ORDER.compare("Zoo", "apple") > 0)
    println(listOf("b", "A", "c", "a").sortedWith(String.CASE_INSENSITIVE_ORDER))
}

private fun caseEdgeKotlinTextCaseInsensitiveOrderIsReferentiallyStable() {
    val a = String.CASE_INSENSITIVE_ORDER
    val b = String.CASE_INSENSITIVE_ORDER
    println(a === b)
}

private fun caseEdgeKotlinTextReplaceEdgeCases() {
    // replace in empty string
    println("".replace("a", "b"))

    // replace non-existing substring (no-op)
    println("hello".replace("x", "y"))

    // replace all occurrences: "aababab" has 3 "ab" → "aXXX"
    println("aababab".replace("ab", "X"))

    // replace with empty new value (deletion)
    println("hello".replace("l", ""))

    // replace with empty old value inserts the replacement at the boundary
    println("".replace("", "x"))

    // replaceFirst: only first occurrence changed
    println("aabaa".replaceFirst("a", "Z"))

    // replaceFirst: substring not found (no-op)
    println("hello".replaceFirst("x", "y"))

    // replaceFirst: empty string, no-op
    println("".replaceFirst("a", "b"))
}

private fun caseEdgeKotlinTextRemovePrefixSuffixEdgeCases() {
    // removePrefix: present
    println("foobar".removePrefix("foo"))

    // removePrefix: not present (no-op)
    println("hello".removePrefix("world"))

    // removePrefix: empty prefix (no-op)
    println("hello".removePrefix(""))

    // removePrefix: entire string is prefix
    println("hello".removePrefix("hello"))

    // removeSuffix: present
    println("foobar".removeSuffix("bar"))

    // removeSuffix: not present (no-op)
    println("hello".removeSuffix("world"))

    // removeSuffix: empty suffix (no-op)
    println("hello".removeSuffix(""))

    // removeSuffix: entire string is suffix
    println("hello".removeSuffix("hello"))

    // on empty string
    println("".removePrefix("x"))
    println("".removeSuffix("x"))
}

private fun caseEdgeKotlinTextSplitVarargs() {
    val source: CharSequence = "a,b;c:d"
    val stringDelimiters = arrayOf(",", ";", ":")
    val charDelimiters = charArrayOf(',', ';', ':')
    println(source.split(",", ";", ":"))
    println(source.split(',', ';', ':'))
    println(source.splitToSequence(",", ";", ":").toList())
    println(source.split(*stringDelimiters))
    println(source.split(*charDelimiters))
    println(source.splitToSequence(*stringDelimiters).toList())
    println(source.splitToSequence(*charDelimiters).toList())
}

// Virtual receiver never allocates its logical Int.MAX_VALUE length.
private class OverflowWindowText(
    private val start: Int,
    override val length: Int,
    private val budget: IntArray
) : CharSequence {
    override fun get(index: Int): Char {
        if (index < 0 || index >= length) throw IndexOutOfBoundsException("index")
        return if (start + index == 0) 'a' else 'z'
    }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence {
        budget[0]++
        if (budget[0] > 4) throw IllegalStateException("subSequence budget")
        if (startIndex < 0 || endIndex < startIndex || endIndex > length)
            throw IndexOutOfBoundsException("invalid slice")
        return OverflowWindowText(start + startIndex, endIndex - startIndex, budget)
    }
    override fun toString(): String {
        if (length > 8) throw IllegalStateException("unexpected large materialization")
        val result = StringBuilder()
        var i = 0
        while (i < length) { result.append(this[i]); i++ }
        return result.toString()
    }
}

private fun observeOverflowWindow(label: String, body: () -> Any?) {
    try { println("$label=" + body()) }
    catch (failure: Exception) { println("$label failed=" + failure.message) }
}
private fun caseTextWindowArithmeticBounds() {
    val text: CharSequence = "abc"
    observeOverflowWindow("size-max-partial") { text.windowed(Int.MAX_VALUE, 1, true) }
    observeOverflowWindow("size-max-full") { text.windowed(Int.MAX_VALUE, 1, false) }
    observeOverflowWindow("size-max-transform") { text.windowed(Int.MAX_VALUE, 1, true) { it.length } }
    observeOverflowWindow("size-max-sequence") { text.windowedSequence(Int.MAX_VALUE, 1, true).take(4).toList() }
    observeOverflowWindow("size-max-sequence-transform") { text.windowedSequence(Int.MAX_VALUE, 1, true) { it.length }.take(4).toList() }
    observeOverflowWindow("size-max-chunk") { text.chunked(Int.MAX_VALUE) }
    observeOverflowWindow("size-max-chunk-sequence") { text.chunkedSequence(Int.MAX_VALUE).take(2).toList() }

    // The huge logical length is used only with tiny slices or length-only
    // transforms. Each receiver bounds the number of slices independently.
    observeOverflowWindow("step-max-eager") {
        val budget = intArrayOf(0)
        val huge: CharSequence = OverflowWindowText(0, Int.MAX_VALUE, budget)
        huge.windowed(1, Int.MAX_VALUE - 1, true).toString() + ":" + budget[0]
    }
    observeOverflowWindow("step-max-transform") {
        val budget = intArrayOf(0)
        val huge: CharSequence = OverflowWindowText(0, Int.MAX_VALUE, budget)
        huge.windowed(1, Int.MAX_VALUE - 1, false) { it[0] }.toString() + ":" + budget[0]
    }
    observeOverflowWindow("step-max-lazy") {
        val budget = intArrayOf(0)
        val huge: CharSequence = OverflowWindowText(0, Int.MAX_VALUE, budget)
        huge.windowedSequence(1, Int.MAX_VALUE - 1, true).take(3).toList().toString() + ":" + budget[0]
    }
    observeOverflowWindow("step-max-lazy-transform") {
        val budget = intArrayOf(0)
        val huge: CharSequence = OverflowWindowText(0, Int.MAX_VALUE, budget)
        huge.windowedSequence(1, Int.MAX_VALUE - 1, false) { it[0] }.take(3).toList().toString() + ":" + budget[0]
    }
    observeOverflowWindow("chunk-max-transform") {
        val budget = intArrayOf(0)
        val huge: CharSequence = OverflowWindowText(0, Int.MAX_VALUE, budget)
        huge.chunked(Int.MAX_VALUE - 1) { it.length }.toString() + ":" + budget[0]
    }
}

private fun caseEdgeKotlinTextChunkedEdgeCases() {
    caseTextWindowArithmeticBounds()
    // normal chunked
    println("abcdef".chunked(2))

    // chunk size larger than string (returns one chunk)
    println("abc".chunked(10))

    // chunk size equals string length
    println("abc".chunked(3))

    // chunked on empty string
    println("".chunked(3))

    // chunk size of 1
    println("abc".chunked(1))

    // windowed: default (step=1)
    println("abcde".windowed(3))

    // windowed: step=2
    println("abcde".windowed(3, 2))

    // windowed: size > string (empty result)
    println("ab".windowed(5))

    // windowed on empty string
    println("".windowed(2))

    // windowed with partialWindows=true
    println("abcd".windowed(3, 2, partialWindows = true))
    class CountingText : CharSequence {
        var reads = 0
        override val length: Int get() { reads++; return 3 }
        override fun get(index: Int): Char = "abc"[index]
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence =
            "abc".subSequence(startIndex, endIndex)
    }
    val text = CountingText()
    val chars: CharSequence = text
    var calls = 0
    fun observeWindowSize(label: String, action: () -> Any?) {
        try { println("$label accepted=" + action()) }
        catch (failure: IllegalArgumentException) { println("$label:" + failure.message) }
    }
    observeWindowSize("chunked") { chars.chunked(0) }
    observeWindowSize("chunked-transform") { chars.chunked(-1) { calls++; it.length } }
    observeWindowSize("chunked-sequence") { chars.chunkedSequence(0); "created" }
    observeWindowSize("chunked-sequence-transform") { chars.chunkedSequence(-2) { calls++; it.length }; "created" }
    observeWindowSize("windowed-equal") { chars.windowed(0, 0) }
    observeWindowSize("windowed-size") { chars.windowed(0, 1) }
    observeWindowSize("windowed-step") { chars.windowed(2, 0) }
    observeWindowSize("windowed-transform-equal") { chars.windowed(-1, -1) { calls++; it.length } }
    observeWindowSize("windowed-transform-step") { chars.windowed(2, -1) { calls++; it.length } }
    observeWindowSize("windowed-sequence") { chars.windowedSequence(0, 1); "created" }
    observeWindowSize("windowed-sequence-transform") { chars.windowedSequence(2, 0) { calls++; it.length }; "created" }
    observeWindowSize("windowed-sequence-equal") { chars.windowedSequence(Int.MIN_VALUE, Int.MIN_VALUE); "created" }
    println("invalid receiver reads=${text.reads}, transform calls=$calls")
}

private fun caseEdgeKotlinTextChunkedSequenceTransformEdgeCases() {
    val transformedLengths: kotlin.sequences.Sequence<Int> =
        "abcdef".chunkedSequence(2) { _: CharSequence -> 2 }
    println(transformedLengths.toList())

    val sequenceText: CharSequence = "abcde"
    println(sequenceText.chunkedSequence(2) { _: CharSequence -> "chunk" }.toList())

    println("".chunkedSequence(3) { _: CharSequence -> 1 }.toList())
    println("abc".chunkedSequence(10) { _: CharSequence -> "single" }.toList())
    class LazyChunkSlice(val text: String, private val events: MutableList<String>, private val failRender: Boolean) : CharSequence {
        override val length: Int get() = text.length
        override fun get(index: Int): Char = text[index]
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = text.subSequence(startIndex, endIndex)
        override fun toString(): String {
            events.add("render:$text")
            if (failRender) error("chunk:render")
            return text
        }
    }
    class LazyChunkText(var text: String, var failRender: Boolean = false) : CharSequence {
        val events = mutableListOf<String>()
        val lengths = mutableListOf<Int>()
        val slices = mutableListOf<LazyChunkSlice>()
        var failNextLength = false
        var failNextSlice = false
        override val length: Int
            get() {
                if (failNextLength) {
                    failNextLength = false
                    events.add("length:throw")
                    error("chunk:length")
                }
                val reported = if (lengths.isEmpty()) text.length else lengths.removeAt(0)
                events.add("length:$reported")
                return reported
            }
        override fun get(index: Int): Char = error("unexpected indexed read")
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence {
            events.add("slice:$startIndex:$endIndex")
            if (failNextSlice) { failNextSlice = false; error("chunk:slice") }
            val slice = LazyChunkSlice(text.substring(startIndex, endIndex), events, failRender)
            slices.add(slice)
            return slice
        }
    }
    for (size in listOf(1, 2, 3, Int.MAX_VALUE)) {
        for (replacement in listOf("abc", "abcdef", "")) {
            val receiver = LazyChunkText("abcd", true)
            val sequence = receiver.chunkedSequence(size) { slice ->
                receiver.events.add("callback:${slice is LazyChunkSlice}:${slice === receiver.slices.last()}")
                slice.length
            }
            receiver.text = replacement
            val iterator = sequence.iterator()
            println(iterator.hasNext())
            println(iterator.hasNext())
            for (attempt in 0 until 6) {
                if (!iterator.hasNext()) break
                try { println(iterator.next()) }
                catch (_: IndexOutOfBoundsException) { println("chunk:index-error") }
                catch (error: IllegalStateException) { println(error.message) }
            }
            if (iterator.hasNext()) println("chunk:still-has-next")
            else try { iterator.next() } catch (_: NoSuchElementException) { println("chunk:done") }
            println(receiver.events)
        }
    }
    val changing = LazyChunkText("abcd")
    val changingSeq = changing.chunkedSequence(3) { it.length }
    changing.lengths.addAll(listOf(2, 1))
    println(changingSeq.iterator().next())
    println(changing.events)
    val callback = LazyChunkText("abcd")
    var calls = 0
    val callbackSeq = callback.chunkedSequence(2) { slice ->
        callback.events.add("callback:${slice is LazyChunkSlice}")
        if (calls++ == 0) error("chunk:callback")
        slice.length
    }
    val failed = callbackSeq.iterator()
    try { failed.next() } catch (error: IllegalStateException) { println(error.message) }
    println(failed.next())
    println(callbackSeq.iterator().next())
    println(callback.events)
    val rendered = LazyChunkText("abcd", true)
    val renderedIterator = rendered.chunkedSequence(2).iterator()
    try { renderedIterator.next() } catch (error: IllegalStateException) { println(error.message) }
    rendered.failRender = false
    println(renderedIterator.next())
    println(rendered.events)
    for (failLength in listOf(true, false)) {
        val receiver = LazyChunkText("abcd")
        val iterator = receiver.chunkedSequence(2) { it.length }.iterator()
        receiver.failNextLength = failLength
        receiver.failNextSlice = !failLength
        try { println(iterator.next()) } catch (error: IllegalStateException) { println(error.message) }
        try { println(iterator.next()) } catch (error: IllegalStateException) { println(error.message) }
        println(receiver.events)
    }
    class VirtualChunkText(override val length: Int) : CharSequence {
        override fun get(index: Int): Char = error("unexpected virtual get")
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence {
            if (startIndex < 0 || endIndex < startIndex || endIndex > length) error("invalid virtual slice")
            return VirtualChunkText(endIndex - startIndex)
        }
        override fun toString(): String = error("chunk:virtual-render")
    }
    val virtual = VirtualChunkText(Int.MAX_VALUE).chunkedSequence(Int.MAX_VALUE - 1) { it.length }.iterator()
    for (attempt in 0 until 3) {
        if (!virtual.hasNext()) break
        try { println(virtual.next()) } catch (error: IllegalStateException) { println(error.message) }
    }
    println(virtual.hasNext())
    val invalid = LazyChunkText("abcd")
    try { invalid.chunkedSequence(0) { error("unexpected callback") } }
    catch (error: IllegalArgumentException) { println(error.message) }
    println(invalid.events)
}

private fun caseStringTakeIfTakeUnless() {
    // takeIf: returns receiver String if predicate is true, else null
    println("hello".takeIf { it.isNotEmpty() })   // hello
    println("".takeIf { it.isNotEmpty() })        // null
    println("kotlin".takeIf { it.length > 3 })   // kotlin
    println("hi".takeIf { it.length > 5 })       // null

    // takeUnless: returns receiver String if predicate is false, else null
    println("hello".takeUnless { it.isEmpty() })  // hello
    println("".takeUnless { it.isEmpty() })       // null
    println("kotlin".takeUnless { it.length > 10 })  // kotlin
    println("hello world".takeUnless { it.length > 5 })  // null
}

private fun casePrintlnWithoutArguments() {
    println()
    println("after")
}

private fun caseEdgeKotlinTextLinesEdgeCases() {
    // empty string
    println("".lines())

    // single line (no newline)
    println("hello".lines())
    val lineBuilderSources = listOf("", "\r\n\r\n\r\n", "\r\r\n\n\r", "A\u0000\r\n\uD83D\uDE00\r\uD800\n\uDC00", "\uD800\r\n\uDC00\r", "\u2028\u2029\u0085\nZ", "\r\n  a\r\n  b\r\n")
    for (lineBuilderSource in lineBuilderSources) {
        val lineParts = lineBuilderSource.lines()
        println(lineParts.size)
        for (linePart in lineParts) println(linePart.map { it.code })
        println(lineBuilderSource.replaceIndent("> ").map { it.code })
        println(lineBuilderSource.prependIndent(".").map { it.code })
    }

    // trailing newline — runtime includes trailing empty element
    println("hello\n".lines())

    // CRLF line endings
    println("a\r\nb\r\nc".lines())

    // mixed LF and CR line endings
    println("a\nb\rc".lines())

    // only newlines
    println("\n\n".lines())

    // single newline
    println("\n".lines())

    // Windows CRLF only
    println("\r\n".lines())

    class LineScanText(var value: String, private val replacement: String?, private val failLengthAt: Int, private val failGet: Boolean, private val failSub: Boolean) : CharSequence {
        val events = mutableListOf<String>()
        private var lengths = 0
        private var reads = 0
        private var subs = 0
        override val length: Int
            get() {
                events.add("length:${value.length}")
                lengths++
                if (lengths == failLengthAt) error("line-length-failure")
                return value.length
            }
        override fun get(index: Int): Char {
            events.add("get:$index")
            reads++
            if (reads == 1 && failGet) error("line-get-failure")
            val ch = value[index]
            if (reads == 1 && replacement != null) value = replacement
            return ch
        }
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence {
            events.add("sub:$startIndex:$endIndex")
            subs++
            if (subs == 1 && failSub) error("line-sub-failure")
            return value.substring(startIndex, endIndex)
        }
    }
    val shared = LineScanText("a\r\nb\n", null, 0, false, false)
    val lines = shared.lineSequence()
    val first = lines.iterator()
    val second = lines.iterator()
    println(shared.events)
    println(first.hasNext())
    println(first.next())
    println(first.next())
    println(second.next())
    println(first.next())
    println(first.hasNext())
    println(second.next())
    println(shared.events)

    val scenarios = listOf(
        LineScanText("ab", "ab\nc", 0, false, false),
        LineScanText("abc", "a", 0, false, false),
        LineScanText("a\r", "a\r\nx", 0, false, false),
        LineScanText("a\r\nb\n", null, 2, false, false),
        LineScanText("a\rb\n", null, 0, true, false),
        LineScanText("\u0000\n\uD83D\uDF1F", null, 0, false, true),
        LineScanText("", null, 0, false, false)
    )
    for (probe in scenarios) {
        val receiver: CharSequence = probe
        val sequence = receiver.lineSequence()
        val cursor = sequence.iterator()
        println(probe.events)
        repeat(5) {
            try {
                val has = cursor.hasNext()
                println(has)
                println(cursor.hasNext())
                if (has) println(cursor.next().map { ch -> ch.code })
            } catch (error: IllegalStateException) { println(error.message) }
            catch (_: IndexOutOfBoundsException) { println("line-index-failure") }
        }
        println(probe.events)
    }
}

private fun caseEdgeStringBuilderAppendRangeEdgeCases() {
    println(StringBuilder("hello").appendRange("WORLD", 1, 4).toString())

    val sb = StringBuilder("01")
    sb.appendRange("abcd", 0, 2)
    println(sb.toString())

    val implicit = with(StringBuilder("rust")) {
        appendRange("SWIFT", 1, 4)
        toString()
    }
    println(implicit)
}

private fun caseEdgeStringBuilderDeleteAtEdgeCases() {
    println(StringBuilder("abc").deleteAt(1).toString())

    val sb = StringBuilder("xy")
    sb.deleteAt(0)
    println(sb.toString())

    val implicit = with(StringBuilder("rust")) {
        deleteAt(1)
        toString()
    }
    println(implicit)
}

// End-to-end coverage of source-level dispatch, independent of KIR callee names.
private fun parseDecimal(text: String): Double = text.toDouble()
private fun parseDecimalOrNull(text: String): Double? = text.toDoubleOrNull()
private fun matchesPattern(text: String, pattern: Regex): Boolean = text.matches(pattern)

private class NominalRangeSliceText(private val value: String) : CharSequence {
    override val length: Int get() = value.length
    override fun get(index: Int): Char = value[index]
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence =
        "member:" + value.substring(startIndex, endIndex)
    fun substring(startIndex: Int): String = "direct:" + startIndex
}
private fun nominalRangeSliceLocalOverload(source: CharSequence, range: IntRange): String {
    fun CharSequence.substring(range: IntRange): String = "lexical:" + range.first
    return source.substring(range)
}
private fun caseNominalCharSequenceSlices() {
    val actual = NominalRangeSliceText("abcdef")
    val text: CharSequence = actual
    val missing: CharSequence? = null
    val indexes: IntRange = 1..3
    println(actual.substring(2))
    println(text.substring(1, 3))
    println(text.substring(startIndex = 2))
    println(text.substring(range = indexes))
    println(text.substring(2 until 2))
    println(text.subSequence(range = indexes))
    println(missing?.subSequence(indexes))
    println(nominalRangeSliceLocalOverload(text, indexes))
}

private fun caseStringDispatch() {
    println(parseDecimal("-1.25"))
    try {
        println(parseDecimal("invalid"))
    } catch (_: NumberFormatException) {
        println("NumberFormatException")
    }
    println(parseDecimalOrNull("2.5"))
    println(parseDecimalOrNull("invalid"))
    val pattern = Regex("[a-z]+")
    println(matchesPattern("abc", pattern))
    println(matchesPattern("abc1", pattern))
}

fun reduceEdgeCharSequenceOrNull(value: CharSequence): Char? {
    return value.reduceOrNull { acc, ch -> if (ch == 'b') ch else acc }
}

private fun caseTextReduceOrNull() {
    println(reduceEdgeCharSequenceOrNull("abc") ?: 'x')
    println("abcd".reduceOrNull { acc, ch -> if (acc == 'a') acc else ch } ?: 'x')
    println("".reduceOrNull { acc, ch -> acc } ?: 'x')
    class IndexedForwardText(initial: String, private val atZero: String?) : CharSequence {
        var value = initial
        val events = mutableListOf<String>()
        override val length: Int
            get() { events.add("length:${value.length}"); return value.length }
        override fun get(index: Int): Char {
            events.add("get:$index")
            val char = value[index]
            if (index == 0 && atZero != null) value = atZero
            return char
        }
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = error("unexpected subsequence")
    }
    val scenarios = listOf(
        Triple("ab", "abz", null), Triple("abc", "a", null), Triple("abc", "", null),
        Triple("ab", null, "abz"), Triple("abc", null, "a"), Triple("abc", null, null),
        Triple("\u0000", null, null), Triple("a\u0000", null, null), Triple("", "z", null)
    )
    for ((initial, atZero, atCallback) in scenarios) {
        for (nullable in listOf(false, true)) {
            val receiver = IndexedForwardText(initial, atZero)
            var calls = 0
            val operation: (Int, Char, Char) -> Char = { index, acc, char ->
                receiver.events.add("op:$index:${acc.code}:${char.code}")
                if (calls++ == 0 && atCallback != null) receiver.value = atCallback
                char
            }
            try {
                val result = if (nullable) receiver.reduceIndexedOrNull(operation) else receiver.reduceIndexed(operation)
                println(result?.code)
            } catch (_: IndexOutOfBoundsException) { println("reduceIndexed:index-error") }
            catch (error: UnsupportedOperationException) { println(error.message) }
            println(receiver.events)
        }
    }
    for (nullable in listOf(false, true)) {
        val receiver = IndexedForwardText("ab", null)
        val operation: (Int, Char, Char) -> Char = { index, acc, char ->
            receiver.events.add("op:$index:${acc.code}:${char.code}")
            error("reduceIndexed:callback")
        }
        try {
            if (nullable) receiver.reduceIndexedOrNull(operation) else receiver.reduceIndexed(operation)
        } catch (error: IllegalStateException) { println(error.message) }
        println(receiver.events)
    }
    fun reduceIndexedForwardReturn(): String {
        "ab".reduceIndexed { _, _, _ -> return "reduceIndexed:nonlocal" }
        return "missed"
    }
    fun reduceIndexedForwardNullableReturn(): String {
        "ab".reduceIndexedOrNull { _, _, _ -> return "reduceIndexedOrNull:nonlocal" }
        return "missed"
    }
    println(reduceIndexedForwardReturn())
    println(reduceIndexedForwardNullableReturn())
    val codeUnits: CharSequence = "\uD800\u0000\uDC00"
    println(codeUnits.reduceIndexed { _, _, _ -> '\u0000' }.code)
    println(codeUnits.reduceIndexedOrNull { _, _, _ -> '\u0000' }?.code)
    println(codeUnits.reduceIndexed { _, _, value -> value }.code)
    println(codeUnits.reduceIndexedOrNull { _, _, value -> value }?.code)
    fun customIndexedForwardReturn(): String {
        val receiver: CharSequence = IndexedForwardText("ab", "abz")
        receiver.reduceIndexed { index, _, value -> return "reduceIndexed:typed:" + index + ":" + value }
        return "missed"
    }
    println(customIndexedForwardReturn())
}

private fun caseTextIndexOfAnyDefaults() {
    val text = "Kotlin"
    println(text.indexOfAny(charArrayOf('t', 'K')))
    println(text.indexOfAny(charArrayOf('t', 'K'), 2))
    println(text.indexOfAny(listOf("otl", "zz")))
    println(text.indexOfAny(listOf("otl"), 2))
    println("abc".indexOfAny(charArrayOf('x')))
    println("abc".indexOfAny(listOf("bc")))
}

private fun Char.code(): Int = this.code + 10
private fun Char.implicitCode(): Int = code

private fun caseCharCodePropertyAndSameNamedExtension() {
    val present: Char? = 'b'
    val absent: Char? = null
    println('a'.code)
    println('a'.code())
    println('a'.implicitCode())
    println(present?.code)
    println(present?.code())
    println(absent?.code)
    println(absent?.code())
}

private fun classifyISOControl(c: Char): Boolean = c.isISOControl()

private fun sharedISOControlProbe() {
    var count = 0
    var sum = 0
    for (code in 0..65535) {
        val actual = code.toChar().isISOControl()
        val expected = code <= 0x1F || code in 0x7F..0x9F
        check(actual == expected)
        if (actual) { count++; sum += code }
    }
    println("$count:$sum")
}

private fun caseCharISOControlBoundaries() {
    sharedISOControlProbe()
    println(classifyISOControl('\u0000'))
    println(classifyISOControl('\u001f'))
    println(classifyISOControl(' '))
    println(classifyISOControl('\u007e'))
    println(classifyISOControl('\u007f'))
    println(classifyISOControl('\u009f'))
    println(classifyISOControl('\u00a0'))
    println(classifyISOControl('\ud800'))
    println(classifyISOControl('\uffff'))
}

private fun selectedLocalMin(source: CharSequence, order: Comparator<Char>): Char {
    fun CharSequence.minWith(comparator: Comparator<Char>): Char = 'z'
    return source.minWith(order)
}

private fun caseCharSequenceComparatorMinimum() {
    val narrow = Comparator<Char> { a, b -> b.compareTo(a) }
    val wide = Comparator<Any> { a, b -> a.toString().compareTo(b.toString()) }
    val source: CharSequence = "cab"
    val empty: CharSequence = ""
    val absent: CharSequence? = null
    class ComparatorMaxText(initial: String, private val atZero: String?) : CharSequence {
        var value = initial
        val events = mutableListOf<String>()
        override val length: Int
            get() { events.add("length:${value.length}"); return value.length }
        override fun get(index: Int): Char {
            events.add("get:$index")
            val char = value[index]
            if (index == 0 && atZero != null) value = atZero
            return char
        }
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = error("unexpected subsequence")
    }
    val maxScenarios = listOf(
        Triple("cd", "cdz", null), Triple("cde", "c", null),
        Triple("cd", null, "cdz"), Triple("cde", null, "c"),
        Triple("bacb", null, null), Triple("\u0000", null, null),
        Triple("a\u0000", null, null), Triple("", "z", null)
    )
    for ((initial, atZero, atCompare) in maxScenarios) {
        for (nullable in listOf(false, true)) {
            val receiver = ComparatorMaxText(initial, atZero)
            var calls = 0
            val comparator = Comparator<Char> { current, element ->
                receiver.events.add("cmp:${current.code}:${element.code}")
                if (calls++ == 0 && atCompare != null) receiver.value = atCompare
                current.compareTo(element)
            }
            try {
                val result = if (nullable) receiver.maxWithOrNull(comparator) else receiver.maxWith(comparator)
                println(result?.code)
            } catch (_: IndexOutOfBoundsException) { println("maxWith:index-error") }
            catch (error: NoSuchElementException) { println("maxWith:empty:${error.message}") }
            println(receiver.events)
        }
    }
    for (nullable in listOf(false, true)) {
        val receiver = ComparatorMaxText("baC", null)
        val ties = Comparator<Char> { current, element ->
            receiver.events.add("cmp:${current.code}:${element.code}")
            0
        }
        println((if (nullable) receiver.maxWithOrNull(ties) else receiver.maxWith(ties))?.code)
        println(receiver.events)
        val failure = ComparatorMaxText("ab", null)
        val throwing = Comparator<Char> { current, element ->
            failure.events.add("cmp:${current.code}:${element.code}")
            error("maxWith:callback")
        }
        try {
            if (nullable) failure.maxWithOrNull(throwing) else failure.maxWith(throwing)
        } catch (error: IllegalStateException) { println(error.message) }
        println(failure.events)
    }
    val wideMax = Comparator<Any> { current, element -> current.toString().compareTo(element.toString()) }
    val wideText: CharSequence = "cab"
    println(wideText.maxWith(wideMax))
    println(wideText.maxWithOrNull(wideMax))
    println(source.minWith(narrow))
    println(source.minWithOrNull(wide))
    println("cab".minWith(wide))
    println(empty.minWithOrNull(narrow))
    println(absent?.minWith(wide))
    println(selectedLocalMin(source, narrow))
    val minCodeUnits: CharSequence = "\uD800\u0000\uDC00"
    val equalCodeUnits = Comparator<Any> { _, _ -> 0 }
    val codeUnitOrder = Comparator<Char> { a, b -> a.compareTo(b) }
    println(minCodeUnits.minWith(equalCodeUnits).code)
    println(minCodeUnits.minWithOrNull(equalCodeUnits)?.code)
    println(minCodeUnits.minWith(codeUnitOrder).code)
    println(minCodeUnits.minWithOrNull(codeUnitOrder)?.code)
    class ComparatorMinText(initial: String, private val atZero: String?) : CharSequence {
        var value = initial
        val events = mutableListOf<String>()
        override val length: Int
            get() { events.add("length:${value.length}"); return value.length }
        override fun get(index: Int): Char {
            events.add("get:$index")
            val char = value[index]
            if (index == 0 && atZero != null) value = atZero
            return char
        }
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = error("unexpected subsequence")
    }
    val scenarios = listOf(
        Triple("cd", "cda", null), Triple("cde", "c", null),
        Triple("cd", null, "cda"), Triple("cde", null, "c"),
        Triple("bacb", null, null), Triple("\u0000", null, null),
        Triple("a\u0000", null, null), Triple("", "z", null)
    )
    for ((initial, atZero, atCompare) in scenarios) {
        for (nullable in listOf(false, true)) {
            val receiver = ComparatorMinText(initial, atZero)
            var calls = 0
            val comparator = Comparator<Char> { current, element ->
                receiver.events.add("cmp:${current.code}:${element.code}")
                if (calls++ == 0 && atCompare != null) receiver.value = atCompare
                current.compareTo(element)
            }
            try {
                val result = if (nullable) receiver.minWithOrNull(comparator) else receiver.minWith(comparator)
                println(result?.code)
            } catch (_: IndexOutOfBoundsException) { println("minWith:index-error") }
            catch (error: NoSuchElementException) { println("minWith:empty:${error.message}") }
            println(receiver.events)
        }
    }
    for (nullable in listOf(false, true)) {
        val receiver = ComparatorMinText("baC", null)
        val ties = Comparator<Char> { current, element ->
            receiver.events.add("cmp:${current.code}:${element.code}")
            0
        }
        println((if (nullable) receiver.minWithOrNull(ties) else receiver.minWith(ties))?.code)
        println(receiver.events)
        val failure = ComparatorMinText("ab", null)
        val throwing = Comparator<Char> { current, element ->
            failure.events.add("cmp:${current.code}:${element.code}")
            error("minWith:callback")
        }
        try {
            if (nullable) failure.minWithOrNull(throwing) else failure.minWith(throwing)
        } catch (error: IllegalStateException) { println(error.message) }
        println(failure.events)
    }
}

private fun caseBitCountFunctionsExecuteThroughBundledKotlin() {
    println(255.countOneBits())
    println((-1).countOneBits())
    println(Int.MIN_VALUE.countLeadingZeroBits())
    println(1.countLeadingZeroBits())
    println(0.countTrailingZeroBits())
    println(1024.countTrailingZeroBits())
    println(255L.countOneBits())
    println(Long.MAX_VALUE.countOneBits())
    println(255L.countLeadingZeroBits())
    println(0L.countLeadingZeroBits())
    println(0L.countTrailingZeroBits())
    println(1024L.countTrailingZeroBits())
}

private fun printBundledIntOneBitOperations(value: Int) {
    println(value.takeHighestOneBit())
    println(value.takeLowestOneBit())
}

private fun printBundledLongOneBitOperations(value: Long) {
    println(value.takeHighestOneBit())
    println(value.takeLowestOneBit())
}

private fun caseOneBitFunctionsExecuteThroughBundledKotlin() {
    printBundledIntOneBitOperations(0)
    printBundledIntOneBitOperations(-1)
    printBundledIntOneBitOperations(Int.MAX_VALUE)
    printBundledIntOneBitOperations(Int.MIN_VALUE)
    printBundledIntOneBitOperations(0x12345678)
    printBundledLongOneBitOperations(0L)
    printBundledLongOneBitOperations(-1L)
    printBundledLongOneBitOperations(Long.MAX_VALUE)
    printBundledLongOneBitOperations(Long.MIN_VALUE)
    printBundledLongOneBitOperations(0x12345678L)
}

private fun printBundledByteBits(value: Byte) {
    println(value.countOneBits())
    println(value.countLeadingZeroBits())
    println(value.countTrailingZeroBits())
    println(value.takeHighestOneBit())
    println(value.takeLowestOneBit())
}

private fun printBundledShortBits(value: Short) {
    println(value.countOneBits())
    println(value.countLeadingZeroBits())
    println(value.countTrailingZeroBits())
    println(value.takeHighestOneBit())
    println(value.takeLowestOneBit())
}

private fun printBundledUByteBits(value: UByte) {
    println(value.countOneBits())
    println(value.countLeadingZeroBits())
    println(value.countTrailingZeroBits())
    println(value.takeHighestOneBit())
    println(value.takeLowestOneBit())
}

private fun printBundledUShortBits(value: UShort) {
    println(value.countOneBits())
    println(value.countLeadingZeroBits())
    println(value.countTrailingZeroBits())
    println(value.takeHighestOneBit())
    println(value.takeLowestOneBit())
}

private fun printBundledUIntBits(value: UInt) {
    println(value.countOneBits())
    println(value.countLeadingZeroBits())
    println(value.countTrailingZeroBits())
    println(value.takeHighestOneBit())
    println(value.takeLowestOneBit())
}

private fun printBundledULongBits(value: ULong) {
    println(value.countOneBits())
    println(value.countLeadingZeroBits())
    println(value.countTrailingZeroBits())
    println(value.takeHighestOneBit())
    println(value.takeLowestOneBit())
}

private fun caseSmallAndUnsignedBitFunctionsExecuteThroughBundledKotlin() {
    printBundledByteBits(0.toByte())
    printBundledByteBits(1.toByte())
    printBundledByteBits((-1).toByte())
    printBundledByteBits(64.toByte())
    printBundledShortBits(0.toShort())
    printBundledShortBits((-1).toShort())
    printBundledShortBits(0x1234.toShort())
    printBundledUByteBits(0u.toUByte())
    printBundledUByteBits(255u.toUByte())
    printBundledUByteBits(64u.toUByte())
    printBundledUShortBits(0u.toUShort())
    printBundledUShortBits(0xFFFFu.toUShort())
    printBundledUShortBits(0x1234u.toUShort())
    printBundledUIntBits(0u)
    printBundledUIntBits(0xFFFFFFFFu)
    printBundledUIntBits(0x12345678u)
    printBundledULongBits(0uL)
    printBundledULongBits(0xFFFFFFFFFFFFFFFFuL)
    printBundledULongBits(0x123456789ABCDEFuL)
}

private fun caseRotateExecutesThroughBundledKotlin() {
    println(1.rotateLeft(1))
    println(1.rotateLeft(31))
    println(1.rotateLeft(32))
    println(1.rotateLeft(-1))
    println((-1).rotateLeft(5))
    println(Int.MIN_VALUE.rotateLeft(1))
    println(1.rotateRight(1))
    println(1.rotateRight(32))
    println(0x12345678.rotateRight(8))
    println(1L.rotateLeft(63))
    println(1L.rotateLeft(64))
    println(1L.rotateRight(1))
    println(Long.MIN_VALUE.rotateRight(1))
    println(0x0F0F0F0F.rotateLeft(4).rotateRight(4))
}

private fun hexFormatNumberTokenEscaped(value: String): String =
    value.replace("\r", "<CR>").replace("\n", "<LF>").replace("\t", "<TAB>")

private fun caseHexFormatNumberBuilderValidation() {
    val format = HexFormat {
        number {
            println("number defaults=${prefix.isEmpty()}:${suffix.isEmpty()}")
            prefix = "0x"
            suffix = "h"
            // Bare DSL writes and explicit receiver writes must fail at the setter,
            // before updating either previous value or reaching the builder's build().
            for (token in arrayOf("\n", "\r", "x\ny", "x\ry", "x\r\ny")) {
                try {
                    prefix = token
                    println("prefix accepted " + hexFormatNumberTokenEscaped(token))
                } catch (failure: IllegalArgumentException) {
                    println(hexFormatNumberTokenEscaped(failure.message ?: "") + "|prefix=" + hexFormatNumberTokenEscaped(prefix))
                }
                try {
                    this.suffix = token
                    println("suffix accepted " + hexFormatNumberTokenEscaped(token))
                } catch (failure: IllegalArgumentException) {
                    println(hexFormatNumberTokenEscaped(failure.message ?: "") + "|suffix=" + hexFormatNumberTokenEscaped(suffix))
                }
            }
            prefix = "\t"
            suffix = "中"
            println("number valid=" + hexFormatNumberTokenEscaped(prefix) + ":" + suffix)
            prefix = ""
            suffix = ""
        }
    }
    println("number reset=${format.number.prefix.isEmpty()}:${format.number.suffix.isEmpty()}")
    val tokens = HexFormat { number { prefix = "0x"; suffix = "h" } }
    println("number token roundtrip=" + "0XffH".hexToInt(tokens))
}

// Scratch regression, Kotlin/JVM reference fixed independently.
class SetterControl {
    var calls: Int = 0
    var value: Int = 1
        set(v) {
            calls += 1
            field = v * 2
        }
    var plain: Int = 0
    fun update() {
        value += 1
        value++
        plain += 3
    }
}
fun caseKuu1767HexFormatCompoundSetters() {
    HexFormat {
        bytes {
            bytesPerLine = 1
            bytesPerGroup = 1
            bytePrefix = "["
            byteSuffix = "]"
            byteSeparator = ":"
            try { bytesPerLine -= 1 } catch (failure: IllegalArgumentException) {
                println("line-compound")
            }
            println(bytesPerLine)
            try { bytesPerGroup-- } catch (failure: IllegalArgumentException) {
                println("group-postfix")
            }
            println(bytesPerGroup)
            try { bytePrefix += "\n" } catch (failure: IllegalArgumentException) {
                println("prefix-compound")
            }
            println(bytePrefix)
            try { byteSuffix += "\r" } catch (failure: IllegalArgumentException) {
                println("suffix-compound")
            }
            println(byteSuffix)
            try { byteSeparator += "\r" } catch (failure: IllegalArgumentException) {
                println("separator-compound")
            }
            println(byteSeparator)
            groupSeparator += "\n"
            println(groupSeparator.endsWith("\n"))
        }
    }
    val control = SetterControl()
    control.update()
    println(control.value)
    println(control.calls)
    println(control.plain)
}

// KUU-1106: Kotlin 2.2+ HexFormat APIs are stable without stdlib opt-in.
private fun caseMigratedHexFormatBuilder() {
    caseHexFormatNumberBuilderValidation()
    println(255.toHexString())
    println(255L.toHexString())
    println(byteArrayOf(1, 2).toHexString())
    println("ff".hexToInt())
    println("ff".hexToLong())
    println("ff".hexToShort())
    println("ff".hexToUByte())
    val lengthFormat = HexFormat {
        number {
            println("minLength default=" + minLength)
            minLength = 4
            for (length in intArrayOf(0, -1, Int.MIN_VALUE)) {
                try {
                    this.minLength = length
                    println("minLength accepted=" + minLength)
                } catch (failure: IllegalArgumentException) {
                    println((failure.message ?: "") + "|previous=" + minLength)
                }
            }
            minLength = 1
            println("minLength valid=" + minLength)
            // Observe the largest valid length without requesting its huge formatted string.
            minLength = Int.MAX_VALUE
            println("minLength valid=" + minLength)
            minLength = 4
            removeLeadingZeros = true
        }
    }
    println("minLength finalized=" + lengthFormat.number.minLength)
    println("minLength formatted=" + 255.toHexString(lengthFormat))
    println("ff".hexToUShort())
    println("ff".hexToUInt())
    println("ff".hexToULong())
    println("0102".hexToByteArray().toHexString())
    println(byteArrayOf(1, 2, 3).toHexString(1, 3))
    println(HexFormat {}.upperCase)
    println(255.toHexString(HexFormat.UpperCase))
    val format = HexFormat {
        upperCase = true
        number {
            prefix = "0x"
            removeLeadingZeros = true
            minLength = 4
        }
        bytes {
            byteSeparator = ":"
            bytePrefix = "["
            byteSuffix = "]"
        }
    }
    val byteOptions: HexFormat.BytesHexFormat = format.bytes
    val numberOptions: HexFormat.NumberHexFormat = format.number
    println(byteOptions.byteSeparator)
    println(numberOptions.minLength)
    println(255.toHexString(format))
    println("0x00FF".hexToInt(format))
    val encoded = byteArrayOf(1, -1).toHexString(format)
    println(encoded)
    println(encoded.hexToByteArray(format).toHexString())
    println(255.toHexString(HexFormat { number.removeLeadingZeros = true }))
}

private fun caseHexFormatDescriptions() {
    val format = HexFormat.Default
    println(format.upperCase)
    println(format.bytes.byteSeparator)
    println(format.number.minLength)
    println(format.toString())
    val custom = HexFormat {
        upperCase = true
        bytes {
            bytesPerLine = 8
            bytesPerGroup = 2
            groupSeparator = "a\nb\rc"
            byteSeparator = ":"
            bytePrefix = "["
            byteSuffix = "]"
        }
        number {
            prefix = "0x"
            suffix = "h"
            removeLeadingZeros = true
            minLength = 4
        }
    }
    // Keep embedded newline/CR characters observable despite runner CR normalization.
    println(custom.toString().replace("\r", "<CR>"))
    println(custom.bytes.toString().replace("\r", "<CR>"))
    println(custom.number.toString())
}

private class MigratedIfEmptyCountingCharSequence(private val value: String) : CharSequence {
    var lengthReads: Int = 0
    var getCalls: Int = 0

    override val length: Int
        get() {
            lengthReads++
            return value.length
        }

    override fun get(index: Int): Char {
        getCalls++
        return value[index]
    }

    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence =
        value.substring(startIndex, endIndex)
}

private fun migratedIfEmptyChoose(value: CharSequence, defaultValue: () -> CharSequence): CharSequence =
    value.ifEmpty(defaultValue)

private class SharedQuantifierTrace(private val count: Int) : CharSequence {
    var reads = 0
    override val length: Int get() { reads++; return count }
    override fun get(index: Int): Char = throw IllegalStateException("unexpected index $index")
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = throw IllegalStateException("unexpected slice")
}

private fun sharedQuantifierProbe() {
    for (size in listOf(Int.MIN_VALUE, -1, 0, 1, Int.MAX_VALUE)) {
        val input = SharedQuantifierTrace(size)
        println("${input.any()}:${input.reads}")
        println("${input.none()}:${input.reads}")
    }
    val any: (CharSequence) -> Boolean = CharSequence::any
    val none: (CharSequence) -> Boolean = CharSequence::none
    val mutable: CharSequence = StringBuilder()
    println("${any(mutable)}:${none(mutable)}")
    (mutable as StringBuilder).append('a')
    println("${any(mutable)}:${none(mutable)}")
}

private fun caseMigratedCharSequenceIfEmptyOnlyReadsLength() {
    sharedQuantifierProbe()
    val nonEmpty = MigratedIfEmptyCountingCharSequence("text")
    val retained = migratedIfEmptyChoose(nonEmpty) { MigratedIfEmptyCountingCharSequence("fallback") }
    println(retained === nonEmpty)
    println(nonEmpty.lengthReads)
    println(nonEmpty.getCalls)

    val empty = MigratedIfEmptyCountingCharSequence("")
    val fallback = MigratedIfEmptyCountingCharSequence("replacement")
    val replaced = migratedIfEmptyChoose(empty) { fallback }
    println(replaced === fallback)
    println(empty.lengthReads)
    println(empty.getCalls)

    val builder = StringBuilder("builder")
    println(migratedIfEmptyChoose(builder) { StringBuilder("fallback") } === builder)
    val emptyBuilder = StringBuilder()
    val builderFallback = StringBuilder("fallback")
    println(migratedIfEmptyChoose(emptyBuilder) { builderFallback } === builderFallback)
}

private fun caseSingleByteCharsetControls() {
    val all = ByteArray(256) { it.toByte() }
    val latin = String(all, Charsets.ISO_8859_1)
    val ascii = String(all, Charsets.US_ASCII)
    check(latin.length == 256 && ascii.length == 256)
    for (i in 0 until 256) {
        check(latin[i].code == i)
        check(ascii[i].code == (if (i < 128) i else 0xfffd))
    }
    println(String(byteArrayOf(), Charsets.US_ASCII).length)
    println(String(byteArrayOf(), Charsets.ISO_8859_1).length)
    val bytes = byteArrayOf(0, 13, 10, 127, -128, -1)
    println(bytes.toString(Charsets.US_ASCII).map { it.code }.joinToString(","))
    println(bytes.toString(Charsets.ISO_8859_1).map { it.code }.joinToString(","))
    val text = String(charArrayOf(
        65.toChar(), 233.toChar(), 0xD83D.toChar(), 0xDE00.toChar(),
        0xD800.toChar(), 66.toChar(), 0xDC00.toChar()
    ))
    println(text.toByteArray(Charsets.US_ASCII).joinToString(","))
    println(text.toByteArray(Charsets.ISO_8859_1).joinToString(","))
    println(String(byteArrayOf(0xED.toByte(), 0xA0.toByte(), 0x80.toByte()), Charsets.UTF_8).length)
}

private fun caseBuildStringImplicitReceiverMethods() {
    println(buildString { append("x"); reverse() })
    println(buildString { append("abc"); reverse() })
    println(buildString { append("abc"); clear(); append("z") })
    println(buildString { append("abc"); deleteAt(1) })
    println(buildString { append("abc"); deleteCharAt(0) })
    println(buildString { append("abc"); setCharAt(1, 'Y') })
    println(buildString { append("abc"); set(2, 'Z') })
    println(buildString { append("abc"); append(get(1)) })
    println(buildString { append("ab"); append(capacity() > 0) })
    println(buildString { append("ab"); ensureCapacity(64); trimToSize(); append("c") })
    println(buildString { append("abcd"); setRange(1, 3, "XY") })
    println(buildString { append("abcd"); deleteRange(1, 3) })
    println(buildString { append("hello"); append(toString().length) })
    for (source in listOf("", buildString { append("ab") }, "\u0000", "a\uD83D\uDE00")) {
        val generic: CharSequence = source
        for (count in listOf(-1, 0, 1, 2, 4)) {
            try {
                val repeated = source.repeat(count)
                println(repeated.map { it.code })
                println(repeated == generic.repeat(count))
                if (count == 1 && source.isNotEmpty()) println(repeated === source)
            } catch (e: IllegalArgumentException) {
                println(e.message)
            }
        }
    }
}

private fun caseCharSequenceListMaterialization() {
    class LiveListText(initial: String, val afterFirst: String?, val reportedLength: Int?) : CharSequence {
        var text = initial
        val trace = mutableListOf<String>()
        override val length: Int
            get() {
                trace.add("length")
                return reportedLength ?: text.length
            }
        override fun get(index: Int): Char {
            trace.add("get:$index")
            val value = text[index]
            if (index == 0 && afterFirst != null) text = afterFirst
            return value
        }
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence =
            error("unexpected slice")
        override fun toString(): String {
            trace.add("render")
            return "display-only"
        }
    }
    for (mutable in listOf(false, true)) {
        for ((initial, afterFirst) in listOf("" to null, "a" to null,
                "a\uD83D\uDE00" to null, "ab" to "abcd", "abcd" to "a", "a" to "abc")) {
            val receiver = LiveListText(initial, afterFirst, null)
            if (mutable) {
                val result = receiver.toMutableList()
                println(result.map { it.code })
                result.add('z')
                println(result.map { it.code })
            } else {
                println(receiver.toList().map { it.code })
            }
            println(receiver.trace)
            println(receiver.text.length)
        }
        val negative = LiveListText("abc", null, -1)
        try {
            if (mutable) println(negative.toMutableList())
            else println(negative.toList())
        } catch (_: IllegalArgumentException) {
            println("negative capacity")
        }
        println(negative.trace)
    }
}

fun main() {
    println("[char_sequence_list_materialization]")
    caseCharSequenceListMaterialization()
    println("[build_string_implicit_receiver_methods]")
    caseBuildStringImplicitReceiverMethods()
    println("[migrated_char_sequence_if_empty_only_reads_length]")
    caseMigratedCharSequenceIfEmptyOnlyReadsLength()
    println("[kuu1767_hex_format_compound_setters]")
    caseKuu1767HexFormatCompoundSetters()
    println("[migrated_hex_format_builder]")
    caseMigratedHexFormatBuilder()
    println("[hex_format_descriptions]")
    caseHexFormatDescriptions()

    println("[bundled_bit_count]")
    caseBitCountFunctionsExecuteThroughBundledKotlin()
    println("[bundled_take_one_bit]")
    caseOneBitFunctionsExecuteThroughBundledKotlin()
    println("[bundled_small_unsigned_bits]")
    caseSmallAndUnsignedBitFunctionsExecuteThroughBundledKotlin()
    println("[bundled_rotate]")
    caseRotateExecutesThroughBundledKotlin()
    println("[char_code_property_and_same_named_extension]")
    caseCharCodePropertyAndSameNamedExtension()
    println("[char_iso_control_boundaries]")
    caseCharISOControlBoundaries()
    println("[char_sequence_comparator_minimum]")
    caseCharSequenceComparatorMinimum()
    println("[string_dispatch]")
    caseStringDispatch()
    println("[string_builder_code_point_methods_use_utf16]")
    caseStringBuilderCodePointMethodsUseUTF16()
    println("[nominal_char_sequence_slices]")
    caseNominalCharSequenceSlices()
    println("[inherited_and_any_erased_class_to_string_use_overrides]")
    caseInheritedAndAnyErasedClassToStringUseOverrides()
    println("[inherited_object_to_string_across_string_paths]")
    caseInheritedObjectToStringAcrossStringPaths()
    println("[list_of_string_join_to_string_dispatches_char_sequence_length]")
    caseListOfStringJoinToStringDispatchesCharSequenceLength()
    println("[char_sequence_length_across_implementations]")
    caseCharSequenceLengthAcrossImplementations()
    println("[char_sequence_get_across_implementations]")
    caseCharSequenceGetAcrossImplementations()
    println("[polymorphic_class_to_string_uses_virtual_dispatch_in_concat_and_println]")
    casePolymorphicClassToStringUsesVirtualDispatchInConcatAndPrintln()
    println("[sorted_result_join_to_string_binds_iterable_extension]")
    caseSortedResultJoinToStringBindsIterableExtension()
    println("[nullable_string_plus_and_compound_assign_render_null_literal]")
    caseNullableStringPlusAndCompoundAssignRenderNullLiteral()
    println("[nullable_class_concatenation_prints_null_for_actual_null]")
    caseNullableClassConcatenationPrintsNullForActualNull()
    println("[class_concatenation_and_interpolation_call_overridden_to_string]")
    caseClassConcatenationAndInterpolationCallOverriddenToString()
    println("[edge_substring_after_last_edge_cases]")
    caseEdgeSubstringAfterLastEdgeCases()
    println("[edge_substring_after_edge_cases]")
    caseEdgeSubstringAfterEdgeCases()
    println("[edge_string_content_equals_edge_cases]")
    caseEdgeStringContentEqualsEdgeCases()
    println("[edge_number_format_exception_catch]")
    caseEdgeNumberFormatExceptionCatch()
    println("[edge_string_hoffilter]")
    caseEdgeStringHOFFilter()
    println("[edge_string_hofmap]")
    caseEdgeStringHOFMap()
    println("[edge_string_hofaggregates]")
    caseEdgeStringHOFAggregates()
    println("[edge_string_hoffind_find_last]")
    caseEdgeStringHOFFindFindLast()
    println("[edge_string_hoffirst_last_single]")
    caseEdgeStringHOFFirstLastSingle()
    println("[edge_string_hofnullable]")
    caseEdgeStringHOFNullable()
    println("[edge_string_hofpartition]")
    caseEdgeStringHOFPartition()
    println("[edge_string_hofreduce]")
    caseEdgeStringHOFReduce()
    println("[text_reduce_or_null_edges]")
    caseTextReduceOrNull()
    println("[edge_string_hoftake_drop_while]")
    caseEdgeStringHOFTakeDropWhile()
    caseStringPredicateSliceBoundaries()
    println("[edge_string_pure_kotlin_accessors]")
    caseEdgeStringPureKotlinAccessors()
    println("[edge_string_pure_kotlin_number_parsing]")
    caseEdgeStringPureKotlinNumberParsing()
    println("[edge_base64_range_and_destination_apis]")
    caseEdgeBase64RangeAndDestinationAPIs()
    println("[edge_encoding_edge_cases]")
    caseEdgeEncodingEdgeCases()
    println("[edge_decode_to_string_range_edge_cases]")
    caseEdgeDecodeToStringRangeEdgeCases()
    println("[edge_kotlin_text_first_not_null_of_edge_cases]")
    caseEdgeKotlinTextFirstNotNullOfEdgeCases()
    println("[edge_kotlin_text_first_not_null_of_or_null_edge_cases]")
    caseEdgeKotlinTextFirstNotNullOfOrNullEdgeCases()
    println("[edge_kotlin_text_reduce_right_indexed_edge_cases]")
    caseEdgeKotlinTextReduceRightIndexedEdgeCases()
    println("[edge_kotlin_text_reduce_right_indexed_or_null_edge_cases]")
    caseEdgeKotlinTextReduceRightIndexedOrNullEdgeCases()
    println("[edge_kotlin_text_reduce_right_or_null_edge_cases]")
    caseEdgeKotlinTextReduceRightOrNullEdgeCases()
    println("[edge_kotlin_text_sum_by_edge_cases]")
    caseEdgeKotlinTextSumByEdgeCases()
    println("[edge_kotlin_text_sum_by_double_edge_cases]")
    caseEdgeKotlinTextSumByDoubleEdgeCases()
    println("[edge_kotlin_text_char_sequence_zip_with_next_edge_cases]")
    caseEdgeKotlinTextCharSequenceZipWithNextEdgeCases()
    println("[edge_kotlin_text_char_sequence_zip_edge_cases]")
    caseEdgeKotlinTextCharSequenceZipEdgeCases()
    println("[edge_kotlin_text_replace_range_edge_cases]")
    caseEdgeKotlinTextReplaceRangeEdgeCases()
    println("[char_sequence_replace_range_append_trace]")
    caseCharSequenceReplaceRangeAppendTrace()
    println("[string_replace_range_custom_replacement_trace]")
    caseStringReplaceRangeCustomReplacementTrace()
    println("[edge_kotlin_text_replace_indent_by_margin_edge_cases]")
    caseEdgeKotlinTextReplaceIndentByMarginEdgeCases()
    println("[edge_kotlin_text_remove_prefix_suffix_char_sequence_edge_cases]")
    caseEdgeKotlinTextRemovePrefixSuffixCharSequenceEdgeCases()
    println("[edge_kotlin_text_string_search_default_arguments_and_implicit_receiver]")
    caseEdgeKotlinTextStringSearchDefaultArgumentsAndImplicitReceiver()
    println("[edge_kotlin_text_index_of_first_predicate_edge_cases]")
    caseEdgeKotlinTextIndexOfFirstPredicateEdgeCases()
    println("[edge_kotlin_text_index_of_any_chars_edge_cases]")
    caseEdgeKotlinTextIndexOfAnyCharsEdgeCases()
    println("[edge_kotlin_text_index_of_any_strings_edge_cases]")
    caseEdgeKotlinTextIndexOfAnyStringsEdgeCases()
    println("[text_index_of_any_defaults]")
    caseTextIndexOfAnyDefaults()
    println("[edge_kotlin_text_last_index_of_any_chars_edge_cases]")
    caseEdgeKotlinTextLastIndexOfAnyCharsEdgeCases()
    println("[edge_kotlin_text_last_index_of_any_strings_edge_cases]")
    caseEdgeKotlinTextLastIndexOfAnyStringsEdgeCases()
    println("[edge_kotlin_text_find_any_of_strings_edge_cases]")
    caseEdgeKotlinTextFindAnyOfStringsEdgeCases()
    println("[edge_kotlin_text_find_last_any_of_strings_edge_cases]")
    caseEdgeKotlinTextFindLastAnyOfStringsEdgeCases()
    println("[edge_kotlin_text_substring_edge_cases]")
    caseEdgeKotlinTextSubstringEdgeCases()
    println("[edge_kotlin_text_index_of_edge_cases]")
    caseEdgeKotlinTextIndexOfEdgeCases()
    println("[edge_kotlin_text_index_of_ignore_case_edge_cases]")
    caseEdgeKotlinTextIndexOfIgnoreCaseEdgeCases()
    println("[edge_kotlin_text_trim_edge_cases]")
    caseEdgeKotlinTextTrimEdgeCases()
    println("[edge_kotlin_text_pad_edge_cases]")
    caseEdgeKotlinTextPadEdgeCases()
    println("[edge_kotlin_text_take_drop_edge_cases]")
    caseEdgeKotlinTextTakeDropEdgeCases()
    println("[edge_kotlin_text_take_negative_throws]")
    caseEdgeKotlinTextTakeNegativeThrows()
    println("[edge_kotlin_text_drop_negative_throws]")
    caseEdgeKotlinTextDropNegativeThrows()
    println("[edge_kotlin_text_take_last_negative_throws]")
    caseEdgeKotlinTextTakeLastNegativeThrows()
    println("[edge_kotlin_text_drop_last_negative_throws]")
    caseEdgeKotlinTextDropLastNegativeThrows()
    println("[edge_kotlin_text_split_edge_cases]")
    caseEdgeKotlinTextSplitEdgeCases()
    println("[edge_kotlin_text_split_to_seq_edge_cases]")
    caseEdgeKotlinTextSplitToSeqEdgeCases()
    println("[edge_string_builder_delete_range_edge_cases]")
    caseEdgeStringBuilderDeleteRangeEdgeCases()
    println("[edge_string_builder_insert_edge_cases]")
    caseEdgeStringBuilderInsertEdgeCases()
    println("[edge_string_builder_insert_range_edge_cases]")
    caseEdgeStringBuilderInsertRangeEdgeCases()
    println("[edge_string_builder_reverse_surrogate_pairs]")
    caseEdgeStringBuilderReverseSurrogatePairs()
    println("[edge_string_builder_set_range_edge_cases]")
    caseEdgeStringBuilderSetRangeEdgeCases()
    println("[edge_string_builder_typed_append_overloads]")
    caseEdgeStringBuilderTypedAppendOverloads()
    println("[edge_string_builder_insert_oob]")
    caseEdgeStringBuilderInsertOOB()
    println("[edge_string_builder_capacity_constructor]")
    caseEdgeStringBuilderCapacityConstructor()
    println("[edge_string_builder_is_char_sequence_and_appendable]")
    caseEdgeStringBuilderIsCharSequenceAndAppendable()
    println("[edge_base64_padding_and_alphabets]")
    caseEdgeBase64PaddingAndAlphabets()
    println("[edge_string_builder_capacity_reservation]")
    caseEdgeStringBuilderCapacityReservation()
    println("[string_builder_and_string_chunk_window_zip]")
    caseStringBuilderAndStringChunkWindowZip()
    println("[BuildStringPositionalAndNamedCapacity]")
    caseBuildStringPositionalAndNamedCapacity()
    println("[DeprecatedStringAndCharMembers]")
    caseDeprecatedStringAndCharMembers()
    println("[edge_string_signed_int_radix]")
    caseEdgeStringSignedIntRadix()
    println("[signed_rendering_rejects_invalid_radix]")
    caseSignedRenderingRejectsInvalidRadix()
    println("[java_util_regex_pattern_matcher]")
    caseKuu3060JavaRegexPatternMatcher()
    println("[edge_regex_split_with_limit_zero_width_and_negative_limit]")
    caseEdgeRegexSplitWithLimitZeroWidthAndNegativeLimit()
    println("[edge_regex_replace_transform_edge_cases]")
    caseEdgeRegexReplaceTransformEdgeCases()
    println("[edge_regex_kuu770_uses_kotlin_compatible_signatures]")
    caseEdgeRegexKuu770UsesKotlinCompatibleSignatures()
    println("[regex_find_all_lazy_seed]")
    caseRegexFindAllLazySeed()
    println("[edge_compiles_regex_runtime_edge_cases]")
    caseEdgeCompilesRegexRuntimeEdgeCases()
    println("[edge_regex_replacement_template_throws_for_invalid_group_references]")
    caseEdgeRegexReplacementTemplateThrowsForInvalidGroupReferences()
    println("[edge_kotlin_text_to_mutable_list_edge_cases]")
    caseEdgeKotlinTextToMutableListEdgeCases()
    println("[edge_kotlin_text_to_collection_edge_cases]")
    caseEdgeKotlinTextToCollectionEdgeCases()
    println("[edge_kotlin_text_to_sorted_set_edge_cases]")
    caseEdgeKotlinTextToSortedSetEdgeCases()
    println("[edge_kotlin_text_case_conversion_edge_cases]")
    caseEdgeKotlinTextCaseConversionEdgeCases()
    println("[edge_kotlin_text_uppercase_unicode_scalars]")
    caseEdgeKotlinTextUppercaseUnicodeScalars()
    println("[edge_kotlin_text_case_insensitive_order_edge_cases]")
    caseEdgeKotlinTextCaseInsensitiveOrderEdgeCases()
    println("[edge_kotlin_text_case_insensitive_order_is_referentially_stable]")
    caseEdgeKotlinTextCaseInsensitiveOrderIsReferentiallyStable()
    println("[edge_kotlin_text_replace_edge_cases]")
    caseEdgeKotlinTextReplaceEdgeCases()
    println("[edge_kotlin_text_remove_prefix_suffix_edge_cases]")
    caseEdgeKotlinTextRemovePrefixSuffixEdgeCases()
    println("[edge_kotlin_text_split_varargs]")
    caseEdgeKotlinTextSplitVarargs()
    println("[edge_kotlin_text_chunked_edge_cases]")
    caseEdgeKotlinTextChunkedEdgeCases()
    println("[edge_kotlin_text_chunked_sequence_transform_edge_cases]")
    caseEdgeKotlinTextChunkedSequenceTransformEdgeCases()
    println("[edge_kotlin_text_lines_edge_cases]")
    caseEdgeKotlinTextLinesEdgeCases()
    println("[string_take_if_take_unless]")
    caseStringTakeIfTakeUnless()
    println("[println_without_arguments]")
    casePrintlnWithoutArguments()
    println("[edge_string_builder_append_range_edge_cases]")
    caseEdgeStringBuilderAppendRangeEdgeCases()
    println("[edge_string_builder_delete_at_edge_cases]")
    caseEdgeStringBuilderDeleteAtEdgeCases()

    println("[string_replace_remove_ranges]")
    case_string_replace_remove_ranges()
    println("[string_replace_ignore_case]")
    case_string_replace_ignore_case()
    println("[string_replace_first_kotlin_char_folding]")
    case_string_replace_first_kotlin_char_folding()
    println("[number_coexist]")
    case_number_coexist()
    println("[number_primitive_char]")
    case_number_primitive_char()
    println("[number_generic_char]")
    case_number_generic_char()
    println("[number_subclass_default_char]")
    case_number_subclass_default_char()
    println("[number_nullable_generic]")
    case_number_nullable_generic()
    println("[string_decimal_parsing_byte]")
    case_string_decimal_parsing_byte()
    println("[string_decimal_parsing_short]")
    case_string_decimal_parsing_short()
    println("[numeric_boundary_conversion_truncation]")
    case_numeric_boundary_conversion_truncation()
    println("[numeric_boundary_char_numeric_conversions_preserve_code_unit_semantics]")
    case_numeric_boundary_char_numeric_conversions_preserve_code_unit_semantics()
    println("[numeric_boundary_float_to_int]")
    case_numeric_boundary_float_to_int()
    println("[numeric_boundary_float_double_bundled_conversions]")
    case_numeric_boundary_float_double_bundled_conversions()
    println("[numeric_boundary_int_source_backed_conversions]")
    case_numeric_boundary_int_source_backed_conversions()
    println("[numeric_boundary_byte_short_suppressed_to_char]")
    case_numeric_boundary_byte_short_suppressed_to_char()
    println("[numeric_boundary_char_arithmetic_basics]")
    case_numeric_boundary_char_arithmetic_basics()
    println("[string_decimal_parsing_long]")
    case_string_decimal_parsing_long()
    println("[string_decimal_parsing_unsigned]")
    case_string_decimal_parsing_unsigned()
    println("[string_decimal_parsing_float]")
    case_string_decimal_parsing_float()
    println("[string_decimal_parsing_boolean]")
    case_string_decimal_parsing_boolean()
    println("[string_decimal_parsing_strict_boolean]")
    case_string_decimal_parsing_strict_boolean()
    println("[string_decimal_parsing_nullable_strict_boolean]")
    case_string_decimal_parsing_nullable_strict_boolean()
    println("[string_signed_long_radix_boundaries]")
    case_string_signed_long_radix_boundaries()
    println("[string_unsigned_int_radix_boundaries]")
    case_string_unsigned_int_radix_boundaries()
    println("[string_unsigned_long_radix_boundaries]")
    case_string_unsigned_long_radix_boundaries()
    println("[string_affixes_replace]")
    case_string_affixes_replace()
    println("[string_builder_get_chars_native]")
    case_string_builder_get_chars_native()
    println("[builtin_constructor_runtime_callee_selections_execute]")
    caseBuiltinConstructorRuntimeCalleeSelectionsExecute()
    println("[string_builder_ksp311]")
    case_string_builder_ksp311()
    println("[string_char_to_hashset]")
    case_string_char_to_hashset()
    println("[char_sequence_to_hash_set_live_length]")
    caseCharSequenceToHashSetLiveLength()
    println("[KotlinTextSubSequenceEdgeCases]")
    caseKotlinTextSubSequenceEdgeCases()
    println("[KotlinTextChunkedSequenceEdgeCases]")
    caseKotlinTextChunkedSequenceEdgeCases()
    println("[KotlinTextWindowedSequenceEdgeCases]")
    caseKotlinTextWindowedSequenceEdgeCases()
    println("[KotlinTextWindowedSequenceTransformEdgeCases]")
    caseKotlinTextWindowedSequenceTransformEdgeCases()
    println("[string_chunked_windowed_transform]")
    case_string_chunked_windowed_transform()
    println("[string_collection_conversions]")
    case_string_collection_conversions()
    println("[string_delimiters_and_lines]")
    caseStringDelimitersAndLines()
    println("[string_decode_to_string]")
    case_string_decode_to_string()
    println("[match_group_index]")
    case_match_group_index()
    println("[match_group_named]")
    case_match_group_named()
    println("[match_group_size]")
    case_match_group_size()
    println("[match_group_regex_constructor]")
    case_match_group_regex_constructor()
    println("[match_group_value_range]")
    case_match_group_value_range()
    println("[string_encoding_default_indices]")
    caseKuu1766StringEncodingDefaultIndices()
    println("[string_encode_charset]")
    case_string_encode_charset()
    println("[string_encoding]")
    case_string_encoding()
    println("[string_first_last_single]")
    case_string_first_last_single()
    println("[string_firstnotnullof]")
    case_string_firstnotnullof()
    println("[string_format_byte_short_hex]")
    case_string_format_byte_short_hex()
    println("[string_format_hash_hex_datetime]")
    case_string_format_hash_hex_datetime()
    println("[string_format_locale_extension]")
    caseKuu2020StringFormatLocaleExtension()
    println("[locale_to_string_representations]")
    caseLocaleToStringRepresentations()
    println("[string_format_previous_arg]")
    case_string_format_previous_arg()
    println("[string_get_or_null]")
    case_string_get_or_null()
    println("[string_ignore_case_final_sigma]")
    case_string_ignore_case_final_sigma()
    println("[string_indexofany]")
    case_string_indexofany()
    println("[string_intern]")
    case_string_intern()
    println("[string_lastindexofany]")
    case_string_lastindexofany()
    println("[length_property_preserves_receiver_dispatch]")
    caseLengthPropertyPreservesReceiverDispatch()
    println("[runtime_produced_non_ascii_string_length]")
    caseRuntimeProducedNonAsciiStringLength()
    println("[codegen_runtime_built_string_cast_to_char_sequence]")
    caseCodegenRuntimeBuiltStringCastToCharSequence()
    println("[string_linesequence_lazy]")
    case_string_linesequence_lazy()
    println("[string_materialization]")
    case_string_materialization()
    println("[string_replace_first_char_char_sequence]")
    case_string_replace_first_char_char_sequence()
    println("[llvm_replace_first_char_remaining]")
    caseLLVMReplaceFirstCharRemaining()
    println("[string_replace_first_range]")
    case_string_replace_first_range()
    caseBigDecimalIntegerNarrowing()
    println("[string_sequence_bool]")
    case_string_sequence_bool()
    println("[string_single_predicate_early_exit]")
    case_string_single_predicate_early_exit()
    println("[string_split]")
    case_string_split()
    println("[string_substring_slice_range]")
    case_string_substring_slice_range()
    println("[trim_margin_overload_resolution]")
    caseTrimMarginOverloadResolution()
    println("[string_tobytearray]")
    case_string_tobytearray()
    println("[string_to_list_receivers]")
    case_string_to_list_receivers()
    println("[string_to_list_list_operations]")
    case_string_to_list_list_operations()
    println("[string_tobytearray_charset]")
    case_string_tobytearray_charset()
    println("[string_trimstart_trimend_predicate]")
    case_string_trimstart_trimend_predicate()
    println("[string_unicode_case_split_edges]")
    case_string_unicode_case_split_edges()
    println("[string_views_sequences]")
    case_string_views_sequences()
    println("[string_withindex]")
    case_string_withindex()
    println("[char_sequence_get_and_index_across_receivers]")
    caseCharSequenceGetAndIndexAcrossReceivers()
    println("[char_sequence_to_collection_live_destination]")
    caseCharSequenceToCollectionLiveDestination()
    println("[string_zipwithnext_transform]")
    case_string_zipwithnext_transform()
    println("[compiles_char_compare_to]")
    case_compiles_char_compare_to()
    println("[char_plus_int]")
    case_char_plus_int()
    println("[char_minus_int]")
    case_char_minus_int()
    println("[char_minus_char]")
    case_char_minus_char()
    println("[char_range_for_each_ascending]")
    case_char_range_for_each_ascending()
    println("[char_range_for_each_empty]")
    case_char_range_for_each_empty()
    println("[char_progression_for_each_descending]")
    case_char_progression_for_each_descending()
    println("[char_is_java_identifier_part_typical_values]")
    case_char_is_java_identifier_part_typical_values()
    println("[codegen_char_directionality_names]")
    caseCodegenCharDirectionalityNames()
    println("[codegen_char_directionality_arabic]")
    caseCodegenCharDirectionalityArabic()
    println("[char_is_java_identifier_part_digit_allowed_but_start_forbids]")
    case_char_is_java_identifier_part_digit_allowed_but_start_forbids()
    println("[char_java_identifier_part_unicode_matrix]")
    case_char_java_identifier_part_unicode_matrix()
    println("[char_java_identifier_start_unicode_matrix]")
    case_char_java_identifier_start_unicode_matrix()
    println("[for_loop_char_range_explicit_char_type]")
    case_for_loop_char_range_explicit_char_type()
    println("[char_predicate_helpers_match_expected_output]")
    case_char_predicate_helpers_match_expected_output()
    println("[char_is_identifier_ignorable_matches_expected_output]")
    case_char_is_identifier_ignorable_matches_expected_output()
    println("[char_is_surrogate_matches_expected_output]")
    case_char_is_surrogate_matches_expected_output()
    println("[char_is_title_case_matches_expected_output]")
    case_char_is_title_case_matches_expected_output()
    println("[char_case_conversion_helpers_handle_unicode_mappings]")
    case_char_case_conversion_helpers_handle_unicode_mappings()
    println("[string_get_by_index]")
    case_string_get_by_index()
    println("[string_index_exception_and_erased_types]")
    caseStringIndexExceptionAndErasedTypes()
    println("[string_map_indexed_not_null_mixed_char_and_int]")
    caseStringMapIndexedNotNullMixedCharAndInt()
    println("[for_loop_string_iteration_member_call]")
    case_for_loop_string_iteration_member_call()
    println("[for_loop_string_iteration_explicit_char_type]")
    case_for_loop_string_iteration_explicit_char_type()
    println("[for_loop_until_range_indexed_string_char_member_call]")
    case_for_loop_until_range_indexed_string_char_member_call()
    println("[for_loop_until_range_explicit_int_type]")
    case_for_loop_until_range_explicit_int_type()
    println("[string_capitalize_titlecases_first_char]")
    case_string_capitalize_titlecases_first_char()
    println("[string_capitalize_uses_digraph_titlecase]")
    case_string_capitalize_uses_digraph_titlecase()
    println("[string_capitalize_preserves_non_lowercase_first_char]")
    case_string_capitalize_preserves_non_lowercase_first_char()
    println("[string_capitalize_preserves_uppercase_expansions]")
    case_string_capitalize_preserves_uppercase_expansions()
    println("[string_capitalize_handles_edge_cases]")
    case_string_capitalize_handles_edge_cases()
    println("[string_pure_kotlin_encoding_and_string_builder_operations]")
    case_string_pure_kotlin_encoding_and_string_builder_operations()
    caseStringBuilderEditingOperations()
    caseStringBuilderRuntimeInterfaces()
    caseStringBuilderSurrogatesAndBounds()
    println("[string_index_of_last_uses_runtime_helper]")
    case_string_index_of_last_uses_runtime_helper()
    println("[string_remove_prefix_suffix_surrounding]")
    case_string_remove_prefix_suffix_surrounding()
    println("[string_replace_overloads]")
    case_string_replace_overloads()
    println("[string_slice_empty_range]")
    case_string_slice_empty_range()
    println("[string_literal_preserves_isolated_surrogate_escapes_as_utf16_code_units]")
    case_string_literal_preserves_isolated_surrogate_escapes_as_utf16_code_units()
    println("[common_edge_subsequence_dispatch]")
    caseCommonEdgeSubSequenceDispatch()
    println("[negative_zero_double_member_render]")
    case_negative_zero_double_member_render()
    println("[negative_zero_float_member_render]")
    case_negative_zero_float_member_render()
    caseKuu1259NumericUnaryMemberCalls()
    caseKuu1277NarrowRotations()
    println("[tagged_any_sentinel_equality]")
    case_tagged_any_sentinel_equality()
    println("[negative_zero_return_value]")
    case_negative_zero_return_value()
    println("[bundled_math_abs_sign_min_max]")
    caseMathAbsSignMinMaxExecuteThroughBundledKotlin()
    println("[bundled_math_transcendentals]")
    caseMathTranscendentalFunctionsExecuteThroughBundledKotlin()
    println("[bundled_float_predicates]")
    caseFloatingPointPredicatesExecuteThroughBundledKotlin()
    println("[bundled_float_bit_conversions]")
    caseFloatingPointBitConversionsExecuteThroughBundledKotlin()
    println("[single_byte_charset_controls]")
    caseSingleByteCharsetControls()
}

private fun printConcrete(decimal: java.math.BigDecimal) {
    println(decimal.toInt())
    println(decimal.toShort())
    println(decimal.toByte())
}

private fun printErased(value: Number) {
    println(value.toInt())
    println(value.toShort())
    println(value.toByte())
}

private fun caseBigDecimalIntegerNarrowing() {
    println("[bigdecimal_narrowing]")
    for (text in listOf(
        "127.999", "128.25", "-128.25", "-129.999",
        "32767.99", "32768.01", "-32768.01", "-32769.99",
        "2147483647.5", "2147483648.5", "-2147483648.5", "-2147483649.5",
        "18446744073709551745.999", "-18446744073709551745.999",
        "1.23E+19", "-9.876E+123", "4.56E-18", "-0.01"
    )) {
        println(text)
        val decimal = java.math.BigDecimal(text)
        printConcrete(decimal)
        printErased(decimal)
    }
}

private fun caseStringBuilderEditingOperations() {
    println("[string_builder_editing_operations]")
    val sb = StringBuilder("hello")
    sb.append(' ').append(42).append(true).append(null as String?)
    println(sb)
    println(sb.indexOf("l"))
    println(sb.indexOf("l", 3))
    println(sb.lastIndexOf("l"))
    println(sb.lastIndexOf("l", 2))
    println(sb.indexOf(""))
    println(sb.lastIndexOf(""))
    println(sb.indexOf("zz"))
    println(sb.substring(1, 4))
    println(sb.substring(6))
    sb.insert(0, "[").insert(sb.length, ']').insert(1, 99).insert(1, null as String?)
    println(sb)
    sb.setLength(5)
    println(sb)
    sb.setLength(7)
    println(sb.toString().map { it.code })
    println(StringBuilder("hello").delete(1, 3))
    println(StringBuilder("hello").delete(3, 99))
    println(StringBuilder("hello").deleteCharAt(0))
    println(StringBuilder("hello").replace(1, 3, "EEEE"))
    println(StringBuilder("hello").replace(1, 4, ""))
    val s = StringBuilder("hello")
    s[0] = 'J'
    s.setCharAt(4, 'y')
    println(s)
    println(StringBuilder("0123").insert(2, charArrayOf('a', 'b')))
    println(StringBuilder("0123").insertRange(1, charArrayOf('a', 'b', 'c'), 1, 3))
    println(StringBuilder("0123").insertRange(4, "wxyz", 2, 4))
    println(StringBuilder().append(charArrayOf('p', 'q', 'r')).append(charArrayOf('s', 't', 'u'), 1, 2))
    val chars = CharArray(6) { '.' }
    StringBuilder("wxyz").toCharArray(chars, 1, 1, 3)
    println(chars.concatToString())
    println(chars.concatToString(startIndex = 1))
    println(chars.concatToString(endIndex = 3))
    println(chars.concatToString(endIndex = 4, startIndex = 1))
    println(charArrayOf().concatToString(endIndex = 0))
    try { chars.concatToString(startIndex = -1) } catch (e: IndexOutOfBoundsException) { println("bad start") }
    try { chars.concatToString(endIndex = 7) } catch (e: IndexOutOfBoundsException) { println("bad end") }
    val self = StringBuilder("ab")
    self.append(self)
    println(self)
}

data class Holder(val name: String, val sb: StringBuilder)

fun describe(cs: CharSequence): String = "len=${cs.length} first=${cs[0]} sub=${cs.subSequence(1, 3)}"

fun appendVia(a: Appendable) {
    a.append("x")
    a.append('y')
    a.append("abcdef", 1, 3)
}

private fun caseCharSequenceToCollectionLiveDestination() {
    for (mode in listOf("grow-get", "shrink-get", "grow-add", "shrink-add", "reject-add", "throw-second", "utf16")) {
        val trace = mutableListOf<String>()
        val receiver = object : CharSequence {
            var text = if (mode == "utf16") "a\uD83D\uDE00" else if (mode.startsWith("shrink")) "abcd" else "ab"
            override val length: Int
                get() { trace.add("length"); return text.length }
            override fun get(index: Int): Char {
                trace.add("get:$index")
                val value = text[index]
                if (index == 0 && mode == "grow-get") text = "abcd"
                if (index == 0 && mode == "shrink-get") text = "a"
                return value
            }
            override fun subSequence(startIndex: Int, endIndex: Int): CharSequence =
                error("unexpected slice")
            override fun toString(): String = error("unexpected render")
        }
        val backing = mutableListOf('!')
        var addCount = 0
        val destination: MutableCollection<Char> = object : MutableCollection<Char> by backing {
            override fun add(element: Char): Boolean {
                trace.add("add:${element.code}")
                addCount++
                if (addCount == 1 && mode == "grow-add") receiver.text = "abcd"
                if (addCount == 1 && mode == "shrink-add") receiver.text = "a"
                if (addCount == 2 && mode == "throw-second") error("destination failed")
                if (mode == "reject-add") return false
                return backing.add(element)
            }
        }
        try {
            val result = receiver.toCollection(destination)
            println(result === destination)
        } catch (failure: IllegalStateException) {
            println(failure.message)
        }
        println(backing.map { it.code })
        println(trace)
    }
}

private fun caseCharSequenceGetAndIndexAcrossReceivers() {
    val stringValue: CharSequence = "abc"
    val builderValue: CharSequence = StringBuilder("xyz")
    println(stringValue.get(1))
    println(stringValue[2])
    println(builderValue.get(1))
    println(builderValue[2])
}

private fun caseStringBuilderRuntimeInterfaces() {
    println("[string_builder_runtime_interfaces]")
    val sb = StringBuilder("hi")
    appendVia(sb)
    println(sb)
    println("<$sb>")
    println(describe(sb))
    println(sb is CharSequence)
    println((sb as Any) is Appendable)
    println(StringBuilder("abc").compareTo(StringBuilder("abd")))
    println(StringBuilder("abc") < StringBuilder("abcd"))
    println(Holder("n", StringBuilder("v")))
    println(listOf(StringBuilder("a"), StringBuilder("b")))
    println("abc".contentEquals(StringBuilder("abc")))
    println("xabcx".contains(StringBuilder("abc")))
    println(buildString { append("bs"); append(1); appendLine(); append("end") })
    println(buildString(4) { repeat(10) { append(it) } })
    println(String(charArrayOf('c', 'h')))
    val sw = StringWriter()
    sw.write("sw1")
    sw.append('!')
    println(sw.toString())
    println(sw.getBuffer())
}

private fun caseStringBuilderSurrogatesAndBounds() {
    println("[string_builder_surrogates_and_bounds]")
    val surr = StringBuilder()
    surr.appendCodePoint(0x1F600)
    surr.append('\uD800')
    println(surr.length)
    println(surr.toString().map { it.code })
    println(surr.reverse().toString().map { it.code })
    println(surr.substring(1).map { it.code })
    try { StringBuilder("ab")[5] } catch (e: IndexOutOfBoundsException) { println("get ${e.message}") }
    try { StringBuilder("ab").insert(5, "x") } catch (e: IndexOutOfBoundsException) { println("ins ${e.message}") }
    try { StringBuilder("ab").substring(1, 5) } catch (e: IndexOutOfBoundsException) { println("sub ${e.message}") }
    try { StringBuilder("ab").setLength(-1) } catch (e: IndexOutOfBoundsException) { println("len ${e.message}") }
    try { StringBuilder("ab").toCharArray(CharArray(1), 0, 0, 2) } catch (e: IndexOutOfBoundsException) { println("tca ${e.message}") }
}

private fun caseStringIndexExceptionAndErasedTypes() {
    println(try { "abc"[5] } catch (e: StringIndexOutOfBoundsException) { "SIOOBE" })
    println(StringIndexOutOfBoundsException("x"))
    val e = try { "abc"[5]; null } catch (x: IndexOutOfBoundsException) { x }
    println(e is StringIndexOutOfBoundsException)

    val erased: Any = StringIndexOutOfBoundsException("typed")
    println(erased is StringIndexOutOfBoundsException)
    println(erased is IndexOutOfBoundsException)
    println(erased is ArrayIndexOutOfBoundsException)
    val sibling: Any = ArrayIndexOutOfBoundsException("array")
    println(sibling is StringIndexOutOfBoundsException)

    try {
        throw StringIndexOutOfBoundsException("thrown")
    } catch (e: StringIndexOutOfBoundsException) {
        println(e.message)
    }
}

// Preserve each branch's primitive type in an erased transform result.
private fun caseStringMapIndexedNotNullMixedCharAndInt() {
    val digits = mapOf("six" to 6)
    val inferred = "7s".mapIndexedNotNull { _, c ->
        if (c.isDigit()) c else listOf("six").firstNotNullOfOrNull { digits[it] }
    }
    println(inferred.joinToString())
    val explicit: List<Any> = "7s".mapIndexedNotNull { _, c ->
        if (c.isDigit()) c else listOf("six").firstNotNullOfOrNull { digits[it] }
    }
    println(explicit.joinToString())
    println(inferred[0] is Char)
    println(inferred[1] is Int)
    println(explicit[0] is Char)
    println(explicit[1] is Int)
    println("7sx".mapIndexedNotNull { _, c -> if (c.isDigit()) c else digits[c.toString()] }.joinToString())
    println("7s".mapIndexedNotNull { _, c -> if (c.isDigit()) null else digits["six"] }.joinToString())
    println("7s".mapIndexedNotNull { _, c -> if (c.isDigit()) c else null }.joinToString())
}


private fun caseLLVMReplaceFirstCharRemaining() {
    println("ßeta".replaceFirstChar { it.uppercase() })
    val titlecase: (Char) -> String = Char::titlecase
    println("ßeta".replaceFirstChar(titlecase))
    class RenderOnlyText(private val text: String, private val fail: Boolean) : CharSequence {
        val events = mutableListOf<String>()
        override val length: Int
            get() { events.add("length"); return 1 }
        override fun get(index: Int): Char {
            events.add("get:$index")
            return '!'
        }
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = error("unused")
        override fun toString(): String {
            events.add("render")
            if (fail) error("render-failure")
            return text
        }
    }
    for (input in listOf("", "ab", "a\u0000\uD83D\uDF1F")) {
        for (fails in listOf(false, true)) {
            val result = RenderOnlyText("R\u0000", fails)
            val callback: (Char) -> CharSequence = { ch -> result.events.add("callback:${ch.code}"); result }
            try {
                println(input.replaceFirstChar(callback).map { it.code })
            } catch (error: IllegalStateException) { println(error.message) }
            println(result.events)
        }
    }
    val replacement: CharSequence = "ZZ"
    println("hello".replaceFirstChar { replacement })
    val stringReplacement = "SS"
    println("hello".replaceFirstChar { stringReplacement })
    println("hello".replaceFirstChar { "" })
    var calls = 0
    println("".replaceFirstChar { calls++; it.uppercase() })
    println("".replaceFirstChar { calls++; it.uppercaseChar() })
    println(calls)
    try {
        "hello".replaceFirstChar {
            if (it == 'h') throw IllegalArgumentException("transform")
            it.uppercase()
        }
    } catch (e: IllegalArgumentException) {
        println(e.message)
    }
}
