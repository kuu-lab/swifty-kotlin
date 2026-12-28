// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the JVM official-runtime producer contract of runM11.
// DIFF_JVM_RUNTIME_PARITY: official-class

import java.nio.file.Path
import kotlin.io.path.Path
import kotlin.io.path.absolute
import kotlin.io.path.isRegularFile
import kotlin.io.path.notExists
import kotlin.io.path.exists
import kotlin.io.path.isDirectory
import kotlin.io.path.isSymbolicLink
import kotlin.coroutines.*
import kotlin.text.lastIndex
import kotlin.text.lastIndex as textLastIndex
import kotlin.text.compareTo
import kotlin.text.compareTo as compareText
import kotlin.text.lowercase
import kotlin.text.lowercase as rootLowercase

private fun caseStringComparisonThroughAlias() {
    println("É".compareText("é", ignoreCase = true))
    println("Z".compareText("a"))
    println("prefix".compareText("pre"))
    println("a".compareTo("b"))
    println("a" < "b")
    val pairs = listOf(
        "\uD801\uDC00" to "\uD801\uDC28",
        "\uD801\uDCB0" to "\uD801\uDCD8",
        "x\uD801\uDC00z" to "X\uD801\uDC28Z",
        "\uD801\uDC28" to "\uD801\uDC00",
        "\uD801" to "\uD801\uDC28",
        "\uD801\uDC00" to "A",
        "İ" to "i",
        "ß" to "SS",
        "abc" to "AB",
        "" to "abc"
    )
    for ((left, right) in pairs) {
        println("${left.compareText(right, ignoreCase = true)}:${left.compareText(right, ignoreCase = false)}")
    }
}

private class RegionObserved(val value: String): CharSequence {
    var lengths = 0
    var reads = 0
    override val length: Int get() { lengths++; return value.length }
    override fun get(index: Int): Char { reads++; return value[index] }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = this
    override fun toString(): String = "not-content"
}
private fun caseTextRegionMatches() {
    println("xab".regionMatches(thisOffset = 1, other = "abz", otherOffset = 0, length = 2))
    println("xaB".regionMatches(1, "abz", 0, 2)); println("xaB".regionMatches(1, "abz", 0, 2, true))
    println("İ".regionMatches(0, "i", 0, 1, true)); println("x😀".regionMatches(1, "😀z", 0, 2))
    println("ab".regionMatches(-1, "ab", 0, 0)); println("ab".regionMatches(2, "ab", 2, 0)); println("ab".regionMatches(3, "ab", 0, -1))
    println("ab".regionMatches(Int.MAX_VALUE, "ab", 0, -1)); println("ab".regionMatches(0, "ab", 0, Int.MIN_VALUE))
    val a: CharSequence = StringBuilder("xaB"); val b: CharSequence = StringBuilder("abz")
    println(a.regionMatches(1,b,0,2)); println(a.regionMatches(1,b,0,2,true))
    println(a.regionMatches(3,b,3,0)); println(a.regionMatches(4,b,0,-1)); println(a.regionMatches(0,b,-1,0)); println(a.regionMatches(0,b,0,Int.MIN_VALUE))
    val c: CharSequence = "ab"; val d: CharSequence = "ab"
    println(c.regionMatches(0,d,0,Int.MIN_VALUE)); println(c.regionMatches(0,d,0,2))
    val x = RegionObserved("abc"); val y = RegionObserved("abx")
    println(x.regionMatches(0,y,0,3)); println("${x.lengths}:${x.reads}:${y.lengths}:${y.reads}")
    val p = RegionObserved("abc"); val q = RegionObserved("abc")
    println(p.regionMatches(0,q,-1,0)); println("${p.lengths}:${p.reads}:${q.lengths}:${q.reads}")
}

private var m18TextOfficialOutput = ""
private fun observeM18TextOfficial(value: Any?) {
    val text = value.toString()
    m18TextOfficialOutput += text + "\n"
    println(text)
}

private class SingleBackwardSearchObserved(private var value: String, private val mode: Int): CharSequence {
    var trace = ""
    private var reads = 0
    override val length: Int get() {
        val result = value.length
        trace += "L${value.length};"
        if (reads++ == 0 && mode == 1) value += "z"
        if (reads > 1 && mode == 2) error("second length")
        return result
    }
    override fun get(index: Int): Char {
        trace += "G$index;"
        return value[index]
    }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = value.substring(startIndex, endIndex)
}

private fun caseM18TextOperationsUnicodeAndDefaults() {
    for (mode in 0..2) {
        val p = SingleBackwardSearchObserved("abc", mode)
        try { println(p.lastIndexOf('z', startIndex = 7)) }
        catch (e: IllegalStateException) { println(e.message) }
        println(p.trace)
    }
    val defaults = SingleBackwardSearchObserved("abc", 0)
    println(defaults.lastIndexOf('a'))
    println(defaults.trace)
    val text = "A😀界"; observeM18TextOfficial(text.length); observeM18TextOfficial(text.lastIndex)
    observeM18TextOfficial(text[1].code); observeM18TextOfficial(text[2].code); observeM18TextOfficial(text.get(3))
    for (c in "界A") { observeM18TextOfficial(c.code) }
    val sequence: CharSequence = "abc"; observeM18TextOfficial(sequence.length); observeM18TextOfficial(sequence[1]); observeM18TextOfficial(sequence.subSequence(1, 3))
    observeM18TextOfficial("hello".substring(1)); observeM18TextOfficial("hello".substring(endIndex = 4, startIndex = 1))
    observeM18TextOfficial("hello".take(2)); observeM18TextOfficial("hello".drop(2)); observeM18TextOfficial("hello".takeLast(2)); observeM18TextOfficial("hello".dropLast(2))
    observeM18TextOfficial("\u00a0\u202f hi \t".trim()); observeM18TextOfficial("xyhelloxy".trim('x', 'y'))
    observeM18TextOfficial("  hi ".trimStart()); observeM18TextOfficial(" hi  ".trimEnd())
    observeM18TextOfficial("\u00a0\u202f".isBlank()); observeM18TextOfficial("".isEmpty()); observeM18TextOfficial("x".isNotEmpty()); observeM18TextOfficial("x".isNotBlank())
    observeM18TextOfficial("Straße".uppercase()); observeM18TextOfficial("İΣ".lowercase()); observeM18TextOfficial("A😀B".reversed())
    observeM18TextOfficial("AbCd".startsWith("ab", ignoreCase = true)); observeM18TextOfficial("AbCd".endsWith('D', true))
    observeM18TextOfficial("AbCd".contains("BC", true)); observeM18TextOfficial("AbCd".indexOf("bc", ignoreCase = true))
    observeM18TextOfficial("abc".lastIndexOf("")); observeM18TextOfficial("ababa".lastIndexOf('a', startIndex = 3))
    observeM18TextOfficial("abc".replace("", "-")); observeM18TextOfficial("AaA".replace('a', 'x', true)); observeM18TextOfficial("AaA".replaceFirst("a", "x", true))
    observeM18TextOfficial("a,,".split(",")); observeM18TextOfficial("a;b,c".split(';', ',')); observeM18TextOfficial("a;b,c".split(*arrayOf(";", ","), limit = 2))
    observeM18TextOfficial("abc".split("")); observeM18TextOfficial("x".repeat(3)); observeM18TextOfficial("x".padStart(3, '0')); observeM18TextOfficial("x".padEnd(3))
    observeM18TextOfficial("a:b:c".substringBeforeLast(':')); observeM18TextOfficial("a:b:c".substringAfter(':')); observeM18TextOfficial("abc".substringBefore(':', "missing"))
    observeM18TextOfficial("<abc>".removePrefix("<")); observeM18TextOfficial("<abc>".removeSuffix(">")); observeM18TextOfficial("<abc>".removeSurrounding("<", ">"))
    observeM18TextOfficial("ab" < "ac"); observeM18TextOfficial("ABC".equals("abc", true)); observeM18TextOfficial("abc".compareTo("ABC", true))
    observeM18TextOfficial("".firstOrNull()); observeM18TextOfficial("abc".first()); observeM18TextOfficial("abc".last())
    val chars = "A界Z".toCharArray(1, 3); observeM18TextOfficial(chars.concatToString()); observeM18TextOfficial(chars.concatToString(0, 1))
    val missing: String? = null; observeM18TextOfficial(missing.orEmpty()); observeM18TextOfficial(missing.isNullOrEmpty()); observeM18TextOfficial(missing.isNullOrBlank()); observeM18TextOfficial(missing.toString())
}

private fun caseCharSequenceCharacterBoundaries() {
    val input: CharSequence = StringBuilder("Σ😀z")
    val starts: (CharSequence, Char, Boolean) -> Boolean = CharSequence::startsWith
    val ends: (Char, Boolean) -> Boolean = input::endsWith
    println(starts(input, 'ς', true))
    println(ends('Z', true))
    println(input.startsWith(char = 'Σ'))
    println(input.endsWith(char = 'z'))
    println("İ".startsWith(char = 'i', ignoreCase = true))
    println("😀".startsWith('\uD83D'))
    println("😀".endsWith('\uDE00'))
    println("".endsWith('x'))
}

private fun caseM18StringNumericConversionsAndFailures() {
    observeM18TextOfficial("7f".toByte(16)); observeM18TextOfficial("32767".toShort()); observeM18TextOfficial("ff".toInt(16)); observeM18TextOfficial("9223372036854775807".toLong())
    observeM18TextOfficial("１２".toInt()); observeM18TextOfficial("-0.5".toDouble()); observeM18TextOfficial("1.5".toFloat())
    observeM18TextOfficial("2147483648".toIntOrNull()); observeM18TextOfficial("bad".toLongOrNull()); observeM18TextOfficial("128".toByteOrNull()); observeM18TextOfficial("7fff".toShortOrNull(16))
    observeM18TextOfficial("NaN".toDoubleOrNull()); observeM18TextOfficial("bad".toFloatOrNull()); observeM18TextOfficial("TRUE".toBoolean()); observeM18TextOfficial("true".toBooleanStrict())
    observeM18TextOfficial("TRUE".toBooleanStrictOrNull()); val missing: String? = null; observeM18TextOfficial(missing.toBoolean())
    try { "1".toInt(1) } catch (e: IllegalArgumentException) { observeM18TextOfficial("radix") }
    try { "overflow".toInt() } catch (e: NumberFormatException) { observeM18TextOfficial("number") }
    try { "x".repeat(-1) } catch (e: IllegalArgumentException) { observeM18TextOfficial("repeat") }
    try { "x".take(-1) } catch (e: IllegalArgumentException) { observeM18TextOfficial("take") }
    try { observeM18TextOfficial("x"[1]) } catch (e: IndexOutOfBoundsException) { observeM18TextOfficial("index") }
    try { observeM18TextOfficial("x".substring(2)) } catch (e: IndexOutOfBoundsException) { observeM18TextOfficial("substring") }
    try { "x".split(",", limit = -1) } catch (e: IllegalArgumentException) { observeM18TextOfficial("limit") }
}

private fun caseUnsignedStringParsing() {
    println("+4294967295".toUInt())
    println("ffffffff".toUInt(radix = 16))
    println("4294967296".toUIntOrNull())
    println("100000000".toUIntOrNull(radix = 16))
    println("18446744073709551615".toULong())
    println("ffffffffffffffff".toULong(radix = 16))
    println("18446744073709551616".toULongOrNull())
    println("10000000000000000".toULongOrNull(radix = 16))
    println("255".toUByte())
    println("ff".toUByte(radix = 16))
    println("256".toUByteOrNull())
    println("100".toUByteOrNull(radix = 16))
    println("65535".toUShort())
    println("ffff".toUShort(radix = 16))
    println("65536".toUShortOrNull())
    println("10000".toUShortOrNull(radix = 16))
    println("-1".toUIntOrNull())
    println("+".toULongOrNull())
    println("a".toUByteOrNull(radix = 2))
    try {
        "x".toUInt()
        println("not rejected")
    } catch (expected: NumberFormatException) {
        println("number rejected")
    }
    try {
        "1".toULongOrNull(radix = 1)
        println("not rejected")
    } catch (expected: IllegalArgumentException) {
        println("radix rejected")
    }
}

private class M18MutationBox {
    var text = "A"
        get() { observeM18TextOfficial("get"); return field }
        set(value) { observeM18TextOfficial("set:$value"); field = value }
    fun fieldAdd(value: Any?) { fieldText += value }
    var fieldText = "F"
}
private fun m18MutationBox(value: M18MutationBox): M18MutationBox { observeM18TextOfficial("receiver"); return value }
private fun m18MutationRhs(value: M18MutationBox): Int { observeM18TextOfficial("rhs"); value.text = "changed"; return 2 }
private fun m18MutationEffect() { observeM18TextOfficial("unit") }
private fun m18MutationIndex(n: Int): Int { observeM18TextOfficial("index$n"); return n }
private fun m18MutationMutate(array: Array<String>): Boolean { array[0] = ";"; return false }
private fun m18MutationMutateChar(array: CharArray): Char { array[0] = 'y'; return 'z' }
private fun m18MutationMutateString(array: Array<String>): String { array[0] = ";"; return "|" }
private class M18ThrowingText { override fun toString(): String { throw IllegalStateException("render") } }
private class M18MutationPlus { operator fun plus(n: Int): String = "custom:$n" }
private fun m18MutationEarly(): String { return "before${return "early"}after" }
private fun m18MutationShort(flag: Boolean): String { return "${flag && (return "early")}" }
private fun m18MutationShortOr(flag: Boolean): String { return "${flag || (return "early")}" }
private fun m18MutationLoop(flag: Boolean): String {
    do { if (flag) break } while ("${return "early"}" == "x")
    return "done"
}
private fun m18MutationFromBody(): String { do { return "body" } while ("${throw IllegalStateException("bad")}" == "x") }
private fun m18MutationChoose(flag: Boolean): String {
    val value = when { flag -> "chosen"; ("${return "early"}" == "x") -> "bad"; else -> "bad" }
    return "when:$value"
}
private fun m18MutationChooseMulti(value: String): String {
    val result = when (value) { "a", "${return "early"}" -> "chosen"; else -> "bad" }
    return "multi:$result"
}
private fun caseM18StringMutationTemplatesCaptureAndEscapes() {
    var text = "x"; text += 1; text += null; text += m18MutationEffect(); observeM18TextOfficial(text)
    val box = M18MutationBox(); m18MutationBox(box).text += m18MutationRhs(box); observeM18TextOfficial(box.text)
    box.fieldAdd(3); observeM18TextOfficial(box.fieldText)
    val array = arrayOf("a"); array[0] += 2; observeM18TextOfficial(array[0])
    val list = mutableListOf("l"); list[0] += true; observeM18TextOfficial(list[0])
    val map = mutableMapOf(1 to "m"); map[1] += 3; map[2] += "x"; observeM18TextOfficial(map[1]); observeM18TextOfficial(map[2])
    var captured = "C"; val read = { captured += "!"; "$captured" }; observeM18TextOfficial(read()); observeM18TextOfficial(read())
    val obj = object { fun show(): String = "object:$captured" }; observeM18TextOfficial(obj.show())
    try { observeM18TextOfficial("${M18ThrowingText()}${m18MutationEffect()}") } catch (e: IllegalStateException) { observeM18TextOfficial(e.message) }
    try { observeM18TextOfficial("${throw IllegalStateException("throw")}bad") } catch (e: IllegalStateException) { observeM18TextOfficial(e.message) }
    observeM18TextOfficial(m18MutationEarly()); observeM18TextOfficial(m18MutationShort(false)); observeM18TextOfficial(m18MutationShort(true)); observeM18TextOfficial(m18MutationShortOr(true)); observeM18TextOfficial(m18MutationShortOr(false)); observeM18TextOfficial(m18MutationLoop(true)); observeM18TextOfficial(m18MutationLoop(false)); observeM18TextOfficial(m18MutationFromBody()); observeM18TextOfficial(m18MutationChoose(true)); observeM18TextOfficial(m18MutationChoose(false)); observeM18TextOfficial(m18MutationChooseMulti("a")); observeM18TextOfficial(m18MutationChooseMulti("b")); observeM18TextOfficial(M18MutationPlus() + 2)
    val any: Any? = "x"; observeM18TextOfficial("x".equals(any)); observeM18TextOfficial("x".equals(null)); observeM18TextOfficial("x".equals("x"))
    observeM18TextOfficial("hello".substring(endIndex = m18MutationIndex(4), startIndex = m18MutationIndex(1)))
    val delimiters = arrayOf(",")
    observeM18TextOfficial("a,b;c".split(*delimiters, ignoreCase = m18MutationMutate(delimiters)))
    observeM18TextOfficial("a,b;c".split(delimiters = arrayOf(";"), limit = 2))
    val named = arrayOf(",")
    observeM18TextOfficial("a,b;c".split(delimiters = named, ignoreCase = m18MutationMutate(named)))
    val chars = charArrayOf('x'); observeM18TextOfficial("xyz".trim(*chars, m18MutationMutateChar(chars)))
    val strings = arrayOf(","); observeM18TextOfficial("a,b;c|d".split(*strings, m18MutationMutateString(strings)))
}

private fun caseM18RawTemplatesAndUTF16() {
    val name = "界"; val n = 42
    observeM18TextOfficial("""
        hello $name
        value=${n + 1}
    """.trimIndent())
    observeM18TextOfficial("""|a
        |b=$n""".trimMargin())
    observeM18TextOfficial($$"""$name $$name $${n + 1}""")
    val high = "\uD83D"; val text = "${high}\uDE00"
    observeM18TextOfficial(high.length); observeM18TextOfficial(text.length); observeM18TextOfficial(text[0].code); observeM18TextOfficial(text[1].code)
    observeM18TextOfficial(text.uppercase()[0].code)
    observeM18TextOfficial("\u0000x".length); observeM18TextOfficial("${"\u0000"}x"[0].code)
    observeM18TextOfficial("${if (true) "yes" else "no"}")
    observeM18TextOfficial("quoted \"$name\"")
}

private class M18SuspendingText(val n: Int) {
    override fun toString(): String { observeM18TextOfficial("str$n"); return "T$n" }
}
private fun m18SuspensionMake(n: Int): M18SuspendingText { observeM18TextOfficial("arg$n"); return M18SuspendingText(n) }
private class M18SuspendingTextGate {
    var pending: Continuation<M18SuspendingText>? = null
    suspend fun await(): M18SuspendingText = suspendCoroutine { pending = it }
    fun release() { pending!!.resume(M18SuspendingText(2)) }
}
private inline fun <reified T> m18SuspensionRenderer(): (Any?) -> String = { "${T::class.simpleName}:${it is T}:$it" }
private fun caseM18TemplatesPreserveSuspensionAndReifiedCaptures() {
    val gate = M18SuspendingTextGate()
    val work: suspend () -> String = { "${m18SuspensionMake(1)}:${gate.await()}:${m18SuspensionMake(3)}" }
    work.startCoroutine(object: Continuation<String> {
        override val context: CoroutineContext = EmptyCoroutineContext
        override fun resumeWith(result: Result<String>) { observeM18TextOfficial(result.getOrThrow()) }
    })
    observeM18TextOfficial("paused"); gate.release()
    observeM18TextOfficial(m18SuspensionRenderer<UInt>()(4294967295u))
}

private fun <T> checkTextOfficial(actual: T, expected: String) {
    val rendered = actual.toString()
    check(rendered == expected) { "Expected [$expected], got [$rendered]" }
    println(rendered)
}

private val m19TextOutput = mutableListOf<String>()
private fun <T> observeM19TextOfficial(value: T) {
    val rendered = value.toString()
    m19TextOutput.add(rendered)
    println(rendered)
}

fun early(): Int { "abc".map { if (it == 'b') return 42; it }; return 0 }
private fun caseM19BuilderAndInlineText() {
    val b = StringBuilder("ab"); b.append(charArrayOf('界', 'Z')).append(42).append(true)
    observeM19TextOfficial(b); observeM19TextOfficial(b.length); b[0] = 'A'; observeM19TextOfficial(b[0])
    b.deleteRange(2, 99); b.insert(1, "!"); observeM19TextOfficial(b.reverse()); b.clear(); b.appendLine("x"); observeM19TextOfficial(b.length)
    observeM19TextOfficial(buildString { append("hello"); append('界'); append(42) })
    observeM19TextOfficial("abc".map { it.code }); observeM19TextOfficial("abc".mapIndexed { i, c -> i + c.code })
    observeM19TextOfficial("abc".filter { it != 'b' }); observeM19TextOfficial("abc".filterNot { it == 'b' })
    observeM19TextOfficial("abc".fold(0) { n, c -> n + c.code }); observeM19TextOfficial("abc".foldRight("") { c, n -> n + c })
    observeM19TextOfficial("abc".any { it == 'b' }); observeM19TextOfficial("abc".count { it != 'b' })
    observeM19TextOfficial("abc".takeWhile { it != 'c' }); observeM19TextOfficial("abc".dropWhile { it != 'b' })
    observeM19TextOfficial("abcd".windowed(2)); observeM19TextOfficial("abcde".chunked(2)); observeM19TextOfficial("abc".zipWithNext { a, b -> "" + a + b })
    observeM19TextOfficial(early())
}

private fun caseM19RegexAndSequences() {
    val r = Regex("(?<word>[a-z]+)([0-9]+)?", RegexOption.IGNORE_CASE)
    observeM19TextOfficial(r.pattern); observeM19TextOfficial(r.matches("ABC12")); observeM19TextOfficial(r.containsMatchIn("!ab!"))
    val m = r.find("!Ab12!")!!; observeM19TextOfficial(m.value); observeM19TextOfficial(m.range.first); observeM19TextOfficial(m.range.last)
    observeM19TextOfficial(m.groups["word"]!!.value); observeM19TextOfficial(m.groupValues); observeM19TextOfficial(m.groups[2]!!.value)
    observeM19TextOfficial(r.findAll("a1 b2").map { it.value }.toList())
    observeM19TextOfficial(Regex("[0-9]+").replace("a12b3") { "[${it.value}]" })
    observeM19TextOfficial("a12b3".replace(Regex("[0-9]+"), "!"))
    observeM19TextOfficial(",a,,".split(",".toRegex())); observeM19TextOfficial(Regex.escape("a.b"))
    observeM19TextOfficial(Regex("a").matchAt("ba", 0)); observeM19TextOfficial(Regex("a").matchAt("ba", 1)!!.value)
    for (m in Regex("").findAll("aa")) observeM19TextOfficial(m.range.first)
    observeM19TextOfficial(Regex("a").find("bb")); observeM19TextOfficial("ABC".matches(Regex("abc", RegexOption.IGNORE_CASE)))
}

fun effect() { observeM19TextOfficial("effect") }
fun input(n: Int): Int { observeM19TextOfficial("arg$n"); return n }
private class SingleForwardSearchObserved(private var value: String, private val mode: Int): CharSequence {
    var trace = ""
    private var reads = 0
    override val length: Int get() {
        trace += "L${value.length};"
        if (mode == 2 && reads++ > 0) error("second length")
        return value.length
    }
    override fun get(index: Int): Char {
        trace += "G$index;"
        val ch = value[index]
        if (mode == 1 && index == 0) value += "z"
        return ch
    }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = value.substring(startIndex, endIndex)
}

private fun caseM19BuilderRangesDefaultsAndExceptions() {
    for (mode in 0..2) {
        val observed = SingleForwardSearchObserved("abc", mode)
        try { println(observed.indexOf('z', startIndex = -1)) }
        catch (e: IllegalStateException) { println(e.message) }
        println(observed.trace)
    }
    val defaults = SingleForwardSearchObserved("abc", 0)
    println(defaults.indexOf('c'))
    println(defaults.trace)
    val special = StringBuilder("abc")
    observeM19TextOfficial(special.get(index = 0)); special.set(index = 0, value = 'A')
    observeM19TextOfficial(special.subSequence(startIndex = 0, endIndex = 2)); observeM19TextOfficial(special.substring(startIndex = 1))
    observeM19TextOfficial(special.indexOf(string = "B", startIndex = 0, ignoreCase = true)); observeM19TextOfficial(special.lastIndexOf('c'))
    observeM19TextOfficial(special.isNotEmpty()); observeM19TextOfficial(special.last()); observeM19TextOfficial(special.lastIndex)
    val chars = charArrayOf('A', 'B', 'C', 'D'); val nullable: CharArray? = chars
    val b = StringBuilder(2); b.append(nullable); observeM19TextOfficial(b)
    val any: Any? = chars; b.clear().append(any); observeM19TextOfficial(b.toString().startsWith("[C@"))
    b.clear().appendRange(chars, 1, 3).appendRange("wxyz", 1, 3); observeM19TextOfficial(b)
    b.insertRange(1, chars, 1, 3).insertRange(0, "wxyz", 2, 4); observeM19TextOfficial(b)
    b.setRange(0, 2, "!"); observeM19TextOfficial(b.substring(0, 3)); observeM19TextOfficial(b.indexOf("C")); observeM19TextOfficial(b.lastIndexOf("y"))
    b.clear().append(effect()); observeM19TextOfficial(b)
    b.clear().appendLine('A').appendLine(42).appendLine(); observeM19TextOfficial(b.toString().replace("\n", "/"))
    b.clear().appendCodePoint(0x1f600); observeM19TextOfficial(b); observeM19TextOfficial(b.length)
    b.clear().append("x"); b.setLength(3); observeM19TextOfficial(b[1].code); b.setLength(1); observeM19TextOfficial(b)
    try { val a: CharArray? = null; b.append(a) } catch (e: NullPointerException) { observeM19TextOfficial("nullarray") }
    try { b[9] = 'a' } catch (e: IndexOutOfBoundsException) { observeM19TextOfficial("set") }
    try { b.deleteAt(9) } catch (e: IndexOutOfBoundsException) { observeM19TextOfficial("delete") }
    try { b.appendRange(chars, 3, 2) } catch (e: IndexOutOfBoundsException) { observeM19TextOfficial("range") }
    observeM19TextOfficial(buildString(capacity = input(1), builderAction = { append('a'); append(length) }))
    try { buildString(-1) { append('x') } } catch (e: NegativeArraySizeException) { observeM19TextOfficial("capacity") }
}

fun limit(): Int { observeM19TextOfficial("limit"); return 2 }
fun input(): String { observeM19TextOfficial("input"); return "a,b,c" }
private class GenericContentEqualsObserved(
    private val label: String,
    private val value: String,
    private val log: StringBuilder,
    private val mode: Int = 0
) : CharSequence {
    private var reads = 0
    override val length: Int get() {
        reads++
        log.append("$label.length$reads;")
        if (mode == 1) error("length-stop")
        if (mode == 2 && reads == 2) return 1
        return value.length
    }
    override fun get(index: Int): Char {
        log.append("$label.get$index;")
        if (mode == 3 && index == 1) error("get-stop")
        return value[index]
    }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = value.subSequence(startIndex, endIndex)
    override fun toString(): String = "not-content"
}

private fun caseCharSequenceContentEqualsResolvesWithNullableReceiverAndIgnoreCase() {
    val nullableNull: String? = null
    val nullableA: String? = "abc"
    val nullableUpper: String? = "ABC"
    checkTextOfficial(nullableNull.contentEquals(null), "true")
    checkTextOfficial(nullableNull.contentEquals(nullableA), "false")
    checkTextOfficial(nullableA.contentEquals(null), "false")
    checkTextOfficial(nullableA.contentEquals(nullableUpper), "false")
    checkTextOfficial(nullableA.contentEquals(nullableUpper, true), "true")
    checkTextOfficial(nullableA.contentEquals(nullableUpper, false), "false")
    checkTextOfficial(sameText(StringBuilder("abc"), "abc"), "true")
    checkTextOfficial(sameText(StringBuilder("abc"), "abd"), "false")
    checkTextOfficial("".contentEquals(null), "false")
    checkTextOfficial("".contentEquals(""), "true")
    checkTextOfficial("abc".contentEquals("abcd", true), "false")
    checkTextOfficial("\uD801\uDC00".contentEquals("\uD801\uDC28", true), "true")
    checkTextOfficial("\uD801\uDC00".contentEquals("\uD801\uDC28", false), "false")
    val trace = StringBuilder()
    val identity: CharSequence? = GenericContentEqualsObserved("self", "abc", trace, 1)
    try { println(identity contentEquals identity) }
    catch (e: IllegalStateException) { println(e.message) }
    try { println(identity.contentEquals(identity, true)) }
    catch (e: IllegalStateException) { println(e.message) }
    println(trace.toString())
    trace.clear()
    val nullText: CharSequence? = null
    println(identity.contentEquals(nullText))
    println(nullText.contentEquals(identity, true))
    println(trace.toString())
    trace.clear()
    val left: CharSequence? = GenericContentEqualsObserved("L", "\u0130\uD83D\uDE03", trace)
    val right: CharSequence? = GenericContentEqualsObserved("R", "i\uD83D\uDE03", trace)
    println(left.contentEquals(right, true))
    println(trace.toString())
    trace.clear()
    val drift: CharSequence? = GenericContentEqualsObserved("L", "ab", trace, 2)
    val driftRight: CharSequence? = GenericContentEqualsObserved("R", "ax", trace)
    println(drift.contentEquals(driftRight))
    println(trace.toString())
    trace.clear()
    val failingLeft: CharSequence? = GenericContentEqualsObserved("L", "ab", trace, 3)
    val failingRight: CharSequence? = GenericContentEqualsObserved("R", "ab", trace)
    try { println(failingLeft.contentEquals(failingRight, false)) }
    catch (e: IllegalStateException) { println(e.message) }
    println(trace.toString())
    trace.clear()
    val stringLeft: CharSequence? = "ABC"
    val customRight: CharSequence? = GenericContentEqualsObserved("R", "abc", trace)
    println(stringLeft.contentEquals(customRight, true))
    println(trace.toString())
}

private class EqualityObserved(val value: String): CharSequence {
    var lengthReads = 0
    var indexed = 0
    override val length: Int get() { lengthReads++; return value.length }
    override fun get(index: Int): Char { indexed++; return value[index] }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = this
    override fun toString(): String = "not-content"
}
private fun caseStringContentEqualsOverload() {
    val a: CharSequence = StringBuilder("a😀")
    println("a😀".contentEquals(charSequence = a)); println("a😁".contentEquals(a))
    val b = java.lang.StringBuffer("ab")
    println("ab".contentEquals(charSequence = b as CharSequence)); println("a".contentEquals(b)); b.append("c"); println("abc".contentEquals(b))
    val c: CharSequence = b as CharSequence
    println("abc".contentEquals(charSequence = c))
    val x = EqualityObserved("abc"); println("abc".contentEquals(charSequence = x)); println("${x.lengthReads}:${x.indexed}")
    val y = EqualityObserved("axc"); println("abc".contentEquals(charSequence = y)); println("${y.lengthReads}:${y.indexed}")
    val z = EqualityObserved("ab"); println("abc".contentEquals(charSequence = z)); println("${z.lengthReads}:${z.indexed}")
    val n: CharSequence? = null
    println("a".contentEquals(n)); println(n.contentEquals(n)); println("A".contentEquals("a", ignoreCase = true))
}

private fun caseStringContentEqualsReferences() {
    val a: (CharSequence?) -> Boolean = "ab"::contentEquals
    val b: (CharSequence) -> Boolean = "ab"::contentEquals
    val c: (String, CharSequence) -> Boolean = String::contentEquals
    println(a(null)); println(a(StringBuilder("ab"))); println(b(StringBuilder("ab"))); println(c("ab", "ax"))
}

fun sameText(left: CharSequence, right: CharSequence?): Boolean = left contentEquals right

private fun caseIndexOfAnyResolvesOnExplicitCharSequenceReceiver() {
    val text: CharSequence = "Kotlin"
    checkTextOfficial(text.indexOfAny(charArrayOf('t', 'x'), 0, false), "2")
    checkTextOfficial(text.indexOfAny(charArrayOf('k'), 0, true), "0")
    checkTextOfficial("abc".indexOfAny(charArrayOf('x'), 0, false), "-1")
    checkTextOfficial("abc".indexOfAny(charArrayOf('a'), 5, false), "-1")
    checkTextOfficial("abc".indexOfAny(charArrayOf('B'), 0, true), "1")
    checkTextOfficial(text.indexOfAny(listOf("lin", "zz"), 0, false), "3")
    checkTextOfficial(text.indexOfAny(listOf("ko"), 0, true), "0")
    checkTextOfficial("abc".indexOfAny(listOf("x", "bc"), 0, false), "1")
    checkTextOfficial("abc".indexOfAny(listOf(""), 2, false), "2")
    checkTextOfficial("abc".indexOfAny(listOf("a"), 5, false), "-1")
}

var messages = 0
fun message(): Any { messages++; return "lazy null check" }
private fun caseCheckNotNullVariants() {
    val value: String? = "value"
    println(checkNotNull(value).length)
    println(checkNotNull(value) { message() }.length)
    println(messages)
    try { checkNotNull(null as String?) }
    catch (failure: IllegalStateException) { println(failure.message) }
    try { checkNotNull(null as String?) { message() } }
    catch (failure: IllegalStateException) { println(failure.message) }
    println(messages)
}

private class IndexedAffixText(private val value: String) : CharSequence {
    var slices = 0
    override val length: Int get() = value.length
    override fun get(index: Int): Char = value[index]
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence {
        slices++
        return value.substring(startIndex, endIndex)
    }
    override fun toString(): String = "not the indexed text"
}

private fun caseStringAndCharSequenceRemoveAffixes() {
    val text = "A😀B"
    val prefix = String::removePrefix
    val suffix = text::removeSuffix
    val seq: CharSequence = IndexedAffixText("<😀>")
    val probe = seq as IndexedAffixText
    println(prefix(text, IndexedAffixText("A")))
    println(suffix(IndexedAffixText("B")))
    println(text.removeSurrounding(IndexedAffixText("A"), IndexedAffixText("B")))
    println(text.removePrefix("x") === text)
    println("aba".removeSurrounding("ab", "ba"))
    println("abab".removeSurrounding("ab").length)
    println(seq.removePrefix("<"))
    println(seq.removeSuffix(">"))
    println(seq.removeSurrounding("<", ">"))
    println(seq.removeSurrounding("?"))
    println(seq.removePrefix("?"))
    println(seq.removeSuffix("?"))
    println(probe.slices)
}

private class BackwardCharSearchObserved(private var value: String, private val mode: Int): CharSequence {
    var trace = ""
    override val length: Int get() {
        trace += "L${value.length};"
        return value.length
    }
    override fun get(index: Int): Char {
        trace += "G$index;"
        val ch = value[index]
        if (mode == 1) value += "z"
        if (mode == 2 && index == 1) error("read")
        return ch
    }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = value.substring(startIndex, endIndex)
}

private fun caseLastIndexOfAnyResolvesOnExplicitCharSequenceReceiver() {
    for (mode in 0..2) {
        val observed = BackwardCharSearchObserved("abc", mode)
        try { println(observed.lastIndexOfAny(charArrayOf('x', 'a'), 5, false)) }
        catch (e: IllegalStateException) { println(e.message) }
        println(observed.trace)
    }
    val emptyNeedles = BackwardCharSearchObserved("abc", 0)
    println(emptyNeedles.lastIndexOfAny(charArrayOf(), 5, false))
    println(emptyNeedles.trace)
    val text: CharSequence = "Kotlin"
    checkTextOfficial(text.lastIndexOfAny(charArrayOf('t', 'o'), 5, false), "2")
    checkTextOfficial(text.lastIndexOfAny(listOf("ot", "li"), 5, false), "3")
}

private class ForwardCharSearchObserved(private var value: String, private val mode: Int): CharSequence {
    var trace = ""
    private var lengthReads = 0
    override val length: Int get() {
        trace += "L${value.length};"
        if (mode == 2 && lengthReads++ > 0) error("second length")
        return value.length
    }
    override fun get(index: Int): Char {
        trace += "G$index;"
        val ch = value[index]
        if (mode == 1 && index == 0) value += "z"
        return ch
    }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = value.substring(startIndex, endIndex)
}

private fun caseFindAnyOfAndFindLastAnyOfMatchKotlinRuntime() {
    for (mode in 0..2) {
        val observed = ForwardCharSearchObserved("abc", mode)
        try { println(observed.indexOfAny(charArrayOf('x', 'z'), -1, false)) }
        catch (e: IllegalStateException) { println(e.message) }
        println(observed.trace)
    }
    val emptyNeedles = ForwardCharSearchObserved("abc", 0)
    println(emptyNeedles.indexOfAny(charArrayOf(), -1, false))
    println(emptyNeedles.trace)
    val text = "こんにちは世界こんにちは"
    val needles = listOf("世界", "こんにちは")
    checkTextOfficial(text.indexOfAny(charArrayOf('世', '界')), "5")
    checkTextOfficial(text.lastIndexOfAny(charArrayOf('世', '界')), "6")
    checkTextOfficial(text.indexOfAny(needles), "0")
    checkTextOfficial(text.lastIndexOfAny(needles), "7")
    checkTextOfficial(text.findAnyOf(needles), "(0, こんにちは)")
    checkTextOfficial(text.findLastAnyOf(needles), "(7, こんにちは)")
    checkTextOfficial("abc".findAnyOf(listOf("x", "bc"), startIndex = 0), "(1, bc)")
    checkTextOfficial("abc".findAnyOf(listOf("ABC"), ignoreCase = true), "(0, ABC)")
    checkTextOfficial("abc".findLastAnyOf(listOf("b", "C"), ignoreCase = true), "(2, C)")
    checkTextOfficial("abc".findLastAnyOf(listOf("a"), startIndex = 2, ignoreCase = false), "(0, a)")
    val repeated: CharSequence = "abABab"
    println(repeated.indexOfAny(charArrayOf('B'), startIndex = 1, ignoreCase = true))
    println(repeated.lastIndexOfAny(listOf("AB"), ignoreCase = true))
    println(repeated.findAnyOf(listOf("AB"), startIndex = 1, ignoreCase = true))
    println(repeated.findLastAnyOf(listOf("ab"), startIndex = 3, ignoreCase = true))
}

private fun caseJavaLangStringExposesJDKStaticAndInstanceMembers() {
    checkTextOfficial(java.lang.String.valueOf(5), "5")
    checkTextOfficial(java.lang.String.valueOf(true), "true")
    checkTextOfficial(java.lang.String.valueOf("text"), "text")
    checkTextOfficial(java.lang.String.valueOf(charArrayOf('a', 'b')), "ab")
    checkTextOfficial(java.lang.String.join("-", "a", "b"), "a-b")
    checkTextOfficial(java.lang.String.join("-", listOf("x", "y")), "x-y")
    checkTextOfficial(java.lang.String.format("%s:%d", "item", 3), "item:3")
    checkTextOfficial(java.lang.String.copyValueOf(charArrayOf('c', 'd')), "cd")
    checkTextOfficial(java.lang.String.copyValueOf(charArrayOf('x', 'y', 'z'), 1, 2), "yz")
    val destination = charArrayOf('?', '?', '?', '?', '?')
    java.lang.String("abc").getChars(0, 3, destination, 1)
    checkTextOfficial(destination.concatToString(), "?abc?")
    checkTextOfficial(java.lang.String("abc").contentEquals("abc"), "true")
    checkTextOfficial(java.lang.String("abc").regionMatches(1, "bc", 0, 2), "true")
    val kotlinString: String = "kotlin"
    checkTextOfficial(kotlinString.length, "6")
}

private fun observeCopiedCharacters(a: CharArray) {
    var i = 0
    while (i < a.size) { print(a[i].code); print(','); i++ }
    println()
}
private fun caseStringToCharArrayDestination() {
    val a = charArrayOf('x','x','x','x','x')
    val r = "a😀b".toCharArray(destination = a, destinationOffset = 1, startIndex = 1, endIndex = 3)
    println(r === a); observeCopiedCharacters(a)
    val b = charArrayOf('x','x','x')
    println("ab".toCharArray(b) === b); observeCopiedCharacters(b)
    val c = charArrayOf('x','x','x')
    "z".toCharArray(c, destinationOffset = 2); observeCopiedCharacters(c)
    val d = charArrayOf('x','x')
    println("ab".toCharArray(d, 2, 2, 2) === d); observeCopiedCharacters(d)
    try { "ab".toCharArray(d, startIndex = -1) } catch(e: IndexOutOfBoundsException) { println("source bounds") }; observeCopiedCharacters(d)
    try { "ab".toCharArray(d, destinationOffset = 1) } catch(e: IndexOutOfBoundsException) { println("destination bounds") }; observeCopiedCharacters(d)
    try { "ab".toCharArray(d, startIndex = 2, endIndex = 1) } catch(e: IndexOutOfBoundsException) { println("reversed") }; observeCopiedCharacters(d)
    observeCopiedCharacters("abc".toCharArray()); observeCopiedCharacters("abc".toCharArray(1, 3))
}

private fun caseJvmCharSurrogatesAndCaseMapping() {
    println('\uD800'.isHighSurrogate())
    println('\uDC00'.isLowSurrogate())
    println('\uD800'.isLowSurrogate())
    println('A'.lowercaseChar())
    println('a'.uppercase())
    println('A'.lowercase())
    println('ß'.uppercase())
    println('İ'.lowercase())
}

private fun caseIndexedTextSlices() {
    val text = "A🌙界!"
    val sequence: CharSequence = StringBuilder("abcδ")
    println(text.slice(indices = 1..3))
    println(text.substring(range = 1..2))
    println(text.slice(indices = 12..11).length)
    println(sequence.slice(indices = listOf(3, 0, 3, 2)))
    println(sequence.slice(indices = emptyList()).length)
}

private fun caseKuu2911StringSliceAndCodePointAt() {
    checkTextOfficial("kotlin".slice(0..2), "kot")
    checkTextOfficial("kotlin".slice(listOf(0, 2)), "kt")
    checkTextOfficial("a".codePointAt(0), "97")
}

private fun caseStringCompanionFormatSnapshotsSpreadArraysBeforeLaterArguments() {
    val values = arrayOf<Any?>("first", "second")
    fun mutateAndReturn(): String {
        values[0] = "mutated"
        values[1] = "changed"
        return "tail"
    }
    checkTextOfficial(String.format("%s|%s|%s", *values, mutateAndReturn()), "first|second|tail")
    checkTextOfficial(values.contentToString(), "[mutated, changed]")
    val localeValues = arrayOf<Any?>("before", 7)
    println(String.format(java.util.Locale.ROOT, "%s:%d", *localeValues))
    println(String.format(java.util.Locale.ROOT, "literal"))
    println(String.format("%s", null as Any?))
}

class Box {
    companion object {
        fun format(format: String, vararg args: Any?): String =
            "companion-user:" + format + ":" + args.size
    }
}

fun format(format: String, vararg args: Any?): String =
    "top-level-user:" + format + ":" + args.size

private fun caseStringCompanionFormatDoesNotCaptureUserFormatFunctions() {
    checkTextOfficial(Box.format("%s", "ignored"), "companion-user:%s:1")
    checkTextOfficial(format("%d", "ignored"), "top-level-user:%d:1")
    checkTextOfficial(String.format("%s", "stdlib"), "stdlib")
}

private fun String.lowercase(label: String): String = label + this
private fun caseRootStringCasing() {
    val upper: (String) -> String = String::uppercase
    val lower: () -> String = "İΣ"::rootLowercase
    val missing: String? = null
    println("straße".uppercase())
    println("İΣ".lowercase())
    println(upper("iı"))
    println(lower())
    println(missing?.uppercase())
    println("".lowercase().length)
    println("x".lowercase("local:"))
    println(("i" as java.lang.String).toUpperCase(java.util.Locale.ROOT))
    println(("I" as java.lang.String).toLowerCase(java.util.Locale.ROOT))
}

private fun caseUtf8TextEncoding() {
    val text = "A🌙界!"
    println(text.encodeToByteArray().decodeToString())
    println(text.encodeToByteArray(startIndex = 3).decodeToString())
    println(text.encodeToByteArray(endIndex = 1).decodeToString())
    println(text.encodeToByteArray(startIndex = 1, endIndex = 3, throwOnInvalidSequence = true).decodeToString())
    println("".encodeToByteArray().decodeToString().length)
}

private fun caseKotlinStringInternUsesJDKMethod() {
    val builder = StringBuilder()
    builder.append("he")
    builder.append("llo")
    val a = builder.toString()
    checkTextOfficial(a.intern() === "hello", "true")
    checkTextOfficial("already".intern() === "already", "true")
}

private var templateTrace = ""
private class TemplateRender {
    override fun toString(): String {
        templateTrace += "render;"
        return "head"
    }
}
private fun templatePart(): String {
    templateTrace += "part;"
    return "tail"
}
private fun renderTemplateTry(shouldThrow: Boolean): String {
    return "prefix:${TemplateRender()}:${try {
        templateTrace += "try;"
        if (shouldThrow) throw IllegalStateException("ordinary")
        "normal"
    } catch (problem: IllegalStateException) {
        templateTrace += "catch;"
        "caught"
    } finally {
        templateTrace += "finally;"
    }}:${templatePart()}"
}
private fun caseTemplateTryPreservesPrefixAndEvaluationOrder() {
    println(renderTemplateTry(true))
    println(templateTrace)
    templateTrace = ""
    println(renderTemplateTry(false))
    println(templateTrace)
}

private class ObservedRepeatSequence(private val size: Int) : CharSequence {
    val trace = mutableListOf<String>()
    private var counter = 0
    override val length: Int
        get() { trace.add("length"); return size }
    override fun get(index: Int): Char {
        trace.add("get:$index")
        return ('a'.code + counter++).toChar()
    }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = error("unexpected")
    override fun toString(): String {
        trace.add("toString")
        return "snapshot"
    }
}

private fun caseCharSequenceRepeat() {
    val text: CharSequence = StringBuilder("α🌙")
    println(text.repeat(n = 2))
    println(text.repeat(n = 1))
    println(text.repeat(n = 0).length)
    println(try { text.repeat(n = -2); "unexpected" } catch (e: IllegalArgumentException) { e.message })
    for (size in 0..2) {
        for (count in 0..3) {
            val source = ObservedRepeatSequence(size)
            println("$size:$count:${source.repeat(count)}:${source.trace}")
        }
    }
    val negative = ObservedRepeatSequence(1)
    try {
        negative.repeat(-1)
    } catch (e: IllegalArgumentException) {
        println("${e.message}:${negative.trace}")
    }
}

private fun caseDeclaredCharSequenceLastIndex() {
    val sequence: CharSequence = StringBuilder("a😀")
    println("[char_sequence_last_index] " + sequence.lastIndex + ":" + "".lastIndex)
    var visits = 0
    fun read(value: CharSequence?): CharSequence? {
        visits++
        return value
    }
    println("[char_sequence_last_index_safe] " + read(sequence)?.textLastIndex + ":" + read(null)?.textLastIndex + ":" + visits)
    fun String.lastIndex(): Int = 87
    println("[char_sequence_last_index_local] " + "abc".lastIndex())
}

private class SliceIndices(val values: List<Int>): Iterable<Int> {
    var reads = 0
    override fun iterator(): Iterator<Int> { reads++; return values.iterator() }
}
private class SliceTarget(val value: String): CharSequence {
    var slices = 0
    var reads = 0
    override val length: Int get() = value.length
    override fun get(index: Int): Char { reads++; return value[index] }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence {
        slices++
        val result = StringBuilder(); var i = startIndex
        while(i < endIndex) { result.append(value[i]); i++ }
        return result.toString()
    }
    override fun toString(): String = "not-content"
}
private fun caseTextIndexedSlice() {
    val target: CharSequence = StringBuilder("abcd")
    val a = target.slice(indices = listOf(3, 0, 2, 3)); println(a); println(a is StringBuilder)
    if(a is StringBuilder) println(a.capacity())
    val b = target.slice(emptyList<Int>()); println(b.length); println(b is String)
    val indices = SliceIndices(listOf(2,0,2)); val c = target.slice(indices); println(c); println(indices.reads); println(c is StringBuilder)
    if(c is StringBuilder) println(c.capacity())
    val emptyIndices = SliceIndices(emptyList<Int>()); val d = target.slice(emptyIndices); println(d.length); println(d is StringBuilder); println(emptyIndices.reads)
    val e: String = "abcd".slice(listOf(2,0,2)); println(e)
    val f = SliceTarget("abcd"); println(f.slice(1..2)); println("${f.slices}:${f.reads}"); println(f.slice(5..4).length); println("${f.slices}:${f.reads}")
    println(f.slice(listOf(1,1,0))); println("${f.slices}:${f.reads}")
    val emoji: CharSequence = "😀"; println(emoji.slice(0..0)[0].code); println(emoji.slice(listOf(1))[0].code)
    try { target.slice(0..4) } catch(x: IndexOutOfBoundsException) { println("range bounds") }
    try { target.slice(listOf(-1)) } catch(x: IndexOutOfBoundsException) { println("index bounds") }
    println("abcd".slice(1..2))
}

private fun caseCharSequenceRangeSlices() {
    val receiver: CharSequence = StringBuilder("abcdef")
    val missing: CharSequence? = null
    val range = 1..3
    println(receiver.substring(range = range))
    println(receiver.subSequence(range = range))
    println(receiver.substring(2 until 2))
    println(missing?.subSequence(range))
    println(lexicalRangeSlice(receiver, range))
}
private fun lexicalRangeSlice(receiver: CharSequence, range: IntRange): String {
    fun CharSequence.substring(range: IntRange): String = "local:" + range.first
    return receiver.substring(range)
}

private val officialCharSequenceResults = mutableListOf<String>()

private fun <T> observeCharSequenceOfficial(actual: T) {
    val text = actual.toString()
    officialCharSequenceResults.add(text)
    println(text)
}

class Word(private val text: String) : CharSequence {
    override val length: Int get() = text.length
    override fun get(index: Int): Char = text[index]
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence =
        text.substring(startIndex, endIndex)
}
fun inspect(value: CharSequence) {
    observeCharSequenceOfficial(value.length)
    observeCharSequenceOfficial(value[1])
    observeCharSequenceOfficial(value.subSequence(1, 3))
    val slice: CharSequence = value.subSequence(1, 3)
    observeCharSequenceOfficial(slice.length)
    observeCharSequenceOfficial(slice[0])
}
private fun caseM11CharSequenceSourceImplementationDispatch() {
    observeCharSequenceOfficial(Word("abc").length)
    inspect(Word("abc"))
    inspect("xyz")
    inspect(StringBuilder("123"))
}

interface Indirect : CharSequence {
    override val length: Int
    override fun get(index: Int): Char
}
class TransitiveWord(private val text: String) : Indirect {
    override val length: Int get() = text.length
    override fun get(index: Int): Char = text[index]
    fun get(index: Long): Char = 'x'
    fun length(offset: Int): Int = length + offset
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence =
        text.substring(startIndex, endIndex)
}
fun inspectTransitive(value: CharSequence) {
    observeCharSequenceOfficial(value.length)
    observeCharSequenceOfficial(value[1])
}
private fun caseM11CharSequenceTransitiveSourceImplementationDispatch() {
    val word = TransitiveWord("abc")
    inspectTransitive(word)
    observeCharSequenceOfficial(word.get(0L))
    observeCharSequenceOfficial(word.length(2))
}

private fun selectedLocalMin(source: CharSequence, order: Comparator<Char>): Char {
    fun CharSequence.minWith(comparator: Comparator<Char>): Char = 'z'
    return source.minWith(order)
}

private fun caseCharSequenceComparatorMinimum() {
    val narrow = Comparator<Char> { a, b -> b.compareTo(a) }
    val wide = Comparator<Any> { a, b -> (a as Char).code.compareTo((b as Char).code) }
    val source: CharSequence = "cab"
    val empty: CharSequence = ""
    val absent: CharSequence? = null
    println(source.minWith(narrow))
    println(source.minWithOrNull(wide))
    println("cab".minWith(wide))
    println(empty.minWithOrNull(narrow))
    println(absent?.minWith(wide))
    println(selectedLocalMin(source, narrow))
}

private fun describeOfficialPath(path: Path): String = "${path.absolute()}|${path.notExists()}|${path.isRegularFile()}"

private fun caseOfficialPathFactoriesAndQueries() {
    val rows = mutableListOf<String>()
    fun observe(path: Path) {
        val text = describeOfficialPath(path)
        println(text)
        rows.add(text)
    }
    observe(Path("/tmp"))
    observe(Path("/etc/hosts"))
    observe(Path("/tmp/kswiftk-kuu4529-missing"))
    check(rows == listOf(
        "/tmp|false|false",
        "/etc/hosts|false|true",
        "/tmp/kswiftk-kuu4529-missing|true|false"
    ))
    for (path in listOf(Path("/tmp"), Path("/etc/hosts"), Path("/tmp/kswiftk-kuu4529-missing"))) {
        println("${path.exists()}:${path.isDirectory()}:${path.isSymbolicLink()}")
    }
    val options = arrayOf(java.nio.file.LinkOption.NOFOLLOW_LINKS)
    println("${Path("/tmp").exists(*options)}:${Path("/tmp").isDirectory(*options)}")
}

private fun caseCommonStringEdges() {
    println("alpha".commonPrefixWith("ALPINE", ignoreCase = true))
    println("alpha".commonSuffixWith("SOPHA", ignoreCase = true))
    println("x😀".commonPrefixWith("x😁").length)
    println("a🈀".commonSuffixWith("b😀").length)
    println("ab😀".commonPrefixWith("ab😀c"))
    println("😀ab".commonSuffixWith("c😀ab"))
    println("".commonPrefixWith("hello").length)
    println("".commonSuffixWith("hello").length)
    val s: CharSequence = StringBuilder("AbCd")
    val t: CharSequence = StringBuilder("aBCx")
    println(s.commonPrefixWith(t, ignoreCase = true))
    println(s.commonSuffixWith(StringBuilder("xCD"), true))
    println(s.commonPrefixWith(t))
    println("\uD800".commonPrefixWith("\uD800").length)
    println("\uDC00".commonSuffixWith("\uDC00").length)
    println("İx".commonPrefixWith("ix", true))
}

private class ObservedCommonStringEdges(val value: String): CharSequence {
    var lengthReads = 0
    var gets = 0
    var slices = 0
    override val length: Int get() { lengthReads++; return value.length }
    override fun get(index: Int): Char { gets++; return value[index] }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence { slices++; val result = StringBuilder(); var i = startIndex; while (i < endIndex) { result.append(value[i]); i++ }; return result.toString() }
    override fun toString(): String = value
}
private fun caseObservedCommonStringEdges() {
    val p = ObservedCommonStringEdges("x😀A")
    val q = ObservedCommonStringEdges("x😁B")
    println(p.commonPrefixWith(q))
    println("${p.lengthReads}:${p.gets}:${p.slices}:${q.lengthReads}:${q.gets}:${q.slices}")
    val a = ObservedCommonStringEdges("A😀x")
    val b = ObservedCommonStringEdges("B😁x")
    println(a.commonSuffixWith(b))
    println("${a.lengthReads}:${a.gets}:${a.slices}:${b.lengthReads}:${b.gets}:${b.slices}")
    val empty = ObservedCommonStringEdges("")
    val one = ObservedCommonStringEdges("x")
    println(empty.commonPrefixWith(one))
    println("${empty.lengthReads}:${empty.gets}:${empty.slices}:${one.lengthReads}:${one.gets}:${one.slices}")
    println("😀".hasSurrogatePairAt(0))
    println("😀".hasSurrogatePairAt(1))
    println("😀".hasSurrogatePairAt(-1))
    println("x".hasSurrogatePairAt(0))
}

fun main() {
    println("[common_string_edges]")
    caseCommonStringEdges()
    caseObservedCommonStringEdges()
    caseDeclaredCharSequenceLastIndex()
    println("[char_sequence_range_slices]")
    caseCharSequenceRangeSlices()
    println("[text_indexed_slice]")
    caseTextIndexedSlice()
    println("[templateTryPreservesPrefixAndEvaluationOrder]")
    caseTemplateTryPreservesPrefixAndEvaluationOrder()
    println("[stringComparisonThroughAlias]")
    caseStringComparisonThroughAlias()
    println("[text_region_matches]")
    caseTextRegionMatches()
    println("[char_sequence_comparator_minimum]")
    caseCharSequenceComparatorMinimum()
    println("[m19BuilderAndInlineText]")
    m19TextOutput.clear()
    caseM19BuilderAndInlineText()
    check(m19TextOutput.joinToString(separator = "\n", postfix = "\n") == "ab界Z42true\n10\nA\nb!A\n2\nhello界42\n[97, 98, 99]\n[97, 99, 101]\nac\nac\n294\ncba\ntrue\n2\nab\nbc\n[ab, bc, cd]\n[ab, cd, e]\n[ab, bc]\n42\n")
    println("[m19RegexAndSequences]")
    m19TextOutput.clear()
    caseM19RegexAndSequences()
    check(m19TextOutput.joinToString(separator = "\n", postfix = "\n") == "(?<word>[a-z]+)([0-9]+)?\ntrue\ntrue\nAb12\n1\n4\nAb\n[Ab12, Ab, 12]\n12\n[a1, b2]\na[12]b[3]\na!b!\n[, a, , ]\n\\Qa.b\\E\nnull\na\n0\n1\n2\nnull\ntrue\n")
    println("[m19BuilderRangesDefaultsAndExceptions]")
    m19TextOutput.clear()
    caseM19BuilderRangesDefaultsAndExceptions()
    check(m19TextOutput.joinToString(separator = "\n", postfix = "\n") == "a\nAb\nbc\n1\n2\ntrue\nc\n2\nABCD\ntrue\nBCxy\nyzBBCCxy\n!BB\n3\n6\neffect\nkotlin.Unit\nA/42//\n😀\n2\n0\nx\nnullarray\nset\ndelete\nrange\narg1\na1\ncapacity\n")
    println("[charSequenceContentEqualsResolvesWithNullableReceiverAndIgnoreCase]")
    caseCharSequenceContentEqualsResolvesWithNullableReceiverAndIgnoreCase()
    println("[string_content_equals_overload]")
    caseStringContentEqualsOverload()
    caseStringContentEqualsReferences()
    println("[indexOfAnyResolvesOnExplicitCharSequenceReceiver]")
    caseIndexOfAnyResolvesOnExplicitCharSequenceReceiver()
    println("[m18_text_operations_unicode_and_defaults]")
    m18TextOfficialOutput = ""
    caseM18TextOperationsUnicodeAndDefaults()
    check(m18TextOfficialOutput == listOf(
        "4", "3", "55357", "56832", "界",
        "30028", "65", "3", "b", "bc",
        "ello", "ell", "he", "llo", "lo",
        "hel", "hi", "hello", "hi ", " hi",
        "true", "true", "true", "true", "STRASSE",
        "i̇ς", "B😀A", "true", "true", "true",
        "1", "2", "2", "-a-b-c-", "xxx",
        "xaA", "[a, , ]", "[a, b, c]", "[a, b,c]", "[, a, b, c, ]",
        "xxx", "00x", "x  ", "a:b", "b:c",
        "missing", "abc>", "<abc", "abc", "true",
        "true", "0", "null", "a", "c",
        "界Z", "界", "", "true", "true",
        "null"
    ).joinToString("\n", postfix = "\n"))
    println("[charSequenceCharacterBoundaries]")
    caseCharSequenceCharacterBoundaries()
    println("[m18_string_numeric_conversions_and_failures]")
    m18TextOfficialOutput = ""
    caseM18StringNumericConversionsAndFailures()
    check(m18TextOfficialOutput == listOf(
        "127", "32767", "255", "9223372036854775807", "12",
        "-0.5", "1.5", "null", "null", "null",
        "32767", "NaN", "null", "true", "true",
        "null", "false", "radix", "number", "repeat",
        "take", "index", "substring", "limit"
    ).joinToString("\n", postfix = "\n"))
    println("[unsigned_string_parsing]")
    caseUnsignedStringParsing()
    println("[m18_string_mutation_templates_capture_and_escapes]")
    m18TextOfficialOutput = ""
    caseM18StringMutationTemplatesCaptureAndEscapes()
    check(m18TextOfficialOutput == listOf(
        "unit", "x1nullkotlin.Unit", "receiver", "get", "rhs",
        "set:changed", "set:A2", "get", "A2", "F3",
        "a2", "ltrue", "m3", "nullx", "C!",
        "C!!", "object:C!!", "render", "throw", "early",
        "false", "early", "true", "early", "done",
        "early", "body", "when:chosen", "early", "multi:chosen",
        "early", "custom:2", "true", "false", "true",
        "index4", "index1", "ell", "[a, b;c]", "[a,b, c]",
        "[a, b;c]", "x", "[a, b;c, d]"
    ).joinToString("\n", postfix = "\n"))
    println("[m18_raw_templates_and_utf16]")
    m18TextOfficialOutput = ""
    caseM18RawTemplatesAndUTF16()
    check(m18TextOfficialOutput == listOf(
        "hello 界", "value=43", "a", "b=42", "\$name 界 43",
        "1", "2", "55357", "56832", "55357",
        "2", "0", "yes", "quoted \"界\""
    ).joinToString("\n", postfix = "\n"))
    println("[m18_templates_preserve_suspension_and_reified_captures]")
    m18TextOfficialOutput = ""
    caseM18TemplatesPreserveSuspensionAndReifiedCaptures()
    check(m18TextOfficialOutput == listOf(
        "arg1", "str1", "paused", "str2", "arg3",
        "str3", "T1:T2:T3", "UInt:true:4294967295"
    ).joinToString("\n", postfix = "\n"))
    println("[stringAndCharSequenceRemoveAffixes]")
    caseStringAndCharSequenceRemoveAffixes()
    println("[lastIndexOfAnyResolvesOnExplicitCharSequenceReceiver]")
    caseLastIndexOfAnyResolvesOnExplicitCharSequenceReceiver()
    println("[findAnyOfAndFindLastAnyOfMatchKotlinRuntime]")
    caseFindAnyOfAndFindLastAnyOfMatchKotlinRuntime()
    println("[javaLangStringExposesJDKStaticAndInstanceMembers]")
    caseJavaLangStringExposesJDKStaticAndInstanceMembers()
    println("[string_to_char_array_destination]")
    caseStringToCharArrayDestination()
    println("[check_not_null_variants]")
    caseCheckNotNullVariants()
    println("[utf8TextEncoding]")
    caseUtf8TextEncoding()
    println("[kuu2911StringSliceAndCodePointAt]")
    caseKuu2911StringSliceAndCodePointAt()
    println("[jvm_char_surrogates_and_case_mapping]")
    caseJvmCharSurrogatesAndCaseMapping()
    println("[indexedTextSlices]")
    caseIndexedTextSlices()
    println("[stringCompanionFormatSnapshotsSpreadArraysBeforeLaterArguments]")
    caseStringCompanionFormatSnapshotsSpreadArraysBeforeLaterArguments()
    println("[stringCompanionFormatDoesNotCaptureUserFormatFunctions]")
    caseStringCompanionFormatDoesNotCaptureUserFormatFunctions()
    println("[kotlinStringInternUsesJDKMethod]")
    caseKotlinStringInternUsesJDKMethod()
    println("[charSequenceRepeat]")
    caseCharSequenceRepeat()
    println("[rootStringCasing]")
    caseRootStringCasing()
    println("[m11CharSequenceSourceImplementationDispatch]")
    officialCharSequenceResults.clear()
    caseM11CharSequenceSourceImplementationDispatch()
    check(officialCharSequenceResults == listOf(
        "3", "3", "b", "bc", "2", "b",
        "3", "y", "yz", "2", "y", "3",
        "2", "23", "2", "2"
    ))
    println("[m11CharSequenceTransitiveSourceImplementationDispatch]")
    officialCharSequenceResults.clear()
    caseM11CharSequenceTransitiveSourceImplementationDispatch()
    check(officialCharSequenceResults == listOf(
        "3", "b", "x", "5"
    ))

    println("[m18_concat_templates_and_order]")
    caseM18ConcatenationTemplatesAndEvaluationOrder()
    println("[m19_regex_boundaries_and_callbacks]")
    caseM19RegexBoundariesAndCallbacks()
    println("[jvm_path_factories_and_queries]")
    caseOfficialPathFactoriesAndQueries()
}

private class M18ConcatText(val n: Int) {
    override fun toString(): String { println("str$n"); return "T$n" }
}
private fun m18Make(n: Int): M18ConcatText { println("arg$n"); return M18ConcatText(n) }
private fun m18Effect() { println("effect") }
@JvmInline value class U(val value: UInt)
private fun <T> m18Render(value: T): String = "<$value>"
private fun caseM18ConcatenationTemplatesAndEvaluationOrder() {
    val name = "界"; val n = 42
    println("hello $name: ${n + 1}")
    println("" + m18Make(1) + m18Make(2))
    println("${m18Make(3)}:${m18Make(4)}")
    println("unit=${m18Effect()}")
    val missing: String? = null; println(missing + "x"); println("$missing")
    println("$n/${1.5}/${true}/${'界'}/${255u.toUByte()}/${ULong.MAX_VALUE}")
    println(m18Render(U(4294967295u)))
    println("escape\n\t\"\$name")
    println("${"nested=$n"}")
    val chars = charArrayOf('A', 'B'); val ints = intArrayOf(1, 2)
    println("$chars".startsWith("[C@")); println(("" + ints).startsWith("[I@"))
    println('A' + "BC")
    var x = 1; val text = "${x++}/${x++}/$x"; println(text)
}

private fun m19Limit(): Int { println("limit"); return 2 }
private fun m19Input(): String { println("input"); return "a,b,c" }
private fun caseM19RegexBoundariesAndCallbacks() {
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
    println(Regex(",").split(limit = m19Limit(), input = m19Input()))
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
