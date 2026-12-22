// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the JVM official-runtime producer contract of runM11.
// DIFF_JVM_RUNTIME_PARITY: official-class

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
private fun caseM19BuilderRangesDefaultsAndExceptions() {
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

private fun caseLastIndexOfAnyResolvesOnExplicitCharSequenceReceiver() {
    val text: CharSequence = "Kotlin"
    checkTextOfficial(text.lastIndexOfAny(charArrayOf('t', 'o'), 5, false), "2")
    checkTextOfficial(text.lastIndexOfAny(listOf("ot", "li"), 5, false), "3")
}

private fun caseFindAnyOfAndFindLastAnyOfMatchKotlinRuntime() {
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

private fun caseKotlinStringInternUsesJDKMethod() {
    val builder = StringBuilder()
    builder.append("he")
    builder.append("llo")
    val a = builder.toString()
    checkTextOfficial(a.intern() === "hello", "true")
    checkTextOfficial("already".intern() === "already", "true")
}

fun main() {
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
    println("[indexOfAnyResolvesOnExplicitCharSequenceReceiver]")
    caseIndexOfAnyResolvesOnExplicitCharSequenceReceiver()
    println("[lastIndexOfAnyResolvesOnExplicitCharSequenceReceiver]")
    caseLastIndexOfAnyResolvesOnExplicitCharSequenceReceiver()
    println("[findAnyOfAndFindLastAnyOfMatchKotlinRuntime]")
    caseFindAnyOfAndFindLastAnyOfMatchKotlinRuntime()
    println("[javaLangStringExposesJDKStaticAndInstanceMembers]")
    caseJavaLangStringExposesJDKStaticAndInstanceMembers()
    println("[kuu2911StringSliceAndCodePointAt]")
    caseKuu2911StringSliceAndCodePointAt()
    println("[stringCompanionFormatSnapshotsSpreadArraysBeforeLaterArguments]")
    caseStringCompanionFormatSnapshotsSpreadArraysBeforeLaterArguments()
    println("[stringCompanionFormatDoesNotCaptureUserFormatFunctions]")
    caseStringCompanionFormatDoesNotCaptureUserFormatFunctions()
    println("[kotlinStringInternUsesJDKMethod]")
    caseKotlinStringInternUsesJDKMethod()
}
