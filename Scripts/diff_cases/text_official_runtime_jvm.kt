// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the JVM official-runtime producer contract of runM11.
// DIFF_JVM_RUNTIME_PARITY: official-class

private fun <T> checkTextOfficial(actual: T, expected: String) {
    val rendered = actual.toString()
    check(rendered == expected) { "Expected [$expected], got [$rendered]" }
    println(rendered)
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
    println("[check_not_null_variants]")
    caseCheckNotNullVariants()
    println("[kuu2911StringSliceAndCodePointAt]")
    caseKuu2911StringSliceAndCodePointAt()
    println("[stringCompanionFormatSnapshotsSpreadArraysBeforeLaterArguments]")
    caseStringCompanionFormatSnapshotsSpreadArraysBeforeLaterArguments()
    println("[stringCompanionFormatDoesNotCaptureUserFormatFunctions]")
    caseStringCompanionFormatDoesNotCaptureUserFormatFunctions()
    println("[kotlinStringInternUsesJDKMethod]")
    caseKotlinStringInternUsesJDKMethod()
}
