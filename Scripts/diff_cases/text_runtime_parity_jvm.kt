// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve JVM class output and both official/self-hosted runtime pairings.
// DIFF_JVM_RUNTIME_PARITY: class

import java.util.Locale
import kotlin.reflect.KFunction

private fun <T> checkTextRuntime(actual: T, expected: String) {
    val rendered = actual.toString()
    check(rendered == expected) { "Expected [$expected], got [$rendered]" }
    println(rendered)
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

private fun caseReplaceFirstCharNamesAndText() {
    val withChar: (String, (Char) -> Char) -> String = String::replaceFirstChar
    val withText: (String, (Char) -> CharSequence) -> String = String::replaceFirstChar
    checkTextRuntime("abc".replaceFirstChar { Odd() }, "Tbc")
    checkTextRuntime(withText("abc") { Odd() }, "Tbc")
    checkTextRuntime((withChar as KFunction<*>).name, "replaceFirstChar")
    checkTextRuntime((withText as KFunction<*>).name, "replaceFirstChar")
}

private val outputOwnStdlibCharCompanionSurrogateConstants = StringBuilder()

private fun observeOwnStdlibCharCompanionSurrogateConstants(value: Any?) {
    val text = value.toString()
    outputOwnStdlibCharCompanionSurrogateConstants.append(text).append('\n')
    println(text)
}

private fun caseOwnStdlibCharCompanionSurrogateConstants() {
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

private fun caseInlineCharFunctions() {
    checkTextRuntime('5'.isDigit(), "true")
    checkTextRuntime('\uD800'.isHighSurrogate(), "true")
    checkTextRuntime('\uDC00'.isLowSurrogate(), "true")
    checkTextRuntime('\uD800'.isLowSurrogate(), "false")
    checkTextRuntime('a'.isLowerCase(), "true")
    checkTextRuntime('A'.isUpperCase(), "true")
    checkTextRuntime('a'.uppercaseChar(), "A")
    checkTextRuntime('A'.lowercaseChar(), "a")
    checkTextRuntime('a'.uppercase(), "A")
    checkTextRuntime('A'.lowercase(), "a")
    checkTextRuntime('ß'.uppercase(), "SS")
    checkTextRuntime('İ'.lowercase(), "i̇")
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

var messages = 0
fun message(): Any { messages++; return "lazy null check" }
private fun caseCheckNotNullVariants() {
    val results = mutableListOf<String>()
    val value: String? = "value"
    observeDeclarationParity(results, checkNotNull(value).length)
    observeDeclarationParity(results, checkNotNull(value) { message() }.length)
    observeDeclarationParity(results, messages)
    try { checkNotNull(null as String?) }
    catch (failure: IllegalStateException) { observeDeclarationParity(results, failure.message) }
    try { checkNotNull(null as String?) { message() } }
    catch (failure: IllegalStateException) { observeDeclarationParity(results, failure.message) }
    observeDeclarationParity(results, messages)
    check(results == listOf(
        "5", "5", "0", "Required value was null.",
        "lazy null check", "1"
    ))
}

private fun caseCharIsDefined() {
    val results = mutableListOf<String>()
    observeDeclarationParity(results, 'A'.isDefined())
    observeDeclarationParity(results, '\u0378'.isDefined())
    observeDeclarationParity(results, '\uD800'.isDefined())
    check(results == listOf(
        "true", "false", "true"
    ))
}

fun main() {
    println("[ranged_text_encoding]")
    caseRangedTextEncoding()
    println("[nullable_and_inline_text_references]")
    caseNullableAndInlineTextReferences()
    println("[replace_first_char_names_and_text]")
    caseReplaceFirstCharNamesAndText()
    println("[own_stdlib_char_companion_surrogate_constants]")
    outputOwnStdlibCharCompanionSurrogateConstants.setLength(0)
    caseOwnStdlibCharCompanionSurrogateConstants()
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
    println("[locale_formatting]")
    caseLocaleFormatting()
    println("[check_not_null_variants]")
    caseCheckNotNullVariants()
    println("[char_is_defined]")
    caseCharIsDefined()
}
