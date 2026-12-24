// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve JVM class output and both official/self-hosted runtime pairings.
// DIFF_JVM_RUNTIME_PARITY: class

import java.io.File

import java.util.Locale
import kotlin.reflect.KFunction

private fun <T> checkTextRuntime(actual: T, expected: String) {
    val rendered = actual.toString()
    check(rendered == expected) { "Expected [$expected], got [$rendered]" }
    println(rendered)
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
private fun caseStringExtensionFormatDoesNotCaptureUserDeclaration() { observeStringExtensionFormatDoesNotCaptureUserDeclaration("value".format(1, 2)) }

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

private fun caseCharIsDefined() {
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

private fun caseCharConversionAndCategories() {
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

fun main() {
    println("[PrecompiledCharIndexOfAny]")
    casePrecompiledCharIndexOfAny()
    println("[PrecompiledCharSequenceEndsWith]")
    casePrecompiledCharSequenceEndsWith()
    println("[charSequenceReversal]")
    caseCharSequenceReversal()
    println("[kuu4734_text_callable_references_run_on_own_and_official_runtimes]")
    resultsKuu4734TextCallableReferencesRunOnOwnAndOfficialRuntimes.clear()
    caseKuu4734TextCallableReferencesRunOnOwnAndOfficialRuntimes()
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
    check(resultsStringExtensionFormatDoesNotCaptureUserDeclaration == listOf(
        "local:value:2"
    ))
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
    println("[file_extension_basenames]")
    caseFileExtensionBasenames()
    println("[file_resolve_paths]")
    caseFileResolvePaths()
    println("[char_conversion_and_categories]")
    caseCharConversionAndCategories()
    println("[locale_formatting]")
    println("[defaultLocaleFirstCharacterCasing]")
    caseDefaultLocaleFirstCharacterCasing()
    caseLocaleFormatting()
    println("[char_is_defined]")
    caseCharIsDefined()
}
