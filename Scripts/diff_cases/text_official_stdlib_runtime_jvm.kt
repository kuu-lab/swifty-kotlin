// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve no explicit candidate classpath and official stdlib-only runtime (no reflect).
// DIFF_JVM_RUNTIME_PARITY: official-class-stdlib-runtime

fun apply(f: (String) -> Unit) { f("x") }

private val noReflectTextRows = mutableListOf<String>()

private fun <T> observeNoReflectText(value: T) {
    val text = value.toString()
    noReflectTextRows.add(text)
    println(text)
}

private fun caseTextCallableReferencesWithoutReflect() {
    val f = String::trimIndent
    observeNoReflectText(listOf("  a", "  b").map(f))
    observeNoReflectText(listOf("a", "b").map(String::uppercase))
    observeNoReflectText(listOf(" a ", " b ").map(String::trim))
    observeNoReflectText(listOf("abc").map(String::reversed))
    observeNoReflectText(listOf("", "a").map(String::isEmpty))
    observeNoReflectText(listOf(" ", "a").map(String::isNotBlank))
    observeNoReflectText(listOf("a\nb").map(String::lines))
    observeNoReflectText(listOf("1a").map(String::toIntOrNull))
    observeNoReflectText(listOf("a").map(String::encodeToByteArray).map { it.size })
    val encodeAll: (String, Int, Int, Boolean) -> ByteArray = String::encodeToByteArray
    observeNoReflectText(encodeAll("abc", 1, 3, false).toList())
    val encodeFrom: (String, Int) -> ByteArray = String::encodeToByteArray
    observeNoReflectText(encodeFrom("abc", 1).toList())
    val take: (String, Int) -> String = String::take
    observeNoReflectText(take("hello", 2))
    val bound = "hello"::take
    observeNoReflectText(bound(3))
    val upper: () -> String = "abc"::uppercase
    observeNoReflectText(upper())
    val trimChars: (String, CharArray) -> String = String::trim
    observeNoReflectText(trimChars("xxaxx", charArrayOf('x')))
    val trimStartChars: (String, CharArray) -> String = String::trimStart
    val sample = "xyhelloyx"
    val trimEndChars: (CharArray) -> String = sample::trimEnd
    val chars = charArrayOf('x', 'y')
    observeNoReflectText(trimStartChars(sample, chars))
    observeNoReflectText(trimEndChars(chars))
    observeNoReflectText(trimEndChars(charArrayOf()))
    observeNoReflectText(listOf("  |x").map(String::trimMargin))
    observeNoReflectText(listOf("x").map(String::prependIndent))
    observeNoReflectText(listOf("  |x").map(String::replaceIndentByMargin))
    observeNoReflectText(listOf("12").map(String::toInt))
    val pad: (String, Int) -> String = String::padStart
    observeNoReflectText(pad("7", 3))
    val before: (String, String) -> String = String::substringBefore
    observeNoReflectText(before("a.b", ".") + "|" + before("ab", "."))
    apply(String::trimIndent)
    observeNoReflectText(String::trimIndent == String::trimIndent)
    observeNoReflectText(String::trimIndent)
    check(noReflectTextRows == listOf(
        "[a, b]", "[A, B]", "[a, b]", "[cba]", "[true, false]", "[false, true]",
        "[[a, b]]", "[null]", "[1]", "[98, 99]", "[98, 99]", "he",
        "hel", "ABC", "a", "helloyx", "xyhello", "xyhelloyx", "[x]", "[    x]", "[x]",
        "[12]", "  7", "a|ab", "true", "function trimIndent (Kotlin reflection is not available)"
    ))
}

fun main() {
    println("[text_callable_references_without_reflect]")
    caseTextCallableReferencesWithoutReflect()
}
