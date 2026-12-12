// DIFF_JVM

// padStart/padEnd reject negative lengths with IllegalArgumentException.
private fun case_string_api_contract_negative_pad() {
    try {
        println("abc".padStart(-1))
    } catch (e: IllegalArgumentException) {
        println(e.message)
    }
    try {
        println("abc".padEnd(-2, '*'))
    } catch (e: IllegalArgumentException) {
        println(e.message)
    }
    println("abc".padStart(0))
    println("abc".padStart(5, '*'))
    println("abc".padEnd(5, '*'))
}

private fun case_string_builder() {
    // insert(index, value)
    println(StringBuilder("hello").insert(5, " world").toString())

    // delete(start, end)
    println(StringBuilder("hello world").delete(5, 11).toString())

    // reverse()
    println(StringBuilder("abc").reverse().toString())

    // setCharAt(index, char)
    val sb = StringBuilder("hello")
    sb.setCharAt(0, 'H')
    println(sb.toString())

    // get(index) — Kotlin uses get(index) or [index]; charAt does not exist in Kotlin
    val sb2 = StringBuilder("Kotlin")
    println(sb2.get(0))

    // replace(start, end, str)
    println(StringBuilder("hello world").replace(6, 11, "Kotlin").toString())

    // capacity() returns a value >= length
    val sb3 = StringBuilder("hi")
    println(sb3.capacity() >= sb3.length)

    // Reserving capacity must leave the contents unchanged.
    sb3.ensureCapacity(100)
    println(sb3.toString())

    // Trimming storage must leave the contents unchanged.
    sb3.trimToSize()
    println(sb3.toString())
}

private fun case_string_builder_capacity() {
    // KUU-1065: explicit capacity and ensureCapacity must reserve real storage.
    println(StringBuilder(100).capacity())
    val reserved = StringBuilder()
    reserved.ensureCapacity(200)
    println(reserved.capacity())
    println(reserved.length)

    println(StringBuilder().capacity())
    println(StringBuilder(0).capacity())
    println(StringBuilder(1).capacity())
    println(StringBuilder("abc").capacity())
    println(StringBuilder("a😀b").capacity())
    val sequence: CharSequence = StringBuilder("a😀b")
    println(StringBuilder(sequence).capacity())

    try {
        StringBuilder(-1)
        println("negative-missed")
    } catch (_: NegativeArraySizeException) {
        println("negative-caught")
    }

    reserved.append("abc")
    reserved.ensureCapacity(-1)
    reserved.ensureCapacity(0)
    reserved.ensureCapacity(100)
    reserved.ensureCapacity(200)
    println(reserved.capacity())
    println(reserved.toString())
    reserved.clear()
    println(reserved.capacity())
    println(reserved.length)

    val grown = StringBuilder()
    grown.ensureCapacity(17)
    println(grown.capacity())
    grown.append("abcdefghijklmnopqrst")
    println(grown.capacity())
    grown.delete(0, 19)
    println(grown.capacity())
    grown.trimToSize()
    println(grown.capacity())
    println(grown.toString())
    grown.append('x')
    println(grown.capacity())
    grown.clear()
    grown.trimToSize()
    println(grown.capacity())
    grown.append('a')
    println(grown.capacity())

    val appended = StringBuilder()
    appended.append("abcdefghijklmnopqrst")
    println(appended.capacity())

    val chars = StringBuilder(1)
    chars.append(charArrayOf('a', 'b', 'c'))
    println(chars.capacity())
    chars.insert(1, charArrayOf('x', 'y', 'z'))
    println(chars.capacity())
    println(chars.toString())

    val ranged = StringBuilder(0)
    ranged.appendRange("abcdef", 1, 5)
    println(ranged.capacity())
    ranged.insert(2, "12345")
    println(ranged.capacity())
    println(ranged.toString())

    val resized = StringBuilder(2).append("ab")
    resized.setLength(20)
    println(resized.capacity())
    println(resized.length)
    resized.setLength(1)
    println(resized.capacity())
    println(resized.toString())
    resized.trimToSize()
    println(resized.capacity())

    val replaced = StringBuilder(4).append("abcd")
    replaced.replace(1, 3, "0123456789")
    println(replaced.capacity())
    println(replaced.toString())
    replaced.deleteCharAt(0)
    replaced.reverse()
    println(replaced.capacity())
    println(replaced.toString())

    println(buildString(100) {
        println(capacity())
        ensureCapacity(200)
        println(capacity())
        append("ok")
    })
}

private fun case_string_builder_index_out_of_bounds() {
    try {
        StringBuilder("hello").insert(99, "x")
        println("insert: no exception")
    } catch (e: IndexOutOfBoundsException) {
        println("insert: caught")
    }

    try {
        StringBuilder("hello").insert(99, 'x')
        println("insertChar: no exception")
    } catch (e: IndexOutOfBoundsException) {
        println("insertChar: caught")
    }

    try {
        StringBuilder("hello").insert(99, true)
        println("insertBoolean: no exception")
    } catch (e: IndexOutOfBoundsException) {
        println("insertBoolean: caught")
    }

    try {
        StringBuilder("hello").insert(99, 3.14f)
        println("insertFloat: no exception")
    } catch (e: IndexOutOfBoundsException) {
        println("insertFloat: caught")
    }

    try {
        StringBuilder("hello").insert(99, 2.718)
        println("insertDouble: no exception")
    } catch (e: IndexOutOfBoundsException) {
        println("insertDouble: caught")
    }

    try {
        StringBuilder("hello").delete(99, 100)
        println("delete: no exception")
    } catch (e: IndexOutOfBoundsException) {
        println("delete: caught")
    }

    try {
        StringBuilder("hello").deleteCharAt(99)
        println("deleteCharAt: no exception")
    } catch (e: IndexOutOfBoundsException) {
        println("deleteCharAt: caught")
    }

    try {
        StringBuilder("hello").get(99)
        println("get: no exception")
    } catch (e: IndexOutOfBoundsException) {
        println("get: caught")
    }

    try {
        StringBuilder("hello").setCharAt(99, 'x')
        println("setCharAt: no exception")
    } catch (e: IndexOutOfBoundsException) {
        println("setCharAt: caught")
    }

    try {
        StringBuilder("hello").replace(99, 100, "x")
        println("replace: no exception")
    } catch (e: IndexOutOfBoundsException) {
        println("replace: caught")
    }
}

private fun case_string_builder_insert_typed() {
    // insert(Int, Char)
    val sb1 = StringBuilder("hello")
    sb1.insert(0, '!')
    println(sb1.toString())

    // insert(Int, Boolean)
    val sb2 = StringBuilder("is ")
    sb2.insert(3, true)
    println(sb2.toString())

    // insert(Int, Int)
    val sb3 = StringBuilder("value: ")
    sb3.insert(7, 42)
    println(sb3.toString())

    // insert(Int, Long)
    val sb4 = StringBuilder("long: ")
    sb4.insert(6, 1234567890123L)
    println(sb4.toString())

    // insert(Int, Float)
    val sb5 = StringBuilder("pi: ")
    sb5.insert(4, 3.14f)
    println(sb5.toString())

    // insert(Int, Double)
    val sb6 = StringBuilder("e: ")
    sb6.insert(3, 2.718)
    println(sb6.toString())

    // insert(Int, String?)
    val sb7 = StringBuilder("ac")
    sb7.insert(1, "b")
    println(sb7.toString())

    // chained inserts
    val sb8 = StringBuilder("bd")
    sb8.insert(0, "a").insert(2, "c")
    println(sb8.toString())
}

private fun case_string_chunked_windowed() {
    // === String.chunked(size) ===
    // Basic chunked
    println("abcdef".chunked(2))
    println("abcdefg".chunked(3))
    println("abcde".chunked(1))
    println("abcde".chunked(5))
    println("abcde".chunked(10))

    // Empty string
    println("".chunked(3))

    // Single character chunks
    println("abc".chunked(1))

    // Chunk size equals string length
    println("hello".chunked(5))

    // Chunk size greater than string length
    println("hi".chunked(100))

    // Various sizes
    println("abcdefghij".chunked(3))
    println("abcdefghij".chunked(4))

    // Verify list type behavior
    val chunks = "abcdef".chunked(2)
    println(chunks.size)
    println(chunks[0])
    println(chunks[1])
    println(chunks[2])

    // Partial last chunk
    val partial = "abcde".chunked(2)
    println(partial)
    println(partial.size)
    println(partial.last())

    // CharSequence.chunkedSequence(size)
    val chars: CharSequence = "abcdef"
    println(chars.chunkedSequence(2).toList())
    println(chars.chunkedSequence(4).toList())
    println("".chunkedSequence(3).toList())
    println(chars.chunkedSequence(2) { "" + it + "!" }.toList())
    println("abcdef".chunkedSequence(3) { "" + it }.toList())
    println(chars.windowedSequence(3, 2, false).toList())
    println(chars.windowedSequence(3, 2, true).toList())
    println("ab".windowedSequence(5, 1, true).toList())
    println(chars.windowedSequence(3, 2, true) { it.length }.toList())
    println("ab".windowedSequence(5, 1, true) { it.length }.toList())


    // Large chunk size
    println("x".chunked(1))
    println("xy".chunked(5))

    // chunked with transform
    println("abcdef".chunked(2) { it.toString().uppercase() })
    println("abcdefg".chunked(3) { it.length })

    // === windowed: basic ===
    println("abcde".windowed(3, 1))
    println("abcde".windowed(3, 2))
    println("abcde".windowed(2, 1))
    println("abcde".windowed(5, 1))

    // windowed: step larger than size
    println("abcdef".windowed(2, 3))

    // windowed: partialWindows = false (default)
    println("abcde".windowed(3, 2, false))

    // windowed: partialWindows = true
    println("abcde".windowed(3, 2, true))
    println("abcdef".windowed(4, 3, true))
    println("abcdefg".windowed(3, 2, true))

    // windowed: size equals string length
    println("abc".windowed(3, 1))
    println("abc".windowed(3, 1, true))

    // windowed: size > string length, partialWindows false
    println("ab".windowed(5, 1))

    // windowed: size > string length, partialWindows true
    println("ab".windowed(5, 1, true))

    // windowed: step = 1 (sliding window)
    println("hello".windowed(2))
    println("hello".windowed(3))

    // windowed with transform
    println("abcde".windowed(3, 2, true) { it.length })

    // windowed: empty string
    println("".windowed(3, 1))
    println("".windowed(3, 1, true))

    // windowed: single char
    println("x".windowed(1, 1))
    println("x".windowed(1, 1, true))

    // windowed: large step
    println("abcdefghij".windowed(2, 5))
    println("abcdefghij".windowed(2, 5, true))

    // windowed: step equals size (non-overlapping)
    println("abcdef".windowed(2, 2))
    println("abcdefg".windowed(2, 2))
    println("abcdefg".windowed(2, 2, true))
}

private fun case_string_compareto() {
    println("abc".compareTo("abc"))
    println("abc".compareTo("def"))
    println("def".compareTo("abc"))
    println("abc".compareTo("ABC", true))
    println("abc".compareTo("ABC", false))
}

private fun case_string_contains() {
    val s = "Hello World Hello"
    println(s.contains("World"))
    println(s.contains("world"))
    println(s.contains("world", true))
    println(s.contains("world", false))
    println(s.contains(""))
    println(s.contains("", true))
    println(s.contains("xyz"))
    println("Hello" in s)
    println("xyz" in s)
    val cs: CharSequence = s
    println(cs.contains("World"))
    println(cs.contains("world", true))
}

private fun case_string_conversions() {
    println("true".toBooleanStrictOrNull())   // true
    println("false".toBooleanStrictOrNull())  // false
    println("yes".toBooleanStrictOrNull())    // null
    println("True".toBooleanStrictOrNull())   // null (strict = case-sensitive)

    println("127".toByte())    // 127
    println("-128".toByte())   // -128
    println("200".toByteOrNull())  // null (out of range)

    println("32767".toShort())  // 32767
    println("32767".toShortOrNull())  // 32767
    println("99999".toShortOrNull())  // null (out of Short range)
    println("abc".toShortOrNull())  // null
}

private fun case_string_decode_to_string_jvm() {
    println(byteArrayOf(65, 66).decodeToString())
    println(byteArrayOf(0xE3.toByte(), 0x81.toByte(), 0x82.toByte()).decodeToString())
    println(byteArrayOf().decodeToString())

    val malformed = byteArrayOf(0xC3.toByte(), 0x28)
    println(malformed.decodeToString())
}

private fun case_string_equality_content() {
    val nullableNull: String? = null
    val nullableA: String? = "abc"
    val nullableUpper: String? = "ABC"

    println("abc".equals("abc"))
    println("abc".equals("ABC"))
    println("abc".equals("ABC", true))
    println("abc".equals("ABC", false))
    println("abc".equals(null))
    println(nullableNull.contentEquals(null))
    println(nullableNull.contentEquals(nullableA))
    println(nullableA.contentEquals(nullableUpper))
    println(nullableA.contentEquals(nullableUpper, true))
    println(nullableA.contentEquals(nullableUpper, false))
}

private fun case_string_find() {
    val text = "a1b2"
    println(text.find { it >= '0' && it <= '9' })
    println(text.findLast { it >= '0' && it <= '9' })
    println(text.find { it == 'z' })
    println("".find { true })

    val chars = "Kotlin"
    println(chars.find { it == 't' })
    println(chars.findLast { it == 'o' })
}

private fun case_string_fold() {
    val s = "Hello"

    println(s.fold(0) { acc, c -> acc + c.code })
    println(s.fold("") { acc, c -> acc + c.uppercaseChar() })
    println("".fold(42) { acc, c -> acc + c.code })

    println(s.foldIndexed(0) { index, acc, c -> acc + index * c.code })
    println(s.foldIndexed("") { index, acc, c -> "$acc$index:$c " })
    println("".foldIndexed(-1) { index, acc, c -> acc + index })

    println(s.foldRight(0) { c, acc -> acc + c.code })
    println(s.foldRight("") { c, acc -> acc + c.uppercaseChar() })
    println("".foldRight(42) { c, acc -> acc + c.code })

    println(s.foldRightIndexed(0) { index, c, acc -> acc + index * c.code })
    println(s.foldRightIndexed("") { index, c, acc -> "$acc$index:$c " })
    println("".foldRightIndexed(-1) { index, c, acc -> acc + index })
}

private fun case_string_format_boolean() {
    println("%b %B".format(true, false))
    println("%b %b".format("", 0))
}

// String.format is a companion member in the Kotlin stdlib. The real stdlib
// ships it @InlineOnly (no bytecode), so the compiler must still bind the
// companion overload and lower it to java/lang/String.format. Previously the
// call fell back to the String.format extension and coerced the companion
// object to String, crashing with a ClassCastException at runtime.
private fun case_string_format_companion() {
    println(String.format("%08x", 255))
    println(String.format("%s-%d", "ab", 7))
    println(String.format("%.2f", 3.14159))
    println(String.format("%s", null))
}

private fun case_string_format_decimal_rounding() {
    println("%.2f".format(1.005))
    println("%.1f".format(0.25))
    println("%.1f".format(0.35))
    println("%.0f".format(0.5))
    println("%.0f".format(2.5))
    println("%.2f".format(2.675))
    println("%.3f".format(1.0005))
    println("%.20f".format(0.1))
    println("%.2e".format(1.005))
    println("%.17g".format(0.1))
}

private fun case_string_format_integer_width() {
    println("%x".format(-1))
    println("%x".format(-1L))
    println("%X".format(-1))
    println("%o".format(-8))
    println("%o".format(-8L))
    println("%X".format(255))
    println("%o".format(8))
}

private fun case_string_format_java_compat() {
    println("%g".format(0.0001234))
    println("%f".format(Double.NaN))
    println("%.2f".format(Double.POSITIVE_INFINITY))
    println("%(d".format(-5))
    println("%a".format(1.0))
}

private fun case_string_format_null() {
    val x: Any? = null
    println("%s:%s".format(x, "ok"))
}

private fun case_string_format_positional() {
    println("%2\$s:%1\$d".format(7, "age"))
}

private fun case_string_format_spread() {
    val values = arrayOf("left", "right")
    println("%s %s".format(*values))

    val mixed = arrayOf("age", "7")
    println("%s:%s".format(*mixed))
}

private fun case_string_format_string_precision() {
    fun codes(value: String) = value.map { it.code }.joinToString(",")

    // U+10000 is two UTF-16 units; precision 3 cuts after the high surrogate.
    val supplementary = "ab\uD800\uDC00cd"
    println(codes("%.3s".format(supplementary)))
    println(codes("%.2s".format(supplementary)))
    println(codes("%.4s".format(supplementary)))

    // NFD "é" is e + combining acute (two UTF-16 units).
    val combining = "e\u0301abc"
    println(codes("%.3s".format(combining)))
    println(codes("%.1s".format(combining)))

    println("%.3s".format("hello"))
    println("%.0s".format("hello").length)
    println("%.10s".format("hi"))
    println("%.2S".format("abcd"))
}

private fun case_string_get() {
    val s = "hello"
    println(s.get(0))
    println(s.get(1))
    println(s.get(4))
    println(s[0])
    println(s[1])
    println(s[4])
}

private fun case_string_hof_scalars() {
    val text = "abca"
    val charSequence: CharSequence = text

    println(text.count { it == 'a' })
    println(charSequence.count { it > 'b' })
    println("".any { true })
    println(text.any { it == 'c' })
    println(charSequence.all { it >= 'a' && it <= 'z' })
    println(text.none { it == 'z' })
    println(text.indexOfFirst { it == 'c' })
    println(charSequence.indexOfLast { it == 'a' })
}

private fun case_string_indent() {
    val text = "Hello\nWorld"
    val block = "\n    Hello\n      World\n"
    val margin = "\n    |Hello\n    |World\n"
    println(block.trimIndent())
    println(margin.trimMargin())
    println(margin.trimMargin("|"))
    println(text.prependIndent())
    println(text.prependIndent("  "))
    println(text.prependIndent(">>"))
    // Blank-line semantics (kotlin.stdlib): shorter blank → indent only;
    // blank already >= indent length is preserved unchanged.
    println("a\n\nb".prependIndent("  "))
    println("a\n  \nb".prependIndent(" "))
    println("  Hello\n  World".replaceIndent("    "))
    println("  Hello\n  World".replaceIndent())
    println(margin.replaceIndentByMargin("> ", "|"))
    println(margin.replaceIndentByMargin())
}

private fun case_string_index_out_of_bounds_exception() {
    try {
        "abc"[5]
    } catch (e: StringIndexOutOfBoundsException) {
        println("SIOOBE")
    } catch (e: IndexOutOfBoundsException) {
        println("IOOBE")
    }

    try {
        "abc"[-1]
    } catch (e: ArrayIndexOutOfBoundsException) {
        println("wrong array sibling")
    } catch (e: java.lang.StringIndexOutOfBoundsException) {
        println("qualified SIOOBE")
    }

    try {
        "abc"[3]
    } catch (e: IndexOutOfBoundsException) {
        println("parent")
    }

    try {
        throw ArrayIndexOutOfBoundsException("array")
    } catch (e: StringIndexOutOfBoundsException) {
        println("wrong string sibling")
    } catch (e: IndexOutOfBoundsException) {
        println("array parent")
    }

    println(StringIndexOutOfBoundsException().message)
    println(StringIndexOutOfBoundsException("explicit").message)
    println(StringIndexOutOfBoundsException(null).message)
    println(StringIndexOutOfBoundsException(-5).message)
    println(StringIndexOutOfBoundsException(Int.MIN_VALUE).message)
    println(StringIndexOutOfBoundsException(Int.MAX_VALUE).message)

    try {
        throw StringIndexOutOfBoundsException(5)
    } catch (e: StringIndexOutOfBoundsException) {
        println(e.message)
        println(e is IndexOutOfBoundsException)
    }

    val value: Throwable = StringIndexOutOfBoundsException("typed")
    println(value is StringIndexOutOfBoundsException)
    println(value is IndexOutOfBoundsException)
    println(value is ArrayIndexOutOfBoundsException)
    println((value as java.lang.StringIndexOutOfBoundsException).message)
    try {
        throw StringIndexOutOfBoundsException("thrown")
    } catch (e: IllegalArgumentException) {
        println("wrong unrelated sibling")
    } catch (e: StringIndexOutOfBoundsException) {
        println(e.message)
    }
}

private fun case_string_indexof_advanced() {
    val s = "hello world hello"
    println(s.indexOf("hello"))
    println(s.lastIndexOf("hello"))
    println(s.indexOf("hello", 1))
    println(s.indexOf("xyz"))
    println(s.indexOfFirst { it == 'o' })
    println(s.indexOfLast { it == 'o' })
    println(s.indexOfFirst { it == 'z' })
}

private fun case_string_indexof_char() {
    val text: CharSequence = "Kotlin"
    println(text.indexOf('o', 0, false))
    println(text.indexOf('k', 0, true))
    println("hello".indexOf('l', 0, false))
    println("hello".indexOf('l', 3, false))
    println("hello".indexOf('l', 4, false))
    println("hello".indexOf('x', 0, false))
    println("hello".indexOf('H', 0, true))
    println("".indexOf('a', 0, false))
    println("abc".indexOf('a', -1, false))
    println("abc".indexOf('a', 5, false))
    println("abc".indexOf('a'))
}

private fun case_string_indexoffirst_indexoflast() {
    val s = "banana"
    println(s.indexOfFirst { it == 'a' })
    println(s.indexOfLast { it == 'a' })
    println(s.indexOfFirst { it == 'z' })
    println(s.indexOfLast { it == 'z' })
    println("".indexOfFirst { it == 'a' })
    println("".indexOfLast { it == 'a' })
    val cs: CharSequence = s
    println(cs.indexOfFirst { it == 'n' })
    println(cs.indexOfLast { it == 'n' })
    println(s.indexOfFirst { it.isUpperCase() })
}

// SLOP-007: `CharSequence.isBlank` in the bundled stdlib used an ASCII-only
// private whitespace helper (space/tab/LF/CR), so vertical tab (U+000B), the
// 0x1C-0x1F separators, and NBSP (U+00A0, SPACE_SEPARATOR category) were not
// treated as blank, unlike kotlinc. This case pins the Unicode-aware behavior
// after delegating to Char.isWhitespace() (CharPredicates.kt).

private fun case_string_is_blank_unicode() {
    println("\u000B".isBlank())
    println("\u00A0 ".isBlank())
    println("\u001C".isBlank())
    println(" \t\r\n".isBlank())
    println("".isBlank())
    println("x ".isBlank())
    println("\u000B".isNotBlank())
    val blankOnly: String? = "\u00A0\u000B "
    println(blankOnly.isNullOrBlank())
    val absent: String? = null
    println(absent.isNullOrBlank())
}

private fun case_string_is_char_sequence_runtime_built() {
    val concatenated = "he" + "llo"
    println(concatenated is CharSequence)
    println(StringBuilder("x").toString() is CharSequence)
    println(buildString { append("y") } is CharSequence)
    println(concatenated is Comparable<*>)
    val erased: Any = concatenated
    println(erased is CharSequence)
    println(erased is List<*>)
    println("literal" is CharSequence)
}

private fun case_string_is_empty_blank() {
    println(if ("".isEmpty()) "true" else "false")
    println(if ("x".isEmpty()) "true" else "false")
    println(if ("  ".isBlank()) "true" else "false")
    println(if ("x".isBlank()) "true" else "false")
    println(if ("".isNotEmpty()) "true" else "false")
    println(if ("x".isNotBlank()) "true" else "false")
}

fun main() {
    println("=== string_api_contract_negative_pad ===")
    case_string_api_contract_negative_pad()
    println("=== string_builder ===")
    case_string_builder()
    println("=== string_builder_capacity ===")
    case_string_builder_capacity()
    println("=== string_builder_index_out_of_bounds ===")
    case_string_builder_index_out_of_bounds()
    println("=== string_builder_insert_typed ===")
    case_string_builder_insert_typed()
    println("=== string_chunked_windowed ===")
    case_string_chunked_windowed()
    println("=== string_compareto ===")
    case_string_compareto()
    println("=== string_contains ===")
    case_string_contains()
    println("=== string_conversions ===")
    case_string_conversions()
    println("=== string_decode_to_string_jvm ===")
    case_string_decode_to_string_jvm()
    println("=== string_equality_content ===")
    case_string_equality_content()
    println("=== string_find ===")
    case_string_find()
    println("=== string_fold ===")
    case_string_fold()
    println("=== string_format_boolean ===")
    case_string_format_boolean()
    println("=== string_format_companion ===")
    case_string_format_companion()
    println("=== string_format_decimal_rounding ===")
    case_string_format_decimal_rounding()
    println("=== string_format_integer_width ===")
    case_string_format_integer_width()
    println("=== string_format_java_compat ===")
    case_string_format_java_compat()
    println("=== string_format_null ===")
    case_string_format_null()
    println("=== string_format_positional ===")
    case_string_format_positional()
    println("=== string_format_spread ===")
    case_string_format_spread()
    println("=== string_format_string_precision ===")
    case_string_format_string_precision()
    println("=== string_get ===")
    case_string_get()
    println("=== string_hof_scalars ===")
    case_string_hof_scalars()
    println("=== string_indent ===")
    case_string_indent()
    println("=== string_index_out_of_bounds_exception ===")
    case_string_index_out_of_bounds_exception()
    println("=== string_indexof_advanced ===")
    case_string_indexof_advanced()
    println("=== string_indexof_char ===")
    case_string_indexof_char()
    println("=== string_indexoffirst_indexoflast ===")
    case_string_indexoffirst_indexoflast()
    println("=== string_is_blank_unicode ===")
    case_string_is_blank_unicode()
    println("=== string_is_char_sequence_runtime_built ===")
    case_string_is_char_sequence_runtime_built()
    println("=== string_is_empty_blank ===")
    case_string_is_empty_blank()
}
