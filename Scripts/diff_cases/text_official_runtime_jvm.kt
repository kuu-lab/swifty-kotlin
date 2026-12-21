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

fun main() {
    println("[charSequenceContentEqualsResolvesWithNullableReceiverAndIgnoreCase]")
    caseCharSequenceContentEqualsResolvesWithNullableReceiverAndIgnoreCase()
    println("[indexOfAnyResolvesOnExplicitCharSequenceReceiver]")
    caseIndexOfAnyResolvesOnExplicitCharSequenceReceiver()
    println("[lastIndexOfAnyResolvesOnExplicitCharSequenceReceiver]")
    caseLastIndexOfAnyResolvesOnExplicitCharSequenceReceiver()
    println("[findAnyOfAndFindLastAnyOfMatchKotlinRuntime]")
    caseFindAnyOfAndFindLastAnyOfMatchKotlinRuntime()
}
