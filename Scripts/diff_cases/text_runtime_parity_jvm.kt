// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve JVM class output and both official/self-hosted runtime pairings.
// DIFF_JVM_RUNTIME_PARITY: class

import kotlin.coroutines.*
import java.io.File

import java.util.Locale
import kotlin.reflect.KFunction

private fun <T> checkTextRuntime(actual: T, expected: String) {
    val rendered = actual.toString()
    check(rendered == expected) { "Expected [$expected], got [$rendered]" }
    println(rendered)
}

private class SingleObserved(val value: String): CharSequence {
    var lengths = 0
    var reads = 0
    override val length: Int get() { lengths++; return value.length }
    override fun get(index: Int): Char { reads++; return value[index] }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = this
    override fun toString(): String = "not-content"
}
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

private fun caseCharSequenceSingle() {
    sharedQuantifierProbe()
    val empty: CharSequence = ""
    try { println(empty.single()) } catch (e: NoSuchElementException) { println(e.message) }
    println(empty.singleOrNull())
    val multi: CharSequence = "ab"
    try { println(multi.single()) } catch (e: IllegalArgumentException) { println(e.message) }
    println(multi.singleOrNull())
    val one: CharSequence = "q"; println(one.single()); println(one.singleOrNull())
    val source = StringBuilder("x"); println(source.single()); source.append('y'); println(source.singleOrNull())
    val a = SingleObserved("a"); println(a.single()); println("${a.lengths}:${a.reads}")
    val b = SingleObserved("ab"); println(b.singleOrNull()); println("${b.lengths}:${b.reads}")
    val c = SingleObserved(""); try { c.single() } catch (e: NoSuchElementException) { println(e.message) }; println("${c.lengths}:${c.reads}")
    println(multi.single { it == 'b' }); println(multi.singleOrNull { true })
}

private fun caseCharSequenceReversal() {
    val original = StringBuilder("A🌙界")
    val sequence: CharSequence = original
    val reverseString = String::reversed
    val boundString = "A🌙界"::reversed
    checkTextRuntime(reverseString("A🌙界"), "界🌙A")
    checkTextRuntime(boundString(), "界🌙A")
    val reverse = CharSequence::reversed
    val result = reverse(sequence)
    checkTextRuntime(result, "界🌙A")
    checkTextRuntime(result is StringBuilder, "true")
    if (result is StringBuilder) {
        result.append('!')
        checkTextRuntime(result, "界🌙A!")
    }
    checkTextRuntime(original, "A🌙界")
}

private val resultsKuu4734TextCallableReferencesRunOnOwnAndOfficialRuntimes = mutableListOf<String>()
private fun observeKuu4734TextCallableReferencesRunOnOwnAndOfficialRuntimes(value: Any?) {
    val text = value.toString()
    resultsKuu4734TextCallableReferencesRunOnOwnAndOfficialRuntimes.add(text)
    println(text)
}

fun applyTextReferenceAsUnit(f: (String) -> Unit) { f("x") }

private class ValueObserved(val value: String): CharSequence {
    var lengths = 0
    var reads = 0
    override val length: Int get() { lengths++; return value.length }
    override fun get(index: Int): Char { reads++; return value[index] }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = this
    override fun toString(): String = "not-content"
}
private fun valuesEscape(src: CharSequence): Int {
    src.maxOfWith(Comparator<Int> { a, b -> a - b }) { if (it == 'b') return 42 else it.code }
    return -1
}
private fun caseCharSequenceComparatorValues() {
    val cmp = Comparator<Int> { a, b -> a - b }
    val empty: CharSequence = ""
    try { println(empty.minOfWith<Int>(cmp) { error("empty") }) } catch (e: NoSuchElementException) { println(e.message) }
    try { println(empty.maxOfWith<Int>(cmp) { error("empty") }) } catch (e: NoSuchElementException) { println(e.message) }
    println(empty.minOfWithOrNull<Int>(cmp) { error("empty") }); println(empty.maxOfWithOrNull<Int>(cmp) { error("empty") })
    val one: CharSequence = "q"; var calls = 0; println(one.minOfWith(cmp) { calls++; it.code }); println(calls)
    val text: CharSequence = "zabbA"; println(text.maxOfWith(cmp) { -it.code }); println(text.minOfWith(cmp) { -it.code })
    val equal = Comparator<String> { _, _ -> 0 }; println(text.minOfWithOrNull(equal) { it.toString() }); println(text.maxOfWithOrNull(equal) { it.toString() })
    val o = ValueObserved("cbba"); println(o.minOfWith(comparator = cmp, selector = { it.code })); println("${o.lengths}:${o.reads}")
    val p = ValueObserved("cbba"); println(p.maxOfWithOrNull(cmp) { it.code }); println("${p.lengths}:${p.reads}")
    val b = StringBuilder("cbd"); println(b.minOfWith(cmp) { if (it == 'b') b.append('a'); it.code }); println(b)
    val nulls = Comparator<String?> { a, b -> if (a == b) 0 else if (a == null) -1 else if (b == null) 1 else a.compareTo(b) }
    println(text.minOfWith(nulls) { if (it == 'b') null else it.toString() })
    println(text.maxOfWithOrNull(nulls) { if (it == 'b') null else it.toString() })
    println(valuesEscape("ab")); println(valuesEscape("ac"))
}

private fun caseKuu4734TextCallableReferencesRunOnOwnAndOfficialRuntimes() {
    val f = String::trimIndent
    observeKuu4734TextCallableReferencesRunOnOwnAndOfficialRuntimes(listOf("  a", "  b").map(f))
    observeKuu4734TextCallableReferencesRunOnOwnAndOfficialRuntimes(listOf("a", "b").map(String::uppercase))
    observeKuu4734TextCallableReferencesRunOnOwnAndOfficialRuntimes(listOf(" a ", " b ").map(String::trim))
    observeKuu4734TextCallableReferencesRunOnOwnAndOfficialRuntimes(listOf("abc").map(String::reversed))
    observeKuu4734TextCallableReferencesRunOnOwnAndOfficialRuntimes(listOf("", "a").map(String::isEmpty))
    observeKuu4734TextCallableReferencesRunOnOwnAndOfficialRuntimes(listOf(" ", "a").map(String::isNotBlank))
    observeKuu4734TextCallableReferencesRunOnOwnAndOfficialRuntimes(listOf("a\nb").map(String::lines))
    observeKuu4734TextCallableReferencesRunOnOwnAndOfficialRuntimes(listOf("1a").map(String::toIntOrNull))
    observeKuu4734TextCallableReferencesRunOnOwnAndOfficialRuntimes(listOf("a").map(String::encodeToByteArray).map { it.size })
    val encodeAll: (String, Int, Int, Boolean) -> ByteArray = String::encodeToByteArray
    observeKuu4734TextCallableReferencesRunOnOwnAndOfficialRuntimes(encodeAll("abc", 1, 3, false).toList())
    val encodeFrom: (String, Int) -> ByteArray = String::encodeToByteArray
    observeKuu4734TextCallableReferencesRunOnOwnAndOfficialRuntimes(encodeFrom("abc", 1).toList())
    val take: (String, Int) -> String = String::take
    observeKuu4734TextCallableReferencesRunOnOwnAndOfficialRuntimes(take("hello", 2))
    val bound = "hello"::take
    observeKuu4734TextCallableReferencesRunOnOwnAndOfficialRuntimes(bound(3))
    val upper: () -> String = "abc"::uppercase
    observeKuu4734TextCallableReferencesRunOnOwnAndOfficialRuntimes(upper())
    val trimChars: (String, CharArray) -> String = String::trim
    observeKuu4734TextCallableReferencesRunOnOwnAndOfficialRuntimes(trimChars("xxaxx", charArrayOf('x')))
    observeKuu4734TextCallableReferencesRunOnOwnAndOfficialRuntimes(listOf("  |x").map(String::trimMargin))
    observeKuu4734TextCallableReferencesRunOnOwnAndOfficialRuntimes(listOf("x").map(String::prependIndent))
    observeKuu4734TextCallableReferencesRunOnOwnAndOfficialRuntimes(listOf("  |x").map(String::replaceIndentByMargin))
    observeKuu4734TextCallableReferencesRunOnOwnAndOfficialRuntimes(listOf("12").map(String::toInt))
    val pad: (String, Int) -> String = String::padStart
    observeKuu4734TextCallableReferencesRunOnOwnAndOfficialRuntimes(pad("7", 3))
    val before: (String, String) -> String = String::substringBefore
    observeKuu4734TextCallableReferencesRunOnOwnAndOfficialRuntimes(before("a.b", ".") + "|" + before("ab", "."))
    applyTextReferenceAsUnit(String::trimIndent)
    observeKuu4734TextCallableReferencesRunOnOwnAndOfficialRuntimes(String::trimIndent == String::trimIndent)
}

private val resultsStringExtensionFormatDoesNotCaptureUserDeclaration = mutableListOf<String>()
private fun observeStringExtensionFormatDoesNotCaptureUserDeclaration(value: Any?) {
    val text = value.toString()
    resultsStringExtensionFormatDoesNotCaptureUserDeclaration.add(text)
    println(text)
}

fun String.format(vararg args: Any?): String = "local:" + this + ":" + args.size
private class SelectedObserved(val value: String): CharSequence {
    var lengths = 0
    var reads = 0
    override val length: Int get() { lengths++; return value.length }
    override fun get(index: Int): Char { reads++; return value[index] }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = this
    override fun toString(): String = "not-content"
}
private fun caseCharSequenceSelectedExtrema() {
    val empty: CharSequence = ""; println(empty.minOfOrNull<Int> { error("empty") }); println(empty.maxOfOrNull<Int> { error("empty") })
    try { empty.minOf<Int> { error("empty") } } catch (e: NoSuchElementException) { println(e.message) }
    try { empty.maxOf<Int> { error("empty") } } catch (e: NoSuchElementException) { println(e.message) }
    val text: CharSequence = "abc"; println(text.minOf { it.code }); println(text.maxOf { it.code })
    println(text.minOfOrNull { it.toString() }); println(text.maxOfOrNull { it.toString() })
    println(text.minOf { if (it == 'b') Double.NaN else it.code.toDouble() })
    println(text.maxOf { if (it == 'b') Double.NaN else it.code.toDouble() })
    println(text.minOfOrNull { if (it == 'b') Float.NaN else it.code.toFloat() })
    println(text.maxOfOrNull { if (it == 'b') Float.NaN else it.code.toFloat() })
    println(text.minOf { it.code.toFloat() }); println(text.maxOf { it.code.toFloat() })
    println(text.minOfOrNull { it.code.toDouble() }); println(text.maxOfOrNull { it.code.toDouble() })
    val zero: CharSequence = "ab"
    println(1.0 / zero.minOf { if (it == 'a') 0.0 else -0.0 })
    println(1.0 / zero.maxOf { if (it == 'a') -0.0 else 0.0 })
    println(1f / zero.minOfOrNull { if (it == 'a') 0f else -0f }!!)
    println(1f / zero.maxOfOrNull { if (it == 'a') -0f else 0f }!!)
    val o = SelectedObserved("cbba"); println(o.minOf { it.code }); println("${o.lengths}:${o.reads}")
    val b = StringBuilder("cbd"); println(b.minOf { if (it == 'b') b.append('a'); it.code }); println(b)
}

private fun caseStringExtensionFormatDoesNotCaptureUserDeclaration() { observeStringExtensionFormatDoesNotCaptureUserDeclaration("value".format(1, 2)) }

private fun caseStringBuilderAndBufferConstructorSnapshots() {
    val builder = StringBuilder("ab")
    val fromBuilder = String(stringBuilder = builder)
    builder.append("c")
    println(fromBuilder)
    println(builder.toString())

    val buffer = java.lang.StringBuffer("de")
    val fromBuffer = String(stringBuffer = buffer)
    buffer.append("f")
    println(fromBuffer)
    println(buffer.toString())
}

private fun caseRangedTextEncoding() {
    checkTextRuntime("abc".encodeToByteArray(1, 3, false).toList(), "[98, 99]")
    checkTextRuntime("abc".encodeToByteArray(1).toList(), "[98, 99]")
    checkTextRuntime("a\uD800b".encodeToByteArray(0, 3, false).toList(), "[97, 63, 98]")
    checkTextRuntime("\uD83D\uDE00".encodeToByteArray(0, 2, true).size, "4")
    try {
        "a\uD800b".encodeToByteArray(0, 3, true)
        error("Expected failure for malformed surrogate")
    } catch (e: Exception) {
        checkTextRuntime(e::class.simpleName + ": " + e.message, "MalformedInputException: Input length = 1")
    }
    try {
        "abc".encodeToByteArray(2, 1)
        error("Expected failure for reversed range")
    } catch (e: Exception) {
        checkTextRuntime(e::class.simpleName + ": " + e.message, "IllegalArgumentException: startIndex: 2 > endIndex: 1")
    }
    try {
        "abc".encodeToByteArray(0, 4)
        error("Expected failure for range beyond string length")
    } catch (e: Exception) {
        checkTextRuntime(e::class.simpleName + ": " + e.message, "IndexOutOfBoundsException: startIndex: 0, endIndex: 4, size: 3")
    }
}

private class FoldObserved(val value: String): CharSequence {
    var lengths = 0
    var reads = 0
    override val length: Int get() { lengths++; return value.length }
    override fun get(index: Int): Char { reads++; return value[index] }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = this
    override fun toString(): String = "not-content"
}
private fun foldEscape(src: CharSequence): Int {
    src.scan("") { a, b -> if (b == 'b') return 42 else a + b }
    return -1
}
private fun caseCharSequenceRunningFold() {
    val empty: CharSequence = ""
    println(empty.runningFold("z") { a, b -> error("empty") })
    println(empty.runningFoldIndexed<String?>(null) { i, a, b -> error("empty") })
    val text: CharSequence = "abcd"
    println(text.runningFold("") { a, b -> a + b })
    println(text.runningFoldIndexed(0) { i, a, b -> a + i })
    println(text.scan<String?>(null) { a, b -> if (b == 'b') null else "$a$b" })
    println(text.scanIndexed("") { i, a, b -> "$a$i$b" })
    val o = FoldObserved("abcd")
    println(o.runningFold("") { a, b -> a + b }); println("${o.lengths}:${o.reads}")
    val p = FoldObserved("abcd")
    println(p.runningFoldIndexed("") { i, a, b -> a + b }); println("${p.lengths}:${p.reads}")
    val b = StringBuilder("abc")
    println(b.runningFold("") { a, c -> if (c == 'b') b.append('z'); a + c }); println(b)
    val c = StringBuilder("abc")
    println(c.runningFoldIndexed("") { i, a, ch -> if (ch == 'b') c.append('z'); a + ch }); println(c)
    println(foldEscape("ab")); println(foldEscape("ac"))
}

private fun caseNullableAndInlineTextReferences() {
    val missing: String? = null
    val fromNull: (CharSequence?) -> Boolean = missing::contentEquals
    checkTextRuntime(fromNull(null), "true")
    checkTextRuntime(fromNull("a"), "false")
    val fromText: (CharSequence?) -> Boolean = "ab"::contentEquals
    checkTextRuntime(fromText(null), "false")
    checkTextRuntime(fromText("ab"), "true")
    checkTextRuntime("abc".replaceFirstChar { 'X' }, "Xbc")
    checkTextRuntime("abc".replaceFirstChar { "<" + it + ">" }, "<a>bc")
    checkTextRuntime("".replaceFirstChar { 'X' }, "")
    val withChar: (String, (Char) -> Char) -> String = String::replaceFirstChar
    checkTextRuntime(withChar("abc") { it + 1 }, "bbc")
    val withText: (String, (Char) -> CharSequence) -> String = String::replaceFirstChar
    checkTextRuntime(withText("abc") { "[$it]" }, "[a]bc")
}

class Odd : CharSequence {
    override val length: Int get() = 1
    override fun get(index: Int): Char = 'c'
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = "c"
    override fun toString(): String = "T"
}

private class IndexedObserved(val source: StringBuilder): CharSequence {
    var lengths = 0
    var reads = 0
    override val length: Int get() { lengths++; return source.length }
    override fun get(index: Int): Char { reads++; if (index == 1) throw IllegalStateException("skip"); return source[index] }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = this
}
private fun caseCharSequenceWithIndex() {
    val empty: CharSequence = ""; val ei = empty.withIndex().iterator(); println(ei.hasNext())
    try { ei.next() } catch (e: IndexOutOfBoundsException) { println("exhausted") }
    val text: CharSequence = "😀Z"; println(text.withIndex().map { it.index to it.value.code })
    val b = StringBuilder("ab"); val seq = b.withIndex(); b.append('c')
    val i = seq.iterator(); println(i.next()); b.append('d'); println(i.next()); println(i.next()); println(i.next()); println(i.hasNext())
    try { i.next() } catch (e: IndexOutOfBoundsException) { println("exhausted") }
    b.append('e'); b.append('f'); println(i.next()); println(seq.toList())
    val o = IndexedObserved(StringBuilder("abc")); val indexed = o.withIndex(); println("${o.lengths}:${o.reads}")
    val iter = indexed.iterator(); println("${o.lengths}:${o.reads}"); println(iter.next())
    try { iter.next() } catch (e: IllegalStateException) { println(e.message) }
    println(iter.next()); println("${o.lengths}:${o.reads}")
}

private fun caseReplaceFirstCharNamesAndText() {
    val withChar: (String, (Char) -> Char) -> String = String::replaceFirstChar
    val withText: (String, (Char) -> CharSequence) -> String = String::replaceFirstChar
    checkTextRuntime("abc".replaceFirstChar { Odd() }, "Tbc")
    checkTextRuntime(withText("abc") { Odd() }, "Tbc")
    checkTextRuntime((withChar as KFunction<*>).name, "replaceFirstChar")
    checkTextRuntime((withText as KFunction<*>).name, "replaceFirstChar")
    var callbacks = 0
    val bound: ((Char) -> CharSequence) -> String = "abc"::replaceFirstChar
    checkTextRuntime(bound { callbacks++; "[$it]" }, "[a]bc")
    checkTextRuntime("".replaceFirstChar { callbacks++; Odd() }, "")
    checkTextRuntime(callbacks, "1")
    checkTextRuntime("😀z".replaceFirstChar { 'X' }[1].code, "56832")
}

private val outputOwnStdlibCharCompanionSurrogateConstants = StringBuilder()

private fun observeOwnStdlibCharCompanionSurrogateConstants(value: Any?) {
    val text = value.toString()
    outputOwnStdlibCharCompanionSurrogateConstants.append(text).append('\n')
    println(text)
}

private class SumObserved(val source: StringBuilder): CharSequence {
    var lengths = 0
    var reads = 0
    override val length: Int get() { lengths++; return source.length }
    override fun get(index: Int): Char { reads++; return source[index] }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = this
}
private fun sumEscape(src: CharSequence): Int {
    src.sumOf { if (it == 'b') return 42 else it.code }
    return -1
}
private fun caseCharSequenceSumOf() {
    val empty: CharSequence = ""
    val a: (Char) -> Int = { error("empty") }; val b: (Char) -> Long = { error("empty") }
    val c: (Char) -> Double = { error("empty") }; val d: (Char) -> UInt = { error("empty") }; val e: (Char) -> ULong = { error("empty") }
    println(empty.sumOf(a)); println(empty.sumOf(b)); println(empty.sumOf(c)); println(empty.sumOf(d)); println(empty.sumOf(e))
    val text: CharSequence = "abc"
    println(text.sumOf { it.code }); println(text.sumOf { it.code.toLong() }); println(text.sumOf { it.code.toDouble()/2 })
    println(text.sumOf { if (it == 'a') 1u else 2u }); println(text.sumOf { if (it == 'a') 1uL else 2uL })
    println(text.sumOf { _: Char -> Int.MAX_VALUE }); println(text.sumOf { _: Char -> 4294967295u }); println(text.sumOf { _: Char -> 18446744073709551615uL })
    println(text.sumOf { if (it == 'b') Double.NaN else 1.0 })
    val o = SumObserved(StringBuilder("abc")); println(o.sumOf { if (it == 'b') o.source.append('z'); it.code }); println("${o.lengths}:${o.reads}")
    println(sumEscape("ab")); println(sumEscape("ac"))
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

private fun caseOwnStdlibCharCompanionSurrogateConstants() {
    sharedSurrogatePairProbe()
    observeOwnStdlibCharCompanionSurrogateConstants(Char.MAX_HIGH_SURROGATE.code)
    observeOwnStdlibCharCompanionSurrogateConstants(Char.MAX_LOW_SURROGATE.code)
    observeOwnStdlibCharCompanionSurrogateConstants(Char.MAX_SURROGATE.code)
    observeOwnStdlibCharCompanionSurrogateConstants(Char.MAX_VALUE.code)
    observeOwnStdlibCharCompanionSurrogateConstants(Char.MIN_HIGH_SURROGATE.code)
    observeOwnStdlibCharCompanionSurrogateConstants(Char.MIN_LOW_SURROGATE.code)
    observeOwnStdlibCharCompanionSurrogateConstants(Char.MIN_SURROGATE.code)
    observeOwnStdlibCharCompanionSurrogateConstants(Char.MIN_VALUE.code)
    observeOwnStdlibCharCompanionSurrogateConstants(Char.SIZE_BITS)
    observeOwnStdlibCharCompanionSurrogateConstants(Char.SIZE_BYTES)
    val high: Char = Char.Companion.MIN_HIGH_SURROGATE
    observeOwnStdlibCharCompanionSurrogateConstants(high == Char.MIN_SURROGATE)
}

private val outputExplicitCharStringPlusConcatenatesAndPreservesScalarControls = StringBuilder()

private fun observeExplicitCharStringPlusConcatenatesAndPreservesScalarControls(value: Any?) {
    val text = value.toString()
    outputExplicitCharStringPlusConcatenatesAndPreservesScalarControls.append(text).append('\n')
    println(text)
}

private fun observeExplicitCharStringPlusConcatenatesAndPreservesScalarControlsFragment(value: Any?) {
    val text = value.toString()
    outputExplicitCharStringPlusConcatenatesAndPreservesScalarControls.append(text)
    print(text)
}

fun characterConcatLeft(): Char { observeExplicitCharStringPlusConcatenatesAndPreservesScalarControlsFragment("L"); return 'a' }
fun characterConcatRight(): String { observeExplicitCharStringPlusConcatenatesAndPreservesScalarControlsFragment("R"); return "bc" }
private fun caseExplicitCharStringPlusConcatenatesAndPreservesScalarControls() {
    observeExplicitCharStringPlusConcatenatesAndPreservesScalarControls('a'.plus("bc")); observeExplicitCharStringPlusConcatenatesAndPreservesScalarControls('a' + "bc")
    observeExplicitCharStringPlusConcatenatesAndPreservesScalarControls("a".plus("bc")); observeExplicitCharStringPlusConcatenatesAndPreservesScalarControls(characterConcatLeft().plus(characterConcatRight()))
    val present: Char? = 'a'
    val absent: Char? = null
    observeExplicitCharStringPlusConcatenatesAndPreservesScalarControls(present?.plus("bc")); observeExplicitCharStringPlusConcatenatesAndPreservesScalarControls(absent?.plus(characterConcatRight()))
    observeExplicitCharStringPlusConcatenatesAndPreservesScalarControls('a'.plus(2)); observeExplicitCharStringPlusConcatenatesAndPreservesScalarControls('a'.minus(2)); observeExplicitCharStringPlusConcatenatesAndPreservesScalarControls('a'.minus('b'))
    observeExplicitCharStringPlusConcatenatesAndPreservesScalarControls(2.plus(3)); observeExplicitCharStringPlusConcatenatesAndPreservesScalarControls(7.5.div(2.5))
}

private class ComparatorObserved(val value: String): CharSequence {
    var lengths = 0
    var reads = 0
    override val length: Int get() { lengths++; return value.length }
    override fun get(index: Int): Char { reads++; return value[index] }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = this
    override fun toString(): String = "not-content"
}
private fun caseCharSequenceComparatorMaximum() {
    val reverse = Comparator<Char> { a, b -> b.code - a.code }
    val equal = Comparator<Char> { _, _ -> 0 }
    val empty: CharSequence = ""
    try { println(empty.minWith(reverse)) } catch (e: NoSuchElementException) { println(e.message) }
    try { println(empty.maxWith(reverse)) } catch (e: NoSuchElementException) { println(e.message) }
    println(empty.minWithOrNull(reverse)); println(empty.maxWithOrNull(reverse))
    val one: CharSequence = "q"; println(one.minWith(Comparator { _, _ -> error("single") })); println(one.maxWith(Comparator { _, _ -> error("single") }))
    val text: CharSequence = "zabbA"; println(text.minWith(reverse)); println(text.maxWith(reverse))
    println(text.minWithOrNull(equal)); println(text.maxWithOrNull(equal))
    val o = ComparatorObserved("cbba"); var calls = 0
    println(o.maxWith(comparator = Comparator { a, b -> calls++; a.code - b.code })); println("${o.lengths}:${o.reads}:$calls")
    val p = ComparatorObserved("cbba"); println(p.maxWithOrNull(reverse)); println("${p.lengths}:${p.reads}")
    val broad: Comparator<Any> = Comparator { a,b -> a.toString().compareTo(b.toString()) }
    println(text.minWith(broad)); println(text.maxWith(broad))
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

private fun caseInlineCharFunctions() {
    sharedVisitProbe()
    checkTextRuntime('5'.isDigit(), "true")
    checkTextRuntime('a'.isLowerCase(), "true")
    checkTextRuntime('A'.isUpperCase(), "true")
    checkTextRuntime('a'.uppercaseChar(), "A")
    checkTextRuntime('a'.titlecase(), "A")
    checkTextRuntime(' '.isWhitespace(), "true")
    checkTextRuntime('a'.toFloat(), "97.0")
    val convert = Char::toFloat
    checkTextRuntime(convert('a'), "97.0")
    checkTextRuntime('a'.equals('A', ignoreCase = true), "true")
}

private val localeArgumentOrder = mutableListOf<String>()

fun chooseLocale(): Locale {
    localeArgumentOrder.add("locale")
    println("locale")
    return Locale.US
}

fun chooseFormat(): String {
    localeArgumentOrder.add("format")
    println("format")
    return "%,.2f %s"
}

fun chooseSuffix(values: Array<Any?>): String {
    localeArgumentOrder.add("suffix")
    println("suffix")
    values[0] = 0.0
    return "ok"
}

private fun caseDefaultLocaleFirstCharacterCasing() {
    val language = Locale.getDefault().getLanguage()
    val turkic = language == "tr" || language == "az"
    checkTextRuntime("istanbul".capitalize() == (if (turkic) "İstanbul" else "Istanbul"), "true")
    checkTextRuntime("Istanbul".decapitalize() == (if (turkic) "ıstanbul" else "istanbul"), "true")
    checkTextRuntime("İstanbul".decapitalize() == (if (turkic) "istanbul" else "i\u0307stanbul"), "true")
    checkTextRuntime("ǆenan".capitalize(), "ǅenan")
    checkTextRuntime("ǅenan".decapitalize(), "ǆenan")
    checkTextRuntime("ßeta".capitalize(), "SSeta")
    checkTextRuntime("ﬃle".capitalize(), "FFIle")
    checkTextRuntime("🌙abc".capitalize(), "🌙abc")
    checkTextRuntime("".capitalize().length, "0")
    checkTextRuntime("".decapitalize().length, "0")
}

private fun caseExplicitLocaleCasing() {
    val tr = Locale.forLanguageTag("tr")
    val lt = Locale.forLanguageTag("lt")
    println("i".uppercase(locale = tr)); println("I".lowercase(locale = tr)); println("İ".lowercase(Locale.ROOT))
    println("I\u0301".lowercase(lt)); println("ﬀß".uppercase(Locale.ROOT))
    println('i'.uppercase(locale = tr)); println('I'.lowercase(locale = tr)); println('İ'.lowercase(Locale.ROOT)); println('ß'.uppercase(Locale.ROOT)); println('ﬀ'.uppercase(Locale.ROOT)); println('A'.lowercase(lt))
    println("i".uppercase()); println("I".lowercase()); println('i'.uppercase()); println('I'.lowercase())
    println("i".uppercase(Locale.ROOT)); println('I'.lowercase(Locale.ROOT))
}

private fun caseExplicitLocaleTitlecase() {
    val tr = Locale.forLanguageTag("tr")
    val lt = Locale.forLanguageTag("lt")
    println('i'.titlecase(locale = tr)); println('i'.titlecase(Locale.ROOT))
    println('ǆ'.titlecase(tr)); println('ß'.titlecase(Locale.ROOT)); println('ﬀ'.titlecase(Locale.ROOT)); println('ŉ'.titlecase(Locale.ROOT)); println('İ'.titlecase(lt))
    println('ǆ'.titlecase()); println('ß'.titlecase()); println('i'.titlecase())
}

private fun caseLocaleFormatting() {
    val japanese = Locale.forLanguageTag("ja-JP")
    checkTextRuntime(japanese.toLanguageTag(), "ja-JP")
    checkTextRuntime(japanese.getLanguage(), "ja")
    checkTextRuntime(japanese.getCountry(), "JP")
    checkTextRuntime(japanese.language, "ja")
    checkTextRuntime(japanese.country, "JP")
    checkTextRuntime(Locale.US.getDisplayName(Locale.ENGLISH), "English (United States)")
    localeArgumentOrder.clear()
    val args = arrayOf<Any?>(1234.5)
    checkTextRuntime(String.format(chooseLocale(), chooseFormat(), *args, chooseSuffix(args)), "1,234.50 ok")
    check(localeArgumentOrder == listOf("locale", "format", "suffix"))
    checkTextRuntime(String.format("%s:%d", "plain", 2), "plain:2")
}

private fun <T> observeDeclarationParity(results: MutableList<String>, item: T) {
    val text = item.toString()
    results.add(text)
    println(text)
}

private class ZipObserved(val value: String): CharSequence {
    var lengths = 0
    var reads = 0
    override val length: Int get() { lengths++; return value.length }
    override fun get(index: Int): Char { reads++; return value[index] }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = this
    override fun toString(): String = "not-content"
}
private fun caseCharSequenceZipWithNextPairs() {
    val empty: CharSequence = ""; println(empty.zipWithNext())
    val single: CharSequence = "a"; println(single.zipWithNext())
    val text: CharSequence = "abbc"; println(text.zipWithNext())
    val pairs: List<Pair<Char, Char>> = text.zipWithNext()
    println(pairs.first().first); println(pairs.last().second)
    val b = StringBuilder("abc"); val snapshot = b.zipWithNext(); b.setCharAt(0, 'z')
    println(snapshot); println(b.zipWithNext())
    val observed = ZipObserved("abcd"); println(observed.zipWithNext()); println("${observed.lengths}:${observed.reads}")
    val unicode: CharSequence = "😀Z"; println(unicode.zipWithNext().map { it.first.code to it.second.code })
    println(text.zipWithNext { a, c -> c.code - a.code })
}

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

private fun caseCharIsDefined() {
    sharedISOControlProbe()
    val results = mutableListOf<String>()
    observeDeclarationParity(results, 'A'.isDefined())
    observeDeclarationParity(results, '\u0378'.isDefined())
    observeDeclarationParity(results, '\uD800'.isDefined())
    check(results == listOf(
        "true", "false", "true"
    ))
}

private fun caseFileExtensionBasenames() {
    checkTextRuntime(File("name").extension, "")
    checkTextRuntime(File("dir.txt/name").extension, "")
    checkTextRuntime(File("settings.preferences_pb").extension, "preferences_pb")
    checkTextRuntime(File("archive.tar.gz").extension, "gz")
    checkTextRuntime(File("name.").extension, "")
    checkTextRuntime(File(".profile").extension, "profile")
}

private fun caseFileResolvePaths() {
    val base = File("assets")
    println(base.resolve("images/icon.png"))
    println(base.resolve(File("images/icon.png")))
    println(File("").resolve(File("images/icon.png")))
    println(base.resolve("/images/icon.png"))
    println(base.resolve(File("/images/icon.png")))
}

fun m19BuilderEarly(): Int { "abc".map { if (it == 'b') return 42; it }; return 0 }
private class MinimumObserved(val value: String): CharSequence {
    var lengths = 0
    var reads = 0
    override val length: Int get() { lengths++; return value.length }
    override fun get(index: Int): Char { reads++; return value[index] }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = this
    override fun toString(): String = "not-content"
}
private fun caseCharSequenceComparatorMinimumBounds() {
    val cmp = Comparator<Char> { x, y -> x.code - y.code }
    val o = MinimumObserved("cbba"); var calls = 0
    println(o.minWith(comparator = Comparator { a, b -> calls++; a.code - b.code })); println("${o.lengths}:${o.reads}:$calls")
    val p = MinimumObserved("cbba"); println(p.minWithOrNull(cmp)); println("${p.lengths}:${p.reads}")
    val empty = MinimumObserved(""); try { empty.minWith(cmp) } catch (e: NoSuchElementException) { println(e.message) }
    println("${empty.lengths}:${empty.reads}")
    val empty2 = MinimumObserved(""); println(empty2.minWithOrNull(cmp)); println("${empty2.lengths}:${empty2.reads}")
    val one = MinimumObserved("x"); println(one.minWith(Comparator { _, _ -> error("single") })); println("${one.lengths}:${one.reads}")
    val b = StringBuilder("cbd"); println(b.minWith(Comparator { a, c -> if (c == 'b') b.append('a'); a.code - c.code })); println(b)
    val c = StringBuilder("cbd"); println(c.minWithOrNull(Comparator { a, x -> if (x == 'b') c.append('a'); a.code - x.code })); println(c)
    val text: CharSequence = "cba"; println(text.minWith(Comparator { _, _ -> 0 }))
    val broad: Comparator<Any> = Comparator { a, b -> a.toString().compareTo(b.toString()) }; println(text.minWithOrNull(broad))
}

private fun caseOwnedM19BuilderAndInlineText() {
    val b = StringBuilder("ab"); b.append(charArrayOf('界', 'Z')).append(42).append(true)
    println(b); println(b.length); b[0] = 'A'; println(b[0])
    b.deleteRange(2, 99); b.insert(1, "!"); println(b.reverse()); b.clear(); b.appendLine("x"); println(b.length)
    println(buildString { append("hello"); append('界'); append(42) })
    println("abc".map { it.code }); println("abc".mapIndexed { i, c -> i + c.code })
    println("abc".filter { it != 'b' }); println("abc".filterNot { it == 'b' })
    println("abc".fold(0) { n, c -> n + c.code }); println("abc".foldRight("") { c, n -> n + c })
    println("abc".any { it == 'b' }); println("abc".count { it != 'b' })
    println("abc".takeWhile { it != 'c' }); println("abc".dropWhile { it != 'b' })
    println("abcd".windowed(2)); println("abcde".chunked(2)); println("abc".zipWithNext { a, b -> "" + a + b })
    println(m19BuilderEarly())
}

private class NotNullObserved(val value: String): CharSequence {
    var lengths = 0
    var reads = 0
    override val length: Int get() { lengths++; return value.length }
    override fun get(index: Int): Char { reads++; return value[index] }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = this
    override fun toString(): String = "not-content"
}
private fun notNullEscape(src: CharSequence): Int {
    src.firstNotNullOfOrNull<String> { if (it == 'b') return 42 else null }
    return -1
}
private fun caseCharSequenceFirstNotNull() {
    val empty: CharSequence = ""
    println(empty.firstNotNullOfOrNull<String> { error("empty") })
    try { empty.firstNotNullOf<String> { error("empty") } } catch (e: NoSuchElementException) { println(e.message) }
    val text: CharSequence = "abcd"; var calls = 0
    println(text.firstNotNullOf { calls++; if (it == 'c') it.code else null }); println(calls)
    println(text.firstNotNullOfOrNull { if (it == 'a') false else null })
    println(text.firstNotNullOfOrNull<String> { null })
    try { text.firstNotNullOf<String> { null } } catch (e: NoSuchElementException) { println(e.message) }
    val o = NotNullObserved("abcd"); println(o.firstNotNullOfOrNull(transform = { if (it == 'b') "hit" else null })); println("${o.lengths}:${o.reads}")
    println(notNullEscape("ab")); println(notNullEscape("ac"))
    val b = StringBuilder("ab"); println(b.firstNotNullOfOrNull { if (it == 'a') b.append('z'); if (it == 'z') "live" else null }); println(b)
}

private fun caseOwnedM19RegexAndSequences() {
    val r = Regex("(?<word>[a-z]+)([0-9]+)?", RegexOption.IGNORE_CASE)
    println(r.pattern); println(r.matches("ABC12")); println(r.containsMatchIn("!ab!"))
    val m = r.find("!Ab12!")!!; println(m.value); println(m.range.first); println(m.range.last)
    println(m.groups["word"]!!.value); println(m.groupValues); println(m.groups[2]!!.value)
    println(r.findAll("a1 b2").map { it.value }.toList())
    println(Regex("[0-9]+").replace("a12b3") { "[${it.value}]" })
    println("a12b3".replace(Regex("[0-9]+"), "!"))
    println(",a,,".split(",".toRegex())); println(Regex.escape("a.b"))
    println(Regex("a").matchAt("ba", 0)); println(Regex("a").matchAt("ba", 1)!!.value)
    for (m in Regex("").findAll("aa")) println(m.range.first)
    println(Regex("a").find("bb")); println("ABC".matches(Regex("abc", RegexOption.IGNORE_CASE)))
}

fun grow(b: StringBuilder, c: Char) { if (c == 'a') b.append('c') }
private class RunningObserved(val value: String): CharSequence {
    var lengths = 0
    var reads = 0
    override val length: Int get() { lengths++; return value.length }
    override fun get(index: Int): Char { reads++; return value[index] }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = this
    override fun toString(): String = "not-content"
}
private fun runningEscape(src: CharSequence): Int {
    src.runningReduce { a, b -> if (b == 'b') return 42 else a }
    return -1
}
private class BackwardReduceObserved(private var value: String, private val mode: Int): CharSequence {
    var trace = ""
    private var lengthReads = 0
    override val length: Int get() {
        val result = value.length
        trace += "L$result;"
        lengthReads++
        if (lengthReads == 1) {
            if (mode == 1) value += "z"
            if (mode == 2) value = value.substring(0, 1)
        } else if (mode == 3) {
            error("second length")
        }
        return result
    }
    override fun get(index: Int): Char {
        trace += "G$index;"
        return value[index]
    }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = value.substring(startIndex, endIndex)
    fun combine(index: Int, element: Char, acc: Char): Char {
        trace += "C$index:$element:$acc;"
        return element
    }
}

private fun caseBackwardReduceObserved() {
    for (mode in 0..3) {
        val a = BackwardReduceObserved("abc", mode)
        try { println(a.reduceRight { element, acc -> a.combine(-1, element, acc) }) }
        catch (e: IndexOutOfBoundsException) { println("index") }
        println(a.trace)
        val b = BackwardReduceObserved("abc", mode)
        try { println(b.reduceRightOrNull { element, acc -> b.combine(-1, element, acc) }) }
        catch (e: IndexOutOfBoundsException) { println("index") }
        println(b.trace)
        val c = BackwardReduceObserved("abc", mode)
        try { println(c.reduceRightIndexed { index, element, acc -> c.combine(index, element, acc) }) }
        catch (e: IndexOutOfBoundsException) { println("index") }
        println(c.trace)
        val d = BackwardReduceObserved("abc", mode)
        try { println(d.reduceRightIndexedOrNull { index, element, acc -> d.combine(index, element, acc) }) }
        catch (e: IndexOutOfBoundsException) { println("index") }
        println(d.trace)
    }
}

private fun caseCharSequenceRunningReduce() {
    val empty: CharSequence = ""
    println(empty.runningReduce { a, b -> error("empty") })
    println(empty.runningReduceIndexed { i, a, b -> error("empty") })
    val single: CharSequence = "a"
    println(single.runningReduce { a, b -> error("single") })
    val text: CharSequence = "abcd"
    println(text.runningReduce { a, b -> if (a == 'a') b else 'x' })
    println(text.runningReduceIndexed { i, a, b -> if (i == 1) b else a })
    val o = RunningObserved("abcd")
    println(o.runningReduce { a, b -> b }); println("${o.lengths}:${o.reads}")
    val p = RunningObserved("abcd")
    println(p.runningReduceIndexed { i, a, b -> b }); println("${p.lengths}:${p.reads}")
    val b = StringBuilder("abc")
    println(b.runningReduceIndexed { i, a, c -> b.append('z'); c }); println(b)
    println(runningEscape("ab")); println(runningEscape("ac"))
}

private class ForwardReduceObserved(private var value: String, private val mode: Int): CharSequence {
    var trace = ""
    override val length: Int get() {
        trace += "L${value.length};"
        return value.length
    }
    override fun get(index: Int): Char {
        trace += "G$index;"
        val result = value[index]
        if (index == 0) {
            if (mode == 1) value += "z"
            if (mode == 2) value = value.substring(0, 1)
            if (mode == 3) error("first character")
        }
        return result
    }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = value.substring(startIndex, endIndex)
    fun combine(index: Int, acc: Char, element: Char): Char {
        trace += "C$index:$acc:$element;"
        return element
    }
}

private fun caseForwardReduceObserved() {
    for (mode in 0..3) {
        val a = ForwardReduceObserved("abc", mode)
        try { println(a.reduce { acc, element -> a.combine(-1, acc, element) }) }
        catch (e: IllegalStateException) { println(e.message) }
        println(a.trace)
        val b = ForwardReduceObserved("abc", mode)
        try { println(b.reduceOrNull { acc, element -> b.combine(-1, acc, element) }) }
        catch (e: IllegalStateException) { println(e.message) }
        println(b.trace)
        val c = ForwardReduceObserved("abc", mode)
        try { println(c.reduceIndexed { index, acc, element -> c.combine(index, acc, element) }) }
        catch (e: IllegalStateException) { println(e.message) }
        println(c.trace)
        val d = ForwardReduceObserved("abc", mode)
        try { println(d.reduceIndexedOrNull { index, acc, element -> d.combine(index, acc, element) }) }
        catch (e: IllegalStateException) { println(e.message) }
        println(d.trace)
    }
}

private fun caseOwnedM19MutableSequencesAndHigherOrderVariants() {
    caseForwardReduceObserved()
    var reduction = StringBuilder("ab")
    println(reduction.reduce { a, c -> if (c == 'b') reduction.append('c'); c })
    reduction = StringBuilder("ab"); println(reduction.reduceIndexedOrNull { i, a, c -> if (c == 'b') reduction.append('c'); c })
    var b = StringBuilder("ab"); println(b.map { grow(b, it); it })
    b = StringBuilder("ab"); println(b.filter { grow(b, it); true })
    b = StringBuilder("ab"); println(b.filterNot { grow(b, it); false })
    b = StringBuilder("ab"); println(b.filterIndexed { i, c -> grow(b, c); i >= 0 })
    b = StringBuilder("ab"); println(b.fold("") { n, c -> grow(b, c); n + c })
    b = StringBuilder("ab"); println(b.windowed(1) { if (it[0] == 'a') b.append('c'); it.toString() })
    b = StringBuilder("ab"); val same = b.onEach { grow(b, it) }; println(same === b); println(same)
    val cs: CharSequence = StringBuilder("abcd")
    println(cs.filter { it != 'b' }); println(cs.filter { true }.javaClass.name)
    println(cs.takeLastWhile { it != 'b' }); println(cs.dropLastWhile { it != 'b' })
    println(cs.indexOfFirst { it == 'b' }); println(cs.indexOfLast { it == 'b' })
    println(cs.first { it == 'b' }); println(cs.lastOrNull { it == 'z' }); println(cs.findLast { it < 'c' })
    println(cs.single { it == 'c' }); println(cs.singleOrNull { it < 'c' })
    println("abc".mapNotNull { if (it == 'b') null else it.code })
    println("abc".mapIndexedNotNull { i, c -> if (i == 1) null else c.code + i })
    println("ab".flatMap { listOf(it, it) }); println("ab".flatMapIndexed { i, c -> listOf(i + c.code) })
    println("abc".foldIndexed(0) { i, n, c -> n + i + c.code })
    println("abc".foldRightIndexed("") { i, c, n -> n + i + c })
    println("abc".reduce { a, b -> if (a > b) a else b }); println("abc".reduceRight { a, b -> a })
    println("".reduceOrNull { a, b -> a }); println("abc".reduceIndexed { i, a, b -> if (i == 2) b else a })
    println("abc".reduceRightIndexed { i, a, b -> if (i == 0) a else b })
    caseBackwardReduceObserved()
    println("abca".toSet()); println("A😀".map { it.code }); println("ab".toList())
    println("abc".all { it < 'd' }); println("abc".none { it == 'z' }); println("".none()); println("ab".count())
    println("abcde".windowed(size = 3, partialWindows = true, step = 2) { it.length })
    println("abcde".chunked(2) { it.length })
    try { "".reduce { a, b -> a } } catch (e: UnsupportedOperationException) { println("empty") }
    try { "".first { true } } catch (e: NoSuchElementException) { println("missing") }
    try { "ab".single { true } } catch (e: IllegalArgumentException) { println("many") }
}

fun m19BuilderEffect() { println("effect") }
fun input(n: Int): Int { println("arg$n"); return n }
private fun caseOwnedM19BuilderRangesDefaultsAndExceptions() {
    val special = StringBuilder("abc")
    println(special.get(index = 0)); special.set(index = 0, value = 'A')
    println(special.subSequence(startIndex = 0, endIndex = 2)); println(special.substring(startIndex = 1))
    println(special.indexOf(string = "B", startIndex = 0, ignoreCase = true)); println(special.lastIndexOf('c'))
    println(special.isNotEmpty()); println(special.last()); println(special.lastIndex)
    val chars = charArrayOf('A', 'B', 'C', 'D'); val nullable: CharArray? = chars
    val b = StringBuilder(2); b.append(nullable); println(b)
    val any: Any? = chars; b.clear().append(any); println(b.toString().startsWith("[C@"))
    b.clear().appendRange(chars, 1, 3).appendRange("wxyz", 1, 3); println(b)
    b.insertRange(1, chars, 1, 3).insertRange(0, "wxyz", 2, 4); println(b)
    b.setRange(0, 2, "!"); println(b.substring(0, 3)); println(b.indexOf("C")); println(b.lastIndexOf("y"))
    b.clear().append(m19BuilderEffect()); println(b)
    b.clear().appendLine('A').appendLine(42).appendLine(); println(b.toString().replace("\n", "/"))
    b.clear().appendCodePoint(0x1f600); println(b); println(b.length)
    b.clear().append("x"); b.setLength(3); println(b[1].code); b.setLength(1); println(b)
    try { val a: CharArray? = null; b.append(a) } catch (e: NullPointerException) { println("nullarray") }
    try { b[9] = 'a' } catch (e: IndexOutOfBoundsException) { println("set") }
    try { b.deleteAt(9) } catch (e: IndexOutOfBoundsException) { println("delete") }
    try { b.appendRange(chars, 3, 2) } catch (e: IndexOutOfBoundsException) { println("range") }
    println(buildString(capacity = input(1), builderAction = { append('a'); append(length) }))
    try { buildString(-1) { append('x') } } catch (e: NegativeArraySizeException) { println("capacity") }
}

private class FilterDestination : Appendable {
    private val contents = StringBuilder()
    var chars = 0
    override fun append(value: Char): Appendable {
        chars++
        contents.append(value)
        return this
    }
    override fun append(value: CharSequence?): Appendable {
        error("unexpected sequence append")
    }
    override fun append(value: CharSequence?, startIndex: Int, endIndex: Int): Appendable {
        error("unexpected range append")
    }
    override fun toString(): String = contents.toString()
}
private class FilterSource(val buffer: StringBuilder) : CharSequence {
    var lengths = 0
    var reads = 0
    override val length: Int get() { lengths++; return buffer.length }
    override fun get(index: Int): Char { reads++; return buffer[index] }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = buffer.subSequence(startIndex, endIndex)
}
private fun filterDestinationEscape(source: CharSequence, destination: Appendable): Int {
    source.filterIndexedTo(destination) { index, char ->
        if (index == 1) return 42
        char != 'z'
    }
    return -1
}
private fun caseCharSequenceFilterDestinations() {
    val destination = FilterDestination()
    val text: CharSequence = "aabb"
    val result: FilterDestination = text.filterTo(destination) { it == 'a' }
    println(result === destination); println(destination); println(destination.chars)
    println(text.filterNotTo(destination) { it == 'a' } === destination); println(destination)
    println(text.filterIndexedTo(destination) { index, _ -> index % 2 == 0 } === destination); println(destination)
    val empty: CharSequence = ""; println(empty.filterTo(destination) { error("empty") } === destination)
    val a = FilterSource(StringBuilder("abc")); println(a.filterTo(StringBuilder()) { if (it == 'b') a.buffer.append('z'); true }); println("${a.lengths}:${a.reads}")
    val b = FilterSource(StringBuilder("abc")); println(b.filterNotTo(StringBuilder()) { if (it == 'b') b.buffer.append('z'); false }); println("${b.lengths}:${b.reads}")
    val c = FilterSource(StringBuilder("abc")); println(c.filterIndexedTo(StringBuilder()) { index, _ -> if (index == 1) c.buffer.append('z'); true }); println("${c.lengths}:${c.reads}")
    val partial = FilterDestination()
    try { text.filterTo(partial) { if (it == 'b') error("stop"); true } } catch (e: IllegalStateException) { println(e.message) }
    println(partial)
    val escape = FilterDestination(); println(filterDestinationEscape("ab", escape)); println(escape)
}

private fun caseOwnedM18TextOperationsUnicodeAndDefaults() {
    val text = "A😀界"; println(text.length); println(text.lastIndex)
    val empty: CharSequence = ""; println(empty.lastIndex)
    val counted = FilterSource(StringBuilder("xy")); val selected: CharSequence = counted
    println(selected.lastIndex); counted.buffer.append('z'); println(selected.lastIndex)
    val getter = CharSequence::lastIndex
    println(getter.get(counted)); println(counted.lengths); println(counted.reads)
    println(text[1].code); println(text[2].code); println(text.get(3))
    for (c in "界A") { println(c.code) }
    val sequence: CharSequence = "abc"; println(sequence.length); println(sequence[1]); println(sequence.subSequence(1, 3))
    println("hello".substring(1)); println("hello".substring(endIndex = 4, startIndex = 1))
    println("hello".take(2)); println("hello".drop(2)); println("hello".takeLast(2)); println("hello".dropLast(2))
    println("\u00a0\u202f hi \t".trim()); println("xyhelloxy".trim('x', 'y'))
    val trimEmpty = String(charArrayOf())
    val trimUnchanged = String(charArrayOf('a', 'b'))
    val trimMixed = "xyax"
    val trimChars = charArrayOf('x', 'y', 'x')
    println(trimEmpty.trim(chars = *trimChars) === trimEmpty)
    println(trimEmpty.trimStart(*trimChars) === trimEmpty)
    println(trimEmpty.trimEnd(chars = *trimChars) === "")
    println(trimUnchanged.trim(*trimChars) === trimUnchanged)
    println(trimUnchanged.trimStart(*trimChars) === trimUnchanged)
    println(trimUnchanged.trimEnd(*trimChars) === trimUnchanged)
    println(trimMixed.trim(chars = *trimChars))
    println(trimMixed.trimStart(*trimChars))
    println(trimMixed.trimEnd(chars = *trimChars))
    println("xxxx".trim('x') === "")
    println("xxxx".trimStart('x') === "")
    println("xxxx".trimEnd('x') === "")
    println("\uD800x\uDC00".trim('\uD800', '\uDC00').map { it.code })
    println("\uD83D\uDE00x".trimStart('\uD83D').map { it.code })
    println("x\uD83D\uDE00".trimEnd('\uDE00').map { it.code })
    println("\u0000x\u0000".trim('\u0000').map { it.code })
    println("  hi ".trimStart()); println(" hi  ".trimEnd())
    println("\u00a0\u202f".isBlank()); println("".isEmpty()); println("x".isNotEmpty()); println("x".isNotBlank())
    println("Straße".uppercase()); println("İΣ".lowercase()); println("A😀B".reversed())
    println("AbCd".startsWith("ab", ignoreCase = true)); println("AbCd".endsWith('D', true))
    println("AbCd".contains("BC", true)); println("AbCd".indexOf("bc", ignoreCase = true))
    println("abc".lastIndexOf("")); println("ababa".lastIndexOf('a', startIndex = 3))
    println("abc".replace("", "-")); println("AaA".replace('a', 'x', true)); println("AaA".replaceFirst("a", "x", true))
    println("a,,".split(",")); println("a;b,c".split(';', ',')); println("a;b,c".split(*arrayOf(";", ","), limit = 2))
    println("abc".split("")); println("x".repeat(3)); println("x".padStart(3, '0')); println("x".padEnd(3))
    println("a:b:c".substringBeforeLast(':')); println("a:b:c".substringAfter(':')); println("abc".substringBefore(':', "missing"))
    println("<abc>".removePrefix("<")); println("<abc>".removeSuffix(">")); println("<abc>".removeSurrounding("<", ">"))
    println("ab" < "ac"); println("ABC".equals("abc", true)); println("abc".compareTo("ABC", true))
    println("".firstOrNull()); println("abc".first()); println("abc".last())
    val chars = "A界Z".toCharArray(1, 3); println(chars.concatToString()); println(chars.concatToString(0, 1))
    val missing: String? = null; println(missing.orEmpty()); println(missing.isNullOrEmpty()); println(missing.isNullOrBlank()); println(missing.toString())
}

private fun caseOwnedM18StringNumericConversionsAndFailures() {
    println("7f".toByte(16)); println("32767".toShort()); println("ff".toInt(16)); println("9223372036854775807".toLong())
    println("１２".toInt()); println("-0.5".toDouble()); println("1.5".toFloat())
    println("2147483648".toIntOrNull()); println("bad".toLongOrNull()); println("128".toByteOrNull()); println("7fff".toShortOrNull(16))
    println("NaN".toDoubleOrNull()); println("bad".toFloatOrNull()); println("TRUE".toBoolean()); println("true".toBooleanStrict())
    println("TRUE".toBooleanStrictOrNull()); val missing: String? = null; println(missing.toBoolean())
    for (input in listOf("true", "false", "TRUE", "False", "", " true", "false ", "ｔｒｕｅ")) {
        println(input.toBooleanStrictOrNull())
        try { println(input.toBooleanStrict()) } catch (e: IllegalArgumentException) { println("caught: ${e.message}") }
    }
    try { "1".toInt(1) } catch (e: IllegalArgumentException) { println("radix") }
    try { "overflow".toInt() } catch (e: NumberFormatException) { println("number") }
    try { "x".repeat(-1) } catch (e: IllegalArgumentException) { println("repeat") }
    try { "x".take(-1) } catch (e: IllegalArgumentException) { println("take") }
    try { println("x"[1]) } catch (e: IndexOutOfBoundsException) { println("index") }
    try { println("x".substring(2)) } catch (e: IndexOutOfBoundsException) { println("substring") }
    try { "x".split(",", limit = -1) } catch (e: IllegalArgumentException) { println("limit") }
}

class Box {
    var text = "A"
        get() { println("get"); return field }
        set(value) { println("set:$value"); field = value }
    fun fieldAdd(value: Any?) { fieldText += value }
    var fieldText = "F"
}
fun box(value: Box): Box { println("receiver"); return value }
fun rhs(value: Box): Int { println("rhs"); value.text = "changed"; return 2 }
fun effect() { println("unit") }
fun index(n: Int): Int { println("index$n"); return n }
fun mutate(array: Array<String>): Boolean { array[0] = ";"; return false }
fun mutateChar(array: CharArray): Char { array[0] = 'y'; return 'z' }
fun mutateString(array: Array<String>): String { array[0] = ";"; return "|" }
class Bad { override fun toString(): String { throw IllegalStateException("render") } }
class Custom { operator fun plus(n: Int): String = "custom:$n" }
fun early(): String { return "before${return "early"}after" }
fun short(flag: Boolean): String { return "${flag && (return "early")}" }
fun shortOr(flag: Boolean): String { return "${flag || (return "early")}" }
fun loop(flag: Boolean): String {
    do { if (flag) break } while ("${return "early"}" == "x")
    return "done"
}
fun fromBody(): String { do { return "body" } while ("${throw IllegalStateException("bad")}" == "x") }
fun choose(flag: Boolean): String {
    val value = when { flag -> "chosen"; ("${return "early"}" == "x") -> "bad"; else -> "bad" }
    return "when:$value"
}
fun chooseMulti(value: String): String {
    val result = when (value) { "a", "${return "early"}" -> "chosen"; else -> "bad" }
    return "multi:$result"
}
private class MappingSource(val buffer: StringBuilder) : CharSequence {
    var lengths = 0
    var reads = 0
    override val length: Int get() { lengths++; return buffer.length }
    override fun get(index: Int): Char { reads++; return buffer[index] }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = buffer.subSequence(startIndex, endIndex)
}
private fun mapDestinationEscape(source: CharSequence, destination: MutableList<String>): Int {
    source.mapIndexedNotNullTo(destination) { index, char ->
        if (index == 1) return 42
        char.toString()
    }
    return -1
}
private fun caseCharSequenceMappingDestinations() {
    val text: CharSequence = "abc"
    val destination = mutableListOf<Any?>("initial")
    val same: MutableList<Any?> = text.mapTo(destination) { if (it == 'b') null else it.toString() }
    println(same === destination); println(destination)
    println(text.mapIndexedTo(destination) { index, char -> "$index:$char" } === destination); println(destination)
    println(text.mapNotNullTo(destination) { if (it == 'b') null else it.code } === destination); println(destination)
    println(text.mapIndexedNotNullTo(destination) { index, char -> if (index == 1) null else "$index:$char" } === destination); println(destination)
    val empty: CharSequence = ""; println(empty.mapTo(destination) { error("empty") } === destination)
    val a = MappingSource(StringBuilder("ab")); println(a.mapTo(mutableListOf<String>()) { if (it == 'b') a.buffer.append('z'); it.toString() }); println("${a.lengths}:${a.reads}")
    val b = MappingSource(StringBuilder("ab")); println(b.mapIndexedTo(mutableListOf<String>()) { i, ch -> if (i == 1) b.buffer.append('z'); "$i:$ch" }); println("${b.lengths}:${b.reads}")
    val c = MappingSource(StringBuilder("ab")); println(c.mapNotNullTo(mutableListOf<String>()) { if (it == 'b') c.buffer.append('z'); if (it == 'a') null else it.toString() }); println("${c.lengths}:${c.reads}")
    val d = MappingSource(StringBuilder("ab")); println(d.mapIndexedNotNullTo(mutableListOf<String>()) { i, ch -> if (i == 1) d.buffer.append('z'); if (i == 0) null else "$i:$ch" }); println("${d.lengths}:${d.reads}")
    val partial = mutableListOf<String>()
    try { text.mapTo(partial) { if (it == 'b') error("stop"); it.toString() } } catch (e: IllegalStateException) { println(e.message) }
    println(partial)
    val escape = mutableListOf<String>(); println(mapDestinationEscape("ab", escape)); println(escape)
}

private fun caseOwnedM18StringMutationTemplatesCaptureAndEscapes() {
    var text = "x"; text += 1; text += null; text += effect(); println(text)
    val box = Box(); box(box).text += rhs(box); println(box.text)
    box.fieldAdd(3); println(box.fieldText)
    val array = arrayOf("a"); array[0] += 2; println(array[0])
    val list = mutableListOf("l"); list[0] += true; println(list[0])
    val map = mutableMapOf(1 to "m"); map[1] += 3; map[2] += "x"; println(map[1]); println(map[2])
    var captured = "C"; val read = { captured += "!"; "$captured" }; println(read()); println(read())
    val obj = object { fun show(): String = "object:$captured" }; println(obj.show())
    try { println("${Bad()}${effect()}") } catch (e: IllegalStateException) { println(e.message) }
    try { println("${throw IllegalStateException("throw")}bad") } catch (e: IllegalStateException) { println(e.message) }
    println(early()); println(short(false)); println(short(true)); println(shortOr(true)); println(shortOr(false)); println(loop(true)); println(loop(false)); println(fromBody()); println(choose(true)); println(choose(false)); println(chooseMulti("a")); println(chooseMulti("b")); println(Custom() + 2)
    val any: Any? = "x"; println("x".equals(any)); println("x".equals(null)); println("x".equals("x"))
    println("hello".substring(endIndex = index(4), startIndex = index(1)))
    val delimiters = arrayOf(",")
    println("a,b;c".split(*delimiters, ignoreCase = mutate(delimiters)))
    println("a,b;c".split(delimiters = arrayOf(";"), limit = 2))
    val named = arrayOf(",")
    println("a,b;c".split(delimiters = named, ignoreCase = mutate(named)))
    val chars = charArrayOf('x'); println("xyz".trim(*chars, mutateChar(chars)))
    val strings = arrayOf(","); println("a,b;c|d".split(*strings, mutateString(strings)))
}

class Text(val n: Int) {
    override fun toString(): String { println("str$n"); return "T$n" }
}
fun make(n: Int): Text { println("arg$n"); return Text(n) }
class Gate {
    var pending: Continuation<Text>? = null
    suspend fun await(): Text = suspendCoroutine { pending = it }
    fun release() { pending!!.resume(Text(2)) }
}
inline fun <reified T> renderer(): (Any?) -> String = { "${T::class.simpleName}:${it is T}:$it" }
private fun caseOwnedM18TemplatesPreserveSuspensionAndReifiedCaptures() {
    val gate = Gate()
    val work: suspend () -> String = { "${make(1)}:${gate.await()}:${make(3)}" }
    work.startCoroutine(object: Continuation<String> {
        override val context: CoroutineContext = EmptyCoroutineContext
        override fun resumeWith(result: Result<String>) { println(result.getOrThrow()) }
    })
    println("paused"); gate.release()
    println(renderer<UInt>()(4294967295u))
}

private class ExtremaObserved(val value: String): CharSequence {
    var lengths = 0
    var reads = 0
    override val length: Int get() { lengths++; return value.length }
    override fun get(index: Int): Char { reads++; return value[index] }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = this
    override fun toString(): String = "not-content"
}
private fun caseCharSequenceExtrema() {
    val empty: CharSequence = ""
    try { println(empty.min()) } catch (e: NoSuchElementException) { println(e.message) }
    try { println(empty.max()) } catch (e: NoSuchElementException) { println(e.message) }
    println(empty.minOrNull()); println(empty.maxOrNull())
    val one: CharSequence = "q"; println(one.min()); println(one.max())
    val text: CharSequence = "zabbA"; println(text.min()); println(text.max()); println(text.minOrNull()); println(text.maxOrNull())
    val o = ExtremaObserved("cbba"); println(o.min()); println("${o.lengths}:${o.reads}")
    val p = ExtremaObserved("cbba"); println(p.maxOrNull()); println("${p.lengths}:${p.reads}")
    val unicode: CharSequence = "😀Z"; println(unicode.min().code); println(unicode.max().code)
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

private fun caseCharConversionAndCategories() {
    sharedDigitToCharProbe()
    checkTextRuntime('a'.toByte(), "97")
    checkTextRuntime('\u00FF'.toByte(), "-1")
    checkTextRuntime('5'.isDigit(), "true")
    checkTextRuntime('\u0665'.isDigit(), "true")
    checkTextRuntime('a'.isDigit(), "false")
    checkTextRuntime('a'.isLowerCase(), "true")
    checkTextRuntime('\u2170'.isLowerCase(), "true")
    checkTextRuntime('A'.isLowerCase(), "false")
    checkTextRuntime('A'.isUpperCase(), "true")
    checkTextRuntime('\u2160'.isUpperCase(), "true")
    checkTextRuntime('a'.isUpperCase(), "false")
    checkTextRuntime(' '.isWhitespace(), "true")
    checkTextRuntime('\u00A0'.isWhitespace(), "true")
    checkTextRuntime('x'.isWhitespace(), "false")
    checkTextRuntime('a'.uppercaseChar(), "A")
}

private class SelectorObserved(val value: String): CharSequence {
    var lengths = 0
    var reads = 0
    override val length: Int get() { lengths++; return value.length }
    override fun get(index: Int): Char { reads++; return value[index] }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = this
    override fun toString(): String = "not-content"
}
private fun selectorEscape(src: CharSequence): Int {
    src.maxBy { if (it == 'b') return 42 else it.code }
    return -1
}
private fun caseCharSequenceSelectorExtrema() {
    val empty: CharSequence = ""
    try { println(empty.minBy<Int> { error("empty") }) } catch (e: NoSuchElementException) { println(e.message) }
    try { println(empty.maxBy<Int> { error("empty") }) } catch (e: NoSuchElementException) { println(e.message) }
    println(empty.minByOrNull<Int> { error("empty") }); println(empty.maxByOrNull<Int> { error("empty") })
    val one: CharSequence = "q"; println(one.minBy<Int> { error("single") }); println(one.maxByOrNull<Int> { error("single") })
    val text: CharSequence = "zabbA"; println(text.minBy { -it.code }); println(text.maxBy { -it.code })
    println(text.minByOrNull { 0 }); println(text.maxByOrNull { 0 })
    val o = SelectorObserved("cbba"); var calls = 0
    println(o.minBy(selector = { calls++; it.code })); println("${o.lengths}:${o.reads}:$calls")
    val p = SelectorObserved("cbba"); println(p.maxByOrNull { it.code }); println("${p.lengths}:${p.reads}")
    val b = StringBuilder("cbd"); println(b.minBy { if (it == 'b') b.append('a'); it.code }); println(b)
    println(selectorEscape("ab")); println(selectorEscape("ac"))
    println(text.minBy { it.toString() }); println(text.maxBy { it.toString() })
}

private fun casePrecompiledCharIndexOfAny() {
    val value: CharSequence = "https://test"
    println(value.indexOfAny(charArrayOf('/', ':')))
    println(value.indexOfAny(charArrayOf('/'), startIndex = 7))
    println(value.indexOfAny(charArrayOf('H'), startIndex = -2, ignoreCase = true))
    println(value.indexOfAny(charArrayOf('H')))
    println(value.indexOfAny(charArrayOf(), startIndex = value.length))
}

private fun casePrecompiledCharSequenceEndsWith() {
    val suffix: CharSequence = StringBuilder(".xml")
    val filename: CharSequence = StringBuilder("vector.XML")
    println(filename.endsWith(suffix))
    println(filename.endsWith(suffix, ignoreCase = true))
    println(filename.endsWith(""))
    println("x".let { it as CharSequence }.endsWith(filename))
}

private class PrefixObserved(val text: String): CharSequence {
    var lengths = 0
    var reads = 0
    override val length: Int get() { lengths++; return text.length }
    override fun get(index: Int): Char { reads++; return text[index] }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = this
    override fun toString(): String = "not-content"
}
private fun caseCharSequencePrefixOverloads() {
    val s: CharSequence = StringBuilder("aİ😀z")
    println(s.startsWith(StringBuilder("a")))
    println(s.startsWith(StringBuilder("A"), ignoreCase = true))
    println(s.startsWith(StringBuilder("İ"), 1))
    println(s.startsWith(StringBuilder("i"), startIndex = 1, ignoreCase = true))
    println(s.startsWith(StringBuilder("😀"), 2))
    println(s.startsWith("", -1)); println(s.startsWith("", s.length)); println(s.startsWith("", s.length + 1))
    println(s.startsWith("z", Int.MAX_VALUE)); println(s.startsWith("z", Int.MIN_VALUE))
    val a: CharSequence = "abc"
    val b: CharSequence = "ab"
    println(a.startsWith(b)); println(a.startsWith(b, 1)); println(a.startsWith("AB", true))
    println("abc".startsWith("a")); println("abc".startsWith("b", 1)); println("abc".startsWith('a'))
    val c = PrefixObserved("abc")
    val d = PrefixObserved("ab")
    println(c.startsWith(d)); println("${c.lengths}:${c.reads}:${d.lengths}:${d.reads}")
    val e = PrefixObserved("abc")
    val f = PrefixObserved("ab")
    println(e.startsWith(f, -1)); println("${e.lengths}:${e.reads}:${f.lengths}:${f.reads}")
    val g = PrefixObserved("abc")
    val h = PrefixObserved("ax")
    println(g.startsWith(h)); println("${g.lengths}:${g.reads}:${h.lengths}:${h.reads}")
}

private class OwnedM18ConcatText(val n: Int) {
    override fun toString(): String { println("str$n"); return "T$n" }
}
private fun ownedM18ConcatMake(n: Int): OwnedM18ConcatText { println("arg$n"); return OwnedM18ConcatText(n) }

fun ownedM18Effect() { println("effect") }
@JvmInline value class U(val value: UInt)
fun <T> render(value: T): String = "<$value>"
private fun caseOwnedM18ConcatenationTemplatesAndEvaluationOrder() {
    val name = "界"; val n = 42
    println("hello $name: ${n + 1}")
    println("" + ownedM18ConcatMake(1) + ownedM18ConcatMake(2))
    println("${ownedM18ConcatMake(3)}:${ownedM18ConcatMake(4)}")
    println("unit=${ownedM18Effect()}")
    val missing: String? = null; println(missing + "x"); println("$missing")
    println("$n/${1.5}/${true}/${'界'}/${255u.toUByte()}/${ULong.MAX_VALUE}")
    println(render(U(4294967295u)))
    println("escape\n\t\"\$name")
    println("${"nested=$n"}")
    val chars = charArrayOf('A', 'B'); val ints = intArrayOf(1, 2)
    println("$chars".startsWith("[C@")); println(("" + ints).startsWith("[I@"))
    println('A' + "BC")
    var x = 1; val text = "${x++}/${x++}/$x"; println(text)
}

fun limit(): Int { println("limit"); return 2 }
fun ownedM19Input(): String { println("input"); return "a,b,c" }
private fun caseOwnedM19RegexBoundariesAndCallbacks() {
    val empty = Regex(""); println(empty.findAll("😀").map { it.range.first }.toList())
    val m = Regex(".").find("😀")!!; println(m.range.first); println(m.range.last); println(m.range.start); println(m.range.endInclusive)
    println(empty.split("aa")); println(empty.replace("aa", "-"))
    println(Regex("a*").findAll("aa").map { "${it.value}:${it.range.first}:${it.range.last}" }.toList())
    val r = Regex("(?<letter>[a-z])([0-9])?"); val match = r.find("a")!!
    println(match.groups.size); println(match.groups[2]); println(match.groupValues[2]); println(match.groups["letter"]!!.value)
    val (letter, number) = match.destructured; println("$letter/$number"); println(match.destructured.toList())
    println(Regex("([a-z])").replace("ab", "$1$1"))
    println(Regex("([a-z])").replace("ab") { "$1" })
    var n = 0; val seq = Regex("[a-z]").findAll("a b c").filter { n++; it.value != "b" }.map { it.value.uppercase() }
    println(n); println(seq.toList()); println(n); println(seq.first()); println(n)
    println(Regex(",").split(limit = limit(), input = ownedM19Input()))
    println("a,b,c".split(regex = Regex(","), limit = 2)); println("a,b,".splitToSequence(Regex(",")).toList())
    println("ABC" matches Regex("abc", setOf(RegexOption.IGNORE_CASE)))
    println(Regex.fromLiteral("a.b").matches("a.b")); println(Regex.escapeReplacement("$1"))
    println(Regex("a").find("aa")!!.next()!!.value); println(Regex("a").findAll("bbb").firstOrNull())
    try { Regex("[") } catch (e: IllegalArgumentException) { println("pattern") }
    try { Regex("a").find("a", -1) } catch (e: IndexOutOfBoundsException) { println("index") }
    try { Regex(",").split("a", -1) } catch (e: IllegalArgumentException) { println("split") }
    try { "abc".windowed(0) } catch (e: IllegalArgumentException) { println("window") }
    try { "abc".windowed(1, step = 0) } catch (e: IllegalArgumentException) { println("step") }
}

private fun caseStringRangeReplacement() {
    val s = "hello"
    val r = StringBuilder("XY")
    val a: String = s.replaceRange(startIndex = 1, endIndex = 3, replacement = r)
    val b: String = s.replaceRange(1..2, r)
    val c: String = s.removeRange(startIndex = 1, endIndex = 3)
    val d: String = s.removeRange(1..2)
    println(a); println(b); println(c); println(d)
    val cs: CharSequence = StringBuilder("hello")
    val e = cs.replaceRange(1, 3, r)
    val f = cs.replaceRange(1..2, r)
    val g = cs.removeRange(1, 3)
    val h = cs.removeRange(1..2)
    println("$e:${e is StringBuilder}"); println("$f:${f is StringBuilder}")
    println("$g:${g is StringBuilder}"); println("$h:${h is StringBuilder}")
    println(cs.removeRange(2, 2)); println(cs.replaceRange(2..1, "Z"))
    println("a😀b".replaceRange(1, 3, "X")); println("a😀b".removeRange(1..2))
    try { println(s.replaceRange(3, 1, r)) } catch(e: IndexOutOfBoundsException) { println(e.message) }
    try { println(s.removeRange(3, 1)) } catch(e: IndexOutOfBoundsException) { println(e.message) }
    try { println(s.replaceRange(-1, 0, r)) } catch(e: IndexOutOfBoundsException) { println("bad replace") }
    try { println(s.removeRange(0, 10)) } catch(e: NegativeArraySizeException) { println("bad remove capacity") }
    println(s.removeRange(9, 9))
}

fun main() {
    caseByteArrayDecodeToStringUtf8()
    println("[charsequence_zip_with_next_pairs]")
    caseCharSequenceZipWithNextPairs()
    println("[PrecompiledCharIndexOfAny]")
    casePrecompiledCharIndexOfAny()
    println("[charsequence_selector_extrema]")
    caseCharSequenceSelectorExtrema()
    println("[PrecompiledCharSequenceEndsWith]")
    casePrecompiledCharSequenceEndsWith()
    println("[char_sequence_prefix_overloads]")
    caseCharSequencePrefixOverloads()
    println("[charSequenceReversal]")
    caseCharSequenceReversal()
    println("[charsequence_single]")
    caseCharSequenceSingle()
    println("[kuu4734_text_callable_references_run_on_own_and_official_runtimes]")
    resultsKuu4734TextCallableReferencesRunOnOwnAndOfficialRuntimes.clear()
    caseKuu4734TextCallableReferencesRunOnOwnAndOfficialRuntimes()
    println("[charsequence_comparator_values]")
    caseCharSequenceComparatorValues()
    check(resultsKuu4734TextCallableReferencesRunOnOwnAndOfficialRuntimes == listOf(
        "[a, b]", "[A, B]", "[a, b]", "[cba]", "[true, false]",
        "[false, true]", "[[a, b]]", "[null]", "[1]", "[98, 99]",
        "[98, 99]", "he", "hel", "ABC", "a",
        "[x]", "[    x]", "[x]", "[12]", "  7",
        "a|ab", "true"
    ))
    println("[string_extension_format_does_not_capture_user_declaration]")
    resultsStringExtensionFormatDoesNotCaptureUserDeclaration.clear()
    caseStringExtensionFormatDoesNotCaptureUserDeclaration()
    println("[charsequence_selected_extrema]")
    caseCharSequenceSelectedExtrema()
    check(resultsStringExtensionFormatDoesNotCaptureUserDeclaration == listOf(
        "local:value:2"
    ))
    println("[ranged_text_encoding]")
    caseRangedTextEncoding()
    println("[string_builder_and_buffer_constructor_snapshots]")
    caseStringBuilderAndBufferConstructorSnapshots()
    println("[nullable_and_inline_text_references]")
    caseNullableAndInlineTextReferences()
    println("[charsequence_running_fold]")
    caseCharSequenceRunningFold()
    println("[replace_first_char_names_and_text]")
    caseReplaceFirstCharNamesAndText()
    println("[charsequence_with_index]")
    caseCharSequenceWithIndex()
    println("[own_stdlib_char_companion_surrogate_constants]")
    outputOwnStdlibCharCompanionSurrogateConstants.setLength(0)
    caseOwnStdlibCharCompanionSurrogateConstants()
    println("[charsequence_sum_of]")
    caseCharSequenceSumOf()
    check(outputOwnStdlibCharCompanionSurrogateConstants.toString() == listOf(
        "56319", "57343", "57343", "65535", "55296",
        "56320", "55296", "0", "16", "2",
        "true"
    ).joinToString("\n", postfix = "\n"))
    println("[explicit_char_string_plus_concatenates_and_preserves_scalar_controls]")
    outputExplicitCharStringPlusConcatenatesAndPreservesScalarControls.setLength(0)
    caseExplicitCharStringPlusConcatenatesAndPreservesScalarControls()
    check(outputExplicitCharStringPlusConcatenatesAndPreservesScalarControls.toString() == listOf(
        "abc", "abc", "abc", "LRabc", "abc",
        "null", "c", "_", "-1", "5",
        "3.0"
    ).joinToString("\n", postfix = "\n"))
    println("[inline_char_functions]")
    caseInlineCharFunctions()
    println("[charsequence_comparator_maximum]")
    caseCharSequenceComparatorMaximum()
    println("[file_extension_basenames]")
    caseFileExtensionBasenames()
    println("[file_resolve_paths]")
    caseFileResolvePaths()
    println("[string_range_replacement]")
    caseStringRangeReplacement()
    println("[char_conversion_and_categories]")
    caseCharConversionAndCategories()
    println("[charsequence_extrema]")
    caseCharSequenceExtrema()
    println("[locale_formatting]")
    println("[defaultLocaleFirstCharacterCasing]")
    caseDefaultLocaleFirstCharacterCasing()
    caseLocaleFormatting()
    println("[explicit_locale_casing]")
    caseExplicitLocaleCasing()
    println("[explicit_locale_titlecase]")
    caseExplicitLocaleTitlecase()
    println("[char_is_defined]")
    caseCharIsDefined()
    println("[owned_m18_concatenation_templates_and_evaluation_order]")
    caseOwnedM18ConcatenationTemplatesAndEvaluationOrder()
    println("[owned_m19_regex_boundaries_and_callbacks]")
    caseOwnedM19RegexBoundariesAndCallbacks()
    println("[owned_m19_builder_and_inline_text]")
    caseOwnedM19BuilderAndInlineText()
    println("[charsequence_comparator_minimum_bounds]")
    caseCharSequenceComparatorMinimumBounds()
    println("[owned_m19_regex_and_sequences]")
    caseOwnedM19RegexAndSequences()
    println("[charsequence_first_not_null]")
    caseCharSequenceFirstNotNull()
    println("[owned_m19_mutable_sequences_and_higher_order_variants]")
    caseOwnedM19MutableSequencesAndHigherOrderVariants()
    println("[charsequence_running_reduce]")
    caseCharSequenceRunningReduce()
    println("[owned_m19_builder_ranges_defaults_and_exceptions]")
    caseOwnedM19BuilderRangesDefaultsAndExceptions()
    println("[owned_m18_text_operations_unicode_and_defaults]")
    caseOwnedM18TextOperationsUnicodeAndDefaults()
    println("[charsequence_filter_destinations]")
    caseCharSequenceFilterDestinations()
    println("[owned_m18_string_numeric_conversions_and_failures]")
    caseOwnedM18StringNumericConversionsAndFailures()
    println("[owned_m18_string_mutation_templates_capture_and_escapes]")
    caseOwnedM18StringMutationTemplatesCaptureAndEscapes()
    println("[charsequence_mapping_destinations]")
    caseCharSequenceMappingDestinations()
    println("[owned_m18_templates_preserve_suspension_and_reified_captures]")
    caseOwnedM18TemplatesPreserveSuspensionAndReifiedCaptures()
    println("[named_code_point_string_constructor]")
    caseNamedCodePointStringConstructor()
    println("[catalog_text_length_provenance]")
    caseCatalogTextLengthProvenance()
}

private fun caseByteArrayDecodeToStringUtf8() {
    println(byteArrayOf(65, 66).decodeToString())
    println(byteArrayOf(0xE3.toByte(), 0x81.toByte(), 0x82.toByte()).decodeToString())
    println(byteArrayOf().decodeToString())
    val malformed = byteArrayOf(0xC3.toByte(), 0x28)
    println(malformed.decodeToString())
}

private fun caseNamedCodePointStringConstructor() {
    val cps = intArrayOf(65, 128512, 90)
    println(String(codePoints = cps, offset = 1, length = 1))
    println(String(codePoints = cps, offset = 0, length = 3))
}

private class CatalogLengthProbeBox(val value: Int)
private val CatalogLengthProbeBox.length: Int get() = value + 10

private fun catalogStringLength(value: String): Int = value.length
private fun catalogSequenceLength(value: CharSequence): Int = value.length

private fun caseCatalogTextLengthProvenance() {
    checkTextRuntime(catalogStringLength(""), "0")
    checkTextRuntime(catalogStringLength("a😀"), "3")
    checkTextRuntime(catalogSequenceLength("a😀"), "3")
    checkTextRuntime(catalogSequenceLength(StringBuilder("four")), "4")
    checkTextRuntime(CatalogLengthProbeBox(7).length, "17")
}
