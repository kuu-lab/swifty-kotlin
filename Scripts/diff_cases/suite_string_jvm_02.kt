// DIFF_JVM

private fun case_string_lastindexof_char() {
    val text: CharSequence = "Kotlin"
    println(text.lastIndexOf('o', 5, false))
    println(text.lastIndexOf('k', 5, true))
    println("hello".lastIndexOf('l', 4, false))
    println("hello".lastIndexOf('l', 2, false))
    println("hello".lastIndexOf('l', 1, false))
    println("hello".lastIndexOf('x', 4, false))
    println("hello".lastIndexOf('H', 4, true))
    println("".lastIndexOf('a', 0, false))
    println("abc".lastIndexOf('a', -1, false))
}

private fun case_string_lastindexof_defaults() {
    println("abc".lastIndexOf(""))
    println("".lastIndexOf(""))
    println("abc".lastIndexOf("bc"))
    println("abc".lastIndexOf('c'))
    println("".lastIndexOf('c'))
    println("abcabc".lastIndexOf("bc"))
    println("hello".lastIndexOf('l'))
}

private fun case_string_literal_line_breaks() {
    println("  indented\n  text")
    println("line\r\ntext")
    println("""  indented
  text""")
    println("value ${
        1 + 2
    }")
    println($$"  indented\n  text")
    println($$"""  indented
  text""")
    println($$"value $${
        1 + 2
    }")
}

private fun case_string_lookup_ignorecase() {
    val s = "Hello World Hello"

    println(s.contains("world", true))
    println(s.contains("world", false))
    println(s.indexOf("world", 0, true))
    println(s.indexOf("world", 0, false))
    println(s.indexOf("Hello", 1, false))
    println(s.indexOf("HELLO", 1, true))
    println(s.lastIndexOf("hello", s.length, true))
    println(s.lastIndexOf("Hello", 11, false))
    println(s.lastIndexOf("HELLO", 11, true))
    println("Hello".indexOf("", 99))
    println("Hello".indexOf("", 99, false))
    println("Hello".indexOf("", 99, true))
    println("Hello".lastIndexOf("", 99, false))
    println("Hello".lastIndexOf("", 99, true))
}

// KUU-2331: String.map returns a numeric List that can be summed.
private fun case_string_map_then_sum() {
    println("1234".map { it - '0' }.sum())
}

private fun case_string_numeric_parse() {
    println("42".toByte())
    println("-42".toByte())
    println("127".toByteOrNull())
    println("128".toByteOrNull())
    println("abc".toByteOrNull())

    println("1000".toShort())
    println("-1000".toShort())
    println("32767".toShortOrNull())
    println("32768".toShortOrNull())

    println("9999999999".toLong())
    println("-9999999999".toLong())
    println("abc".toLongOrNull())

    println("0.5".toFloat())
    println("-2.0".toFloat())
    println("NaN".toFloat())
    println("Infinity".toFloat())
    println("abc".toFloatOrNull())

    println("true".toBoolean())
    println("TRUE".toBoolean())
    println("yes".toBoolean())
    println("true".toBooleanStrict())
    println("false".toBooleanStrict())
    println("True".toBooleanStrictOrNull())
    println("false".toBooleanStrictOrNull())
}

private fun case_string_oneach() {
    val result = "abc".onEach { print("$it ") }
    println()
    println(result)
}

private fun case_string_oneachindexed() {
    val result = "abc".onEachIndexed { index, c -> print("$index:$c ") }
    println()
    println(result)
}

// KUU-625: String == / != must compare UTF-16 code units, not Swift's
// Unicode-canonical-equivalent String equality.
private fun case_string_operator_utf16_equality() {
    val composed = "\u00E9"      // U+00E9
    val decomposed = "e\u0301"   // U+0065 U+0301
    val decomposedLiteral = "é" // U+0065 U+0301 written directly

    println(composed == decomposed)
    println(composed != decomposed)
    println(composed.equals(decomposed))
    println(composed == decomposedLiteral)
}

private fun case_string_orempty() {
    val nullStr: String? = null
    val emptyStr: String? = ""
    val nonEmptyStr: String? = "hello"

    // orEmpty on null returns ""
    println(nullStr.orEmpty())
    println(nullStr.orEmpty().length)

    // orEmpty on empty string returns ""
    println(emptyStr.orEmpty())
    println(emptyStr.orEmpty().length)

    // orEmpty on non-empty string returns the string itself
    println(nonEmptyStr.orEmpty())
    println(nonEmptyStr.orEmpty().length)

    // orEmpty chained with other string operations
    println(nullStr.orEmpty().isEmpty())
    println(nonEmptyStr.orEmpty().isEmpty())

    // orEmpty on literal null
    val result: String = (null as String?).orEmpty()
    println(result)
    println(result.length)

    // orEmpty on non-null String? assigned from non-null value
    val definitelyNotNull: String? = "world"
    println(definitelyNotNull.orEmpty())
}

private fun case_string_remove_prefix_suffix_surrounding() {
    // removePrefix basic cases
    println("hello".removePrefix("he"))
    println("hello".removePrefix("world"))
    println("hello".removePrefix("hello"))
    println("hello".removePrefix(""))
    println("".removePrefix("he"))
    println("".removePrefix(""))

    // removePrefix edge cases
    println("aaa".removePrefix("a"))
    println("abcabc".removePrefix("abc"))
    println("hello".removePrefix("hello world"))

    // removeSuffix basic cases
    println("hello".removeSuffix("lo"))
    println("hello".removeSuffix("world"))
    println("hello".removeSuffix("hello"))
    println("hello".removeSuffix(""))
    println("".removeSuffix("lo"))
    println("".removeSuffix(""))

    // removeSuffix edge cases
    println("aaa".removeSuffix("a"))
    println("abcabc".removeSuffix("abc"))
    println("hello".removeSuffix("say hello"))

    // removeSurrounding with prefix and suffix
    println("[hello]".removeSurrounding("[", "]"))
    println("[hello]".removeSurrounding("(", ")"))
    println("<<hello>>".removeSurrounding("<<", ">>"))
    println("hello".removeSurrounding("", ""))
    println("".removeSurrounding("[", "]"))
    println("[]".removeSurrounding("[", "]"))

    // removeSurrounding with single delimiter
    println("**foo**".removeSurrounding("*"))
    println("\"hello\"".removeSurrounding("\""))
    println("hello".removeSurrounding("*"))
    println("*hello".removeSurrounding("*"))
    println("hello*".removeSurrounding("*"))
    println("".removeSurrounding("*"))
    println("**".removeSurrounding("*"))

    // chaining
    println("<<hello>>".removePrefix("<<").removeSuffix(">>"))
    println("prefix_hello_suffix".removePrefix("prefix_").removeSuffix("_suffix"))

    // removePrefix/removeSuffix with special characters
    println("hello\nworld".removePrefix("hello\n"))
    println("hello\tworld".removeSuffix("\tworld"))
}

private fun case_string_remove_suffix() {
    // Basic removeSuffix
    println("hello world".removeSuffix("world"))
    println("hello world".removeSuffix("hello"))
    println("hello".removeSuffix(""))
    println("".removeSuffix("abc"))
    println("".removeSuffix(""))

    // Suffix equals the whole string
    println("abc".removeSuffix("abc"))
    println("a".removeSuffix("a"))

    // Suffix longer than the string
    println("hi".removeSuffix("hello"))

    // Case sensitivity
    println("HelloWorld".removeSuffix("world"))
    println("HelloWorld".removeSuffix("World"))

    // Special characters
    println("foo.bar.kt".removeSuffix(".kt"))
    println("path/to/file".removeSuffix("/file"))
    println("data\n".removeSuffix("\n"))
    println("tab\there".removeSuffix("\there"))

    // Unicode
    println("こんにちは世界".removeSuffix("世界"))
    println("café".removeSuffix("é"))

    // Repeated suffix pattern
    println("aaa".removeSuffix("a"))
    println("abcabc".removeSuffix("abc"))

    // Chain calls
    println("file.tar.gz".removeSuffix(".gz").removeSuffix(".tar"))

    // Result type check – still a String
    val result: String = "test.txt".removeSuffix(".txt")
    println(result)
    println(result.length)
}

private fun case_string_remove_surrounding() {
    // 1-arg overload: removeSurrounding(delimiter)
    // Removes delimiter from both start and end if present
    println("**hello**".removeSurrounding("**"))
    println("*hello*".removeSurrounding("*"))
    println("\"quoted\"".removeSurrounding("\""))

    // 1-arg: delimiter not present on both sides -> unchanged
    println("**hello".removeSurrounding("**"))
    println("hello**".removeSurrounding("**"))
    println("hello".removeSurrounding("**"))

    // 1-arg: empty delimiter -> unchanged
    println("hello".removeSurrounding(""))

    // 1-arg: empty string with empty delimiter
    println("".removeSurrounding(""))

    // 1-arg: string equals delimiter twice (prefix+suffix)
    println("****".removeSurrounding("**"))

    // 1-arg: string equals single delimiter (too short)
    println("**".removeSurrounding("**"))

    // 1-arg: delimiter longer than string
    println("hi".removeSurrounding("hello"))

    // 2-arg overload: removeSurrounding(prefix, suffix)
    println("[hello]".removeSurrounding("[", "]"))
    println("<tag>".removeSurrounding("<", ">"))
    println("(wrapped)".removeSurrounding("(", ")"))

    // 2-arg: prefix present but suffix missing -> unchanged
    println("[hello".removeSurrounding("[", "]"))

    // 2-arg: suffix present but prefix missing -> unchanged
    println("hello]".removeSurrounding("[", "]"))

    // 2-arg: neither present -> unchanged
    println("hello".removeSurrounding("[", "]"))

    // 2-arg: empty prefix and suffix
    println("hello".removeSurrounding("", ""))

    // 2-arg: multi-char prefix and suffix
    println("<<hello>>".removeSurrounding("<<", ">>"))
    println("ABChelloXYZ".removeSurrounding("ABC", "XYZ"))

    // 2-arg: prefix/suffix overlap region (string just = prefix + suffix)
    println("[]".removeSurrounding("[", "]"))
    println("<<>>".removeSurrounding("<<", ">>"))

    // 2-arg: prefix longer than string
    println("hi".removeSurrounding("hello", "]"))

    // 2-arg: suffix longer than string
    println("hi".removeSurrounding("[", "hello"))

    // Chain calls
    println("[[hello]]".removeSurrounding("[", "]").removeSurrounding("[", "]"))

    // With string templates
    val delim = "*"
    println("*test*".removeSurrounding(delim))

    // Unicode content
    println("*\u3053\u3093\u306B\u3061\u306F*".removeSurrounding("*"))

    // Return type is String
    val result: String = "xhellox".removeSurrounding("x")
    println(result)
}

private fun case_string_replace_first_char() {
    println("hello".replaceFirstChar { 'H' })
    println("Hello".replaceFirstChar { 'h' })
    println("".replaceFirstChar { 'X' })
}

private fun case_string_replaceafter() {
    println("a:b:c".replaceAfter(":", "X", "MISS"))
    println("abc".replaceAfter(":", "X", "MISS"))
    println("abc".replaceAfter(":", "X"))
    println("abc".replaceAfter("", "X", "MISS"))
    println("abc".replaceAfter("abc", "X", "MISS"))
    println("abc".replaceAfter("c", "X", "MISS"))
    println("a:b:c".replaceAfter(':', "X", "MISS"))
    println("abc".replaceAfter(':', "X", "MISS"))
    println("abc".replaceAfter(':', "X"))
    println("abc".replaceAfter(delimiter = ':', replacement = "X"))
    println("abc".replaceAfter('a', "X", "MISS"))
    val replaceAfter: (String, String, String) -> String = String::replaceAfter
    println(replaceAfter("abc", ":", "X"))
}

private fun case_string_replaceafterlast() {
    println("a:b:c".replaceAfterLast(":", "X", "MISS"))
    println("abc".replaceAfterLast(":", "X", "MISS"))
    println("abc".replaceAfterLast(":", "X"))
    println("abc".replaceAfterLast("", "X", "MISS"))
    println("".replaceAfterLast("", "X", "MISS"))
    println("abc".replaceAfterLast("abc", "X", "MISS"))
    println("abc".replaceAfterLast("c", "X", "MISS"))
    println("a:b:c".replaceAfterLast(':', "X", "MISS"))
    println("abc".replaceAfterLast(':', "X", "MISS"))
    println("abc".replaceAfterLast(':', "X"))
    println("abc".replaceAfterLast('a', "X", "MISS"))
}

private fun case_string_replacebefore() {
    println("a:b:c".replaceBefore(":", "X", "MISS"))
    println("abc".replaceBefore(":", "X", "MISS"))
    println("abc".replaceBefore(":", "X"))
    println("abc".replaceBefore("", "X", "MISS"))
    println("".replaceBefore("", "X", "MISS"))
    println("abc".replaceBefore("abc", "X", "MISS"))
    println("abc".replaceBefore("a", "X", "MISS"))
    println("a:b:c".replaceBefore(':', "X", "MISS"))
    println("abc".replaceBefore(':', "X", "MISS"))
    println("abc".replaceBefore(':', "X"))
    println("abc".replaceBefore('c', "X", "MISS"))
}

private fun case_string_replacebeforelast() {
    println("a:b:c".replaceBeforeLast(":", "X", "MISS"))
    println("abc".replaceBeforeLast(":", "X", "MISS"))
    println("abc".replaceBeforeLast(":", "X"))
    println("abc".replaceBeforeLast("", "X", "MISS"))
    println("".replaceBeforeLast("", "X", "MISS"))
    println("abc".replaceBeforeLast("abc", "X", "MISS"))
    println("abc".replaceBeforeLast("a", "X", "MISS"))
    println("a:b:c".replaceBeforeLast(':', "X", "MISS"))
    println("abc".replaceBeforeLast(':', "X", "MISS"))
    println("abc".replaceBeforeLast(':', "X"))
    println("abc".replaceBeforeLast('c', "X", "MISS"))
    println("abc".replaceBeforeLast('a', "X", "MISS"))
}

private fun case_string_replaceindent() {
    println("a\n b".replaceIndent("&gt;"))
    println("---")
    println("\n    alpha\n      beta\n   gamma\n".replaceIndent(">>"))
    println("  alpha\n\n    beta\n".replaceIndent("x"))
    println("  first\n    \n  last".replaceIndent("|").replace(" ", "_"))
    println(" \n   \n".replaceIndent("!").replace(" ", "_"))
    println("<" + "".replaceIndent(">") + ">")
    println("  default\n  value".replaceIndent())
    println("plain\n  indented\n".replaceIndent(">"))
    println("  first\r\n    second\r third\n".replaceIndent("|").replace("\n", "/"))
}

private fun case_string_search_non_ascii() {
    val s = "こんにちは世界こんにちは"
    println(s.contains("世界"))
    println(s.contains("せかい"))
    println(s.indexOf("世界"))
    println(s.indexOf("こんにちは"))
    println(s.indexOf("こんにちは", 1))
    println(s.lastIndexOf("こんにちは"))
    println(s.lastIndexOf('ち'))
    println(s.indexOfAny(charArrayOf('世', '界')))
    println(s.lastIndexOfAny(charArrayOf('世', '界')))
    println(s.indexOfAny(listOf("世界", "こんにちは")))
    println(s.findAnyOf(listOf("世界", "こんにちは")))
    println(s.findLastAnyOf(listOf("世界", "こんにちは")))
    println(s.indexOfFirst { it == '世' })
    println(s.indexOfLast { it == 'こ' })

    val accented = "café résumé café"
    println(accented.contains("résumé"))
    println(accented.indexOf("café", 1))
    println(accented.lastIndexOf("café"))
    println(accented.indexOf('é'))
    println(accented.lastIndexOf('é'))
}

private fun case_string_slice() {
    val s = "hello world"
    println(s.slice(0..4))          // hello
    println(s.slice(6..10))         // world
    println(s.slice(0 until 5))     // hello
    println(s.slice(listOf(0, 1, 4)))   // heo

    val r = 0..4
    println(s.slice(r))             // hello

    println("abcde".slice(1..3))    // bcd
    println("abcde".slice(listOf(4, 2, 0))) // eca
    println("".slice(0 until 0))     // (empty via empty range)
}

private fun case_string_split_limit_ignorecase() {
    println("a,b,c,d".split(",", limit = 2))
    println("aXbXc".split("x", ignoreCase = true))
    println("aXbXcXd".split("x", ignoreCase = true, limit = 2))
    println("one::two::three".split("::", limit = 2))
}

private fun case_string_starts_ends_with() {
    println("hello".startsWith("he"))
    println("hello".startsWith("lo"))
    println("hello".startsWith(""))
    println("".startsWith(""))
    println("".startsWith("x"))
    println("hello".startsWith("hello"))
    println("hello".startsWith("hello world"))

    println("Hello".startsWith("hell", true))
    println("Hello".startsWith("hell", false))
    println("Hello".startsWith("HELLO", true))

    println("hello".startsWith("ll", 2))
    println("hello".startsWith("lo", 3))
    println("hello".startsWith("LO", 3, true))
    println("hello".startsWith("x", 10))

    println("hello".startsWith('h'))
    println("hello".startsWith('H'))
    println("hello".startsWith('H', true))
    println("".startsWith('h'))

    println("hello".endsWith("lo"))
    println("hello".endsWith("he"))
    println("hello".endsWith(""))
    println("hello".endsWith("hello"))
    println("hello".endsWith("say hello"))

    println("Hello".endsWith("LLO", true))
    println("Hello".endsWith("LLO", false))

    println("hello".endsWith('o'))
    println("hello".endsWith('O'))
    println("hello".endsWith('O', true))
    println("".endsWith('o'))

    println("hello world".startsWith("hello") && "hello world".endsWith("world"))
    println("こんにちは".startsWith("こん"))
    println("こんにちは".endsWith("にちは"))
    println("こんにちは".startsWith("にちは"))
}

private fun case_string_substring_before_after() {
    println("hello.world.kt".substringBefore("."))
    println("hello.world.kt".substringAfter("."))
    println("hello.world.kt".substringBeforeLast("."))
    println("hello.world.kt".substringAfterLast("."))

    // String delimiter, not found: default missingDelimiterValue = this.
    println("nodelimiter".substringBefore("."))
    println("nodelimiter".substringAfter("."))
    println("nodelimiter".substringBeforeLast("."))
    println("nodelimiter".substringAfterLast("."))

    // String delimiter, not found: explicit missingDelimiterValue.
    println("nodelimiter".substringBefore(".", "MISS"))
    println("nodelimiter".substringAfter(".", "MISS"))
    println("nodelimiter".substringBeforeLast(".", "MISS"))
    println("nodelimiter".substringAfterLast(".", "MISS"))

    // Char delimiter, found and not found.
    println("hello.world.kt".substringBefore('.'))
    println("hello.world.kt".substringAfter('.'))
    println("hello.world.kt".substringBeforeLast('.'))
    println("hello.world.kt".substringAfterLast('.'))
    println("nodelimiter".substringBefore('.', "MISS"))
    println("nodelimiter".substringAfter('.', "MISS"))
    println("nodelimiter".substringBeforeLast('.', "MISS"))
    println("nodelimiter".substringAfterLast('.', "MISS"))

    // Multiple occurrences: before/after pick the first, beforeLast/afterLast the last.
    println("a.b.c.d".substringBefore("."))
    println("a.b.c.d".substringAfter("."))
    println("a.b.c.d".substringBeforeLast("."))
    println("a.b.c.d".substringAfterLast("."))

    // Multi-character String delimiter.
    println("key::value::extra".substringBefore("::"))
    println("key::value::extra".substringAfter("::"))
    println("key::value::extra".substringBeforeLast("::"))
    println("key::value::extra".substringAfterLast("::"))

    // Empty String delimiter.
    println("abc".substringBefore(""))
    println("abc".substringAfter(""))
    println("abc".substringBeforeLast(""))
    println("abc".substringAfterLast(""))
    println("".substringBefore(""))
    println("".substringAfter(""))
    println("".substringBeforeLast(""))
    println("".substringAfterLast(""))
}

private fun case_string_take_drop() {
    // take basic cases
    println("hello".take(2))
    println("hello".take(0))
    println("hello".take(5))
    println("hello".take(100))
    println("".take(3))

    // takeLast basic cases
    println("hello".takeLast(2))
    println("hello".takeLast(0))
    println("hello".takeLast(5))
    println("hello".takeLast(100))
    println("".takeLast(3))

    // drop basic cases
    println("hello".drop(2) + "|")
    println("hello".drop(0) + "|")
    println("hello".drop(5) + "|")
    println("hello".drop(100) + "|")
    println("".drop(3) + "|")

    // dropLast basic cases
    println("hello".dropLast(2) + "|")
    println("hello".dropLast(0) + "|")
    println("hello".dropLast(5) + "|")
    println("hello".dropLast(100) + "|")
    println("".dropLast(3) + "|")

    // negative count throws IllegalArgumentException
    try {
        "hello".take(-1)
    } catch (e: IllegalArgumentException) {
        println("take negative iae")
    }
    try {
        "hello".takeLast(-1)
    } catch (e: IllegalArgumentException) {
        println("takeLast negative iae")
    }
    try {
        "hello".drop(-1)
    } catch (e: IllegalArgumentException) {
        println("drop negative iae")
    }
    try {
        "hello".dropLast(-1)
    } catch (e: IllegalArgumentException) {
        println("dropLast negative iae")
    }

    // BMP Unicode (each character is a single UTF-16 code unit)
    val u = "こんにちは"
    println(u.take(2))
    println(u.takeLast(2))
    println(u.drop(2) + "|")
    println(u.dropLast(2) + "|")

    // takeWhile: all / none / partial
    println("aaabbb".takeWhile { it == 'a' } + "|")
    println("aaabbb".takeWhile { it == 'z' } + "|")
    println("aaaaaa".takeWhile { it == 'a' } + "|")
    println("".takeWhile { it == 'a' } + "|")

    // dropWhile: all / none / partial
    println("aaabbb".dropWhile { it == 'a' } + "|")
    println("aaabbb".dropWhile { it == 'z' } + "|")
    println("aaaaaa".dropWhile { it == 'a' } + "|")
    println("".dropWhile { it == 'a' } + "|")

    // takeLastWhile: all / none / partial
    println("aaabbb".takeLastWhile { it == 'b' } + "|")
    println("aaabbb".takeLastWhile { it == 'z' } + "|")
    println("bbbbbb".takeLastWhile { it == 'b' } + "|")
    println("".takeLastWhile { it == 'b' } + "|")

    // dropLastWhile: all / none / partial, String-typed result
    println("aaabbb".dropLastWhile { it == 'b' } + "|")
    println("aaabbb".dropLastWhile { it == 'z' } + "|")
    println("bbbbbb".dropLastWhile { it == 'b' } + "|")
    println("".dropLastWhile { it == 'b' } + "|")
    val droppedLast: String = "123abc".dropLastWhile { it.isDigit() }
    println(droppedLast + "|")

    // chaining
    println("hello world".drop(6).take(3))
    println("  trimmed  ".takeWhile { it == ' ' }.length)
}

private fun case_string_template_complex() {
    val x = 42
    println("x = $x")
    println("x + 1 = ${x + 1}")
    println("length of hello = ${"hello".length}")
    val list = listOf(1, 2, 3)
    println("list = $list, size = ${list.size}")
    println("condition: ${if (x > 0) "positive" else "non-positive"}")
    println("\$literal dollar")
}

private fun case_string_toInt_radix() {
    println("ff".toInt(16))
    println("1010".toInt(2))
    println("77".toInt(8))
    println("42".toInt(10))
    println(255.toString(16))
}

private fun case_string_toboolean() {
    println("true".toBoolean())
    println("false".toBoolean())
    println("True".toBoolean())
    println("yes".toBoolean())
    println("".toBoolean())
    println("true".toBooleanStrict())
    println("false".toBooleanStrict())
    try {
        "yes".toBooleanStrict()
    } catch (e: IllegalArgumentException) {
        println(e.message)
    }
}

private fun case_string_trimstart_trimend() {
    println("  hello  ".trimStart())
    println("  hello  ".trimEnd())
    println("hello".trimStart())
    println("hello".trimEnd())
    println("  ".trimStart())
    println("  ".trimEnd())
}

// KUU-589: Kotlin strings compare and index UTF-16 code units without
// applying Unicode canonical-equivalence normalization.
private fun case_string_utf16_normalization() {
    val composed = 0x00E9.toChar().toString()
    val decomposed = "e" + 0x0301.toChar()

    println("equal=${composed == decomposed}")
    println("length=${decomposed.length}")
    println("first=${decomposed.first().code}")
    println("units=${decomposed.toList().map { it.code }}")
    println("hash=${composed.hashCode()}/${decomposed.hashCode()}")
    println("map=${mapOf(composed to 1)[decomposed]}")
    println("index=${decomposed.indexOf(0x0301.toChar())}")
    println("replace=${decomposed.replace("e", "a")}")
    println("angstrom=${0x00C5.toChar().toString() == 0x212B.toChar().toString()}")
    println("distinct=${listOf(composed, decomposed).distinct().size}")

    val emoji = "😀"
    val reversedEmoji: String = emoji.reversed()
    println("emojiHash=${emoji.hashCode()}")
    println("compare=${emoji.compareTo(0xE000.toChar().toString())}")
    println("reversedUnits=${reversedEmoji.toList().map { it.code }}")
}

private fun case_string_zip() {
    // Basic zip: same length
    println("abc".zip("XYZ"))

    // Different lengths (shorter truncates)
    println("ab".zip("XYZ").size)
    println("XYZ".zip("ab").size)

    // Empty source
    println("".zip("XYZ").size)

    // Pair access
    val pairs = "abc".zip("XYZ")
    for (p in pairs) {
        println("${p.first}+${p.second}")
    }

    // Transform variant
    val joined = "abc".zip("XYZ") { a, b -> "$a$b" }
    println(joined)

    // CharSequence receiver
    val cs: CharSequence = "hello"
    println(cs.zip("HI").size)
    println(cs.zip("HI") { a, b -> "$a$b" })
}

fun main() {
    println("=== string_lastindexof_char ===")
    case_string_lastindexof_char()
    println("=== string_lastindexof_defaults ===")
    case_string_lastindexof_defaults()
    println("=== string_literal_line_breaks ===")
    case_string_literal_line_breaks()
    println("=== string_lookup_ignorecase ===")
    case_string_lookup_ignorecase()
    println("=== string_map_then_sum ===")
    case_string_map_then_sum()
    println("=== string_numeric_parse ===")
    case_string_numeric_parse()
    println("=== string_oneach ===")
    case_string_oneach()
    println("=== string_oneachindexed ===")
    case_string_oneachindexed()
    println("=== string_operator_utf16_equality ===")
    case_string_operator_utf16_equality()
    println("=== string_orempty ===")
    case_string_orempty()
    println("=== string_remove_prefix_suffix_surrounding ===")
    case_string_remove_prefix_suffix_surrounding()
    println("=== string_remove_suffix ===")
    case_string_remove_suffix()
    println("=== string_remove_surrounding ===")
    case_string_remove_surrounding()
    println("=== string_replace_first_char ===")
    case_string_replace_first_char()
    println("=== string_replaceafter ===")
    case_string_replaceafter()
    println("=== string_replaceafterlast ===")
    case_string_replaceafterlast()
    println("=== string_replacebefore ===")
    case_string_replacebefore()
    println("=== string_replacebeforelast ===")
    case_string_replacebeforelast()
    println("=== string_replaceindent ===")
    case_string_replaceindent()
    println("=== string_search_non_ascii ===")
    case_string_search_non_ascii()
    println("=== string_slice ===")
    case_string_slice()
    println("=== string_split_limit_ignorecase ===")
    case_string_split_limit_ignorecase()
    println("=== string_starts_ends_with ===")
    case_string_starts_ends_with()
    println("=== string_substring_before_after ===")
    case_string_substring_before_after()
    println("=== string_take_drop ===")
    case_string_take_drop()
    println("=== string_template_complex ===")
    case_string_template_complex()
    println("=== string_toInt_radix ===")
    case_string_toInt_radix()
    println("=== string_toboolean ===")
    case_string_toboolean()
    println("=== string_trimstart_trimend ===")
    case_string_trimstart_trimend()
    println("=== string_utf16_normalization ===")
    case_string_utf16_normalization()
    println("=== string_zip ===")
    case_string_zip()
}
