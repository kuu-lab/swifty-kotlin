import java.io.StringWriter

// Execution coverage for the string APIs checked by the RF-FIXTURE-022 Sema
// fixtures but not covered by stdlib_string_ops.kt / string_edge_cases.kt /
// string_indent.kt: affix removal, substringAfter family, blankness checks,
// first / firstOrNull on strings, equals / equalsIgnoreCase, and the
// replaceFirst / replaceRange family.
private fun case_negative_zero_double_member_render() {
    println((-0.0).toString())
    val z: Double = -0.0
    println(z.toString())
}

private fun case_negative_zero_float_member_render() {
    println((-0.0f).toString())
    val z: Float = -0.0f
    println(z.toString())
}

private fun case_tagged_any_sentinel_equality() {
    val minusZero: Double = -0.0
    val minLong: Long = Long.MIN_VALUE
    val topBit: ULong = 1UL shl 63
    val erasedDouble: Any = minusZero
    val erasedLong: Any = minLong
    val erasedULong: Any = topBit
    println(minusZero.equals(minusZero))
    println(erasedDouble.equals(minusZero))
    println(erasedDouble.equals(0.0))
    println(minLong.equals(minLong))
    println(erasedLong.equals(minLong))
    println(erasedLong.equals(null))
    println(topBit.equals(topBit))
    println(erasedULong.equals(topBit))
    println(erasedULong.equals(null))
    println(minusZero.hashCode())
    println(minLong.hashCode())
    println(topBit.hashCode())
}

fun migrationAnyNegZeroDouble(): Double = -0.0
fun migrationAnyNegZeroFloat(): Float = -0.0f
private fun case_negative_zero_return_value() {
    println(migrationAnyNegZeroDouble())
    println(migrationAnyNegZeroFloat())
}

private fun case_compiles_char_compare_to() {
    println('Z'.compareTo('A'))
    println('A'.compareTo('Z'))
    println('A'.compareTo('A'))
    val erased: Any = 'z'
    println((erased as Char).code)
    println((erased as Char).compareTo('a'))
}

private fun case_char_plus_int() {
    println(('a' + 1).code)
    println(('A' + 25).code)
}

private fun case_char_minus_int() {
    println(('b' - 1).code)
    println(('z' - 25).code)
}

private fun case_char_minus_char() {
    println('b' - 'a')
    println('a' - 'b')
    println('z' - 'a')
}

private fun case_char_range_for_each_ascending() {
    ('a'..'e').forEach { c -> println(c.code) }
}

private fun case_char_range_for_each_empty() {
    ('e'..'a').forEach { c -> println(c.code) }
    println("done")
}

private fun case_char_progression_for_each_descending() {
    ('e' downTo 'a').forEach { c -> println(c.code) }
}

private fun case_char_is_java_identifier_part_typical_values() {
    println('A'.isJavaIdentifierPart())
    println('5'.isJavaIdentifierPart())
    println('_'.isJavaIdentifierPart())
    println('$'.isJavaIdentifierPart())
    println(' '.isJavaIdentifierPart())
    println('+'.isJavaIdentifierPart())
}

private fun case_char_is_java_identifier_part_digit_allowed_but_start_forbids() {
    println('5'.isJavaIdentifierPart())
    println('5'.isJavaIdentifierStart())
}

private fun case_for_loop_char_range_explicit_char_type() {
    for (c in 'a'..'e') {
        val x: Char = c
        println(x.code)
    }
}

private fun case_char_predicate_helpers_match_expected_output() {
    println('A'.isLetter())
    println('1'.isDigit())
    println(' '.isWhitespace())
    println('7'.isLetterOrDigit())
}

private fun case_char_is_identifier_ignorable_matches_expected_output() {
    println('\u00AD'.isIdentifierIgnorable())
    println('A'.isIdentifierIgnorable())
}

private fun case_char_is_surrogate_matches_expected_output() {
    println('\uD800'.isSurrogate())
    println('\uDFFF'.isSurrogate())
    println('A'.isSurrogate())
}

private fun case_char_is_title_case_matches_expected_output() {
    println('\u01C5'.isTitleCase())
    println('A'.isTitleCase())
}

private fun case_char_case_conversion_helpers_handle_unicode_mappings() {
    println('ß'.uppercase())
    println('ǆ'.titlecase())
    println('İ'.lowercase())
}

private fun case_string_get_by_index() {
    println("hello"[1].code)
    println("world"[0].code)
}

private fun case_for_loop_string_iteration_member_call() {
    for (ch in "abc") {
        println(ch.digitToIntOrNull(16))
    }
}

private fun case_for_loop_string_iteration_explicit_char_type() {
    for (ch in "abc") {
        val x: Char = ch
        println(x.digitToIntOrNull(16))
    }
}

private fun case_for_loop_until_range_indexed_string_char_member_call() {
    val hex = "abc"
    for (i in 0 until hex.length) {
        val ch = hex[i]
        println(ch.digitToIntOrNull(16))
    }
}

private fun case_for_loop_until_range_explicit_int_type() {
    for (i in 0 until 3) {
        val x: Int = i
        println(x)
    }
}

private fun case_string_capitalize_titlecases_first_char() {
    println("hello".capitalize())
    println("world".capitalize())
    println("abc def".capitalize())
}

private fun case_string_capitalize_uses_digraph_titlecase() {
    println("ǆenan".capitalize())
    println("ǉubǉana".capitalize())
    println("ǌegoš".capitalize())
    println("ǳuro".capitalize())
}

private fun case_string_capitalize_preserves_non_lowercase_first_char() {
    println("ǅenan".capitalize())
    println("Ǆenan".capitalize())
    println("ᾈbc".capitalize())
    println("1abc".capitalize())
    println("😀abc".capitalize())
}

private fun case_string_capitalize_preserves_uppercase_expansions() {
    println("ßeta".capitalize())
    println("ﬃle".capitalize())
    println("ᾀbc".capitalize())
}

private fun case_string_capitalize_handles_edge_cases() {
    println("".capitalize())
    println("Hello".capitalize())
    println("A".capitalize())
}

private fun case_string_pure_kotlin_encoding_and_string_builder_operations() {
    val text = "Hello, Kotlin!"
    val bytes = text.toByteArray()
    println(bytes.size)
    val bytes2 = text.encodeToByteArray()
    println(bytes2.size)

    val decoded1 = bytes.decodeToString()
    println(decoded1)
    val decoded2 = bytes.decodeToString(7, 13)
    println(decoded2)

    val strFromBytes = String(bytes)
    println(strFromBytes)

    val sb = StringBuilder("abc")
    println(sb.toString())
    sb.clear()
    println(sb.length)
    sb.append("def")
    println(sb.toString())
}

private fun case_string_index_of_last_uses_runtime_helper() {
    println("abcabc".indexOfLast { it == 'b' })
    println("abcabc".indexOfLast { it == 'z' })
    println("hello".indexOfLast { it == 'l' })
    println("".indexOfLast { it == 'a' })
}

private fun case_string_remove_prefix_suffix_surrounding() {
    // removePrefix
    println("HelloWorld".removePrefix("Hello"))
    println("HelloWorld".removePrefix("Goodbye"))
    println("prefix".removePrefix("prefix"))

    // removeSuffix
    println("HelloWorld".removeSuffix("World"))
    println("HelloWorld".removeSuffix("Earth"))
    println("suffix".removeSuffix("suffix"))

    // removeSurrounding(delimiter) — both ends must match the same delimiter
    println("***star***".removeSurrounding("***"))
    println("[bracketed]".removeSurrounding("["))
    println("ab".removeSurrounding("ab"))

    // removeSurrounding(prefix, suffix) — prefix and suffix can differ
    println("<div>content</div>".removeSurrounding("<div>", "</div>"))
    println("[item]".removeSurrounding("[", "]"))
    println("no-match".removeSurrounding("<", ">"))
}

private fun case_string_replace_overloads() {
    println("hello world".replace('l', 'r'))
    println("Hello World".replace("hello", "Hi", ignoreCase = true))
    println("Hello World".replace("hello", "Hi", ignoreCase = false))
    println("Hello World".replace('h', 'J', ignoreCase = true))
    println("Hello World".replace('H', 'J', ignoreCase = false))
}

private fun case_string_slice_uses_range_and_iterable_runtime_helpers() {
    val s = "hello world"
    println(s.slice(0..4))
    println(s.slice(6..10))
    println(s.slice(0 until 5))
    println(s.slice(listOf(0, 1, 4)))

    val r = 0..4
    println(s.slice(r))

    println("abcde".slice(1..3))
    println("abcde".slice(listOf(4, 2, 0)))
}

private fun case_string_slice_empty_range() {
    println("hello".slice(0 until 0))
    println("hello".slice(2..1))
}

private fun case_string_literal_preserves_isolated_surrogate_escapes_as_utf16_code_units() {
    println("\uD83D".length)
    println("\uD83D".first().code)
    println(("\uD83D" + "\uDE00").length)
    println("x\uD83Dy".length)
    println("\uDC00".length)
    println("\uDC00".first().code)
    println("\uD83D\uDE00".length)
    println("\uD83D\uDE00" == "😀")
    println("\uFFFF".first().code)
    println('\uD83D'.code)
}

private fun case_string_affixes_replace() {
    println("hello".removePrefix("he"))
    println("hello".removeSuffix("lo"))
    println("[hello]".removeSurrounding("[", "]"))
    println("**foo**".removeSurrounding("*"))
    println("hello.world.kt".substringAfter("."))
    println("hello.world.kt".substringAfterLast("."))

    println("".isEmpty())
    println("x".isNotEmpty())
    println("  ".isBlank())
    println("x".isNotBlank())

    println("hello".first())
    println("".firstOrNull())

    println("abc".equals("abc"))
    println("abc".equals("ABC", ignoreCase = true))

    println("abcabc".replaceFirst("abc", "X"))
    println("abcABC".replaceFirst("abc", "X", ignoreCase = true))
    println("hello".replaceRange(0..2, "HE"))
}

private fun case_string_builder_get_chars_native() {
    val text = StringBuilder("A\uD83D\uDE00B")
    val buffer = charArrayOf('_', '_', '_', '_')
    text.getChars(1, 3, buffer, 1)
    println(buffer.concatToString())
    val splitUnits = charArrayOf('_', '_')
    text.getChars(1, 2, splitUnits, 0)
    text.getChars(2, 3, splitUnits, 1)
    println("utf16:${splitUnits[0].code},${splitUnits[1].code}")
    text.getChars(4, 4, buffer, 4)
    println(buffer.concatToString())

    fun invalid(name: String, from: Int, to: Int, destination: Int) {
        try {
            text.getChars(from, to, buffer, destination)
            println("$name:accepted")
        } catch (error: StringIndexOutOfBoundsException) {
            println("$name:string")
        } catch (error: IndexOutOfBoundsException) {
            println("$name:index")
        }
    }
    invalid("from", -1, 1, 0)
    invalid("sourceBeforeDestination", -1, 1, -1)
    invalid("reversed", 3, 1, 0)
    invalid("end", 0, 5, 0)
    invalid("maxSource", Int.MAX_VALUE, Int.MAX_VALUE, 0)
    invalid("destination", 0, 2, 3)
    invalid("negativeDestination", 0, 1, -1)
    invalid("minDestination", 0, 1, Int.MIN_VALUE)
    invalid("largeDestination", 0, 1, Int.MAX_VALUE)
    invalid("emptyOutside", 4, 4, 5)
    println(buffer.concatToString())

    val absent: CharArray? = null
    try {
        text.getChars(0, 1, absent, 0)
        println("null:accepted")
    } catch (error: NullPointerException) {
        println("null:rejected")
    }
    try {
        text.getChars(4, 4, absent, -1)
        println("nullBeforeDestination:accepted")
    } catch (error: NullPointerException) {
        println("nullBeforeDestination:null")
    }
    try {
        text.getChars(-1, 1, absent, 0)
        println("sourceBeforeNull:accepted")
    } catch (error: StringIndexOutOfBoundsException) {
        println("sourceBeforeNull:string")
    }
}

private fun case_string_builder_ksp311() {
    val typed = StringBuilder()
    typed.append("A")
        .append('-')
        .append(true)
        .append('-')
        .append(42)
        .append('-')
        .append(1234567890123L)
        .append('-')
        .append(3.5f)
        .append('-')
        .append(4.25)
    println(typed.toString())

    val lines = StringBuilder("first")
    lines.appendLine()
    lines.appendLine("second")
    println(lines.toString())

    println(StringBuilder("ab").appendRange("WXYZ", 1, 3).toString())
    println(StringBuilder("ab").insertRange(1, "WXYZ", 1, 3).toString())
    println(StringBuilder("abcd").setRange(1, 3, "XY").toString())
    println(StringBuilder("abcd").deleteRange(1, 3).toString())
    println(StringBuilder("abc").deleteAt(1).toString())
    println(StringBuilder("abc").reverse().toString())

    val op = StringBuilder("abc")
    op[1] = 'X'
    println(op.toString())

    val strings = StringBuilder()
    strings.append("left", "-", null, "-", "right")
    println(strings.toString())

    val anys = StringBuilder()
    anys.append(1, "-", true, "-", null)
    println(anys.toString())
}

private fun case_string_char_to_hashset() {
    println("ab".toHashSet())

    val chars: CharSequence = "ab"
    println(chars.toHashSet())

    println("aba".toHashSet())
}

private fun case_string_chunked_windowed_transform() {
    println("abcdefg".chunked(3) { it.length })
    println("abcde".windowed(3, 2, true) { it.length })

    println("".chunked(3) { it.length })
    println("".windowed(3, 1, true) { it.length })

    println("hi".chunked(100) { it.length })
    println("hi".windowed(100, 1, true) { it.length })

    println("abcde".windowed(3, 2, false) { it.length })

    val chars: CharSequence = "abcdefg"
    println(chars.chunked(3) { it.length })
    println(chars.windowed(3, 2, true) { it.length })

    println("abcde".windowed(size = 3, step = 2, partialWindows = true) { window -> window.length })

    // Trailing lambda with defaulted middle parameters skipped
    // (kotlinc: step = 1, partialWindows = false).
    println("hello".windowed(2) { it.length })
    println("hello".windowed(3, 2) { it.length })
    println(chars.windowed(2) { it.length })
    println(chars.windowed(3, 2) { it.length })
    println("hello".windowedSequence(2) { it.length }.toList())
    println("hello".windowedSequence(3, 2) { it.length }.toList())
}

// KSP-409: String collection conversions and iterator helpers are bundled Kotlin source.
private fun case_string_collection_conversions() {
    val text = "caba"
    println(text.toList().size)
    println(text.toMutableList().size)
    println(text.toCharArray().size)

    val destination = mutableListOf<Char>('!')
    text.toCollection(destination)
    println(destination.size)
    println(text.toSortedSet().size)

    var iterated = ""
    for (character in text) iterated += character
    println(iterated)

    println(text.asIterable().toList().size)
    println(text.asSequence().toList().size)
    println(text.withIndex().toList().size)

    println("".toMutableList().size)
}

private fun case_string_decode_to_string() {
    val ascii = byteArrayOf(72, 101, 108, 108, 111)
    println(ascii.decodeToString())

    val hiraganaA = byteArrayOf((-29).toByte(), (-127).toByte(), (-126).toByte())
    println(hiraganaA.decodeToString())

    val sliceSource = "abcdef".encodeToByteArray()
    println(sliceSource.decodeToString(1, 4))
    println(sliceSource.decodeToString(0, sliceSource.size, true))

    val malformed = byteArrayOf((-61).toByte(), 40.toByte())
    println(malformed.decodeToString(0, malformed.size, false))
    try {
        println(malformed.decodeToString(0, malformed.size, true))
    } catch (e: Throwable) {
        println("caught")
    }

    try {
        println(ascii.decodeToString(-1, 1))
    } catch (e: Throwable) {
        println("bounds")
    }
}

private fun case_match_group_index() {
    val r = Regex("(\\w+)-(\\w+)")
    val m = r.find("hello-world")
    println(m?.groups?.get(0)?.value)
    println(m?.groups?.get(1)?.value)
    println(m?.groups?.get(2)?.value)
}

private fun case_match_group_named() {
    val r = Regex("(?<year>\\d{4})-(?<month>\\d{2})-(?<day>\\d{2})")
    val m = r.find("2025-06-09")
    println(m?.groups?.get("year")?.value)
    println(m?.groups?.get("month")?.value)
    println(m?.groups?.get("day")?.value)
    try {
        println(m?.groups?.get("missing"))
    } catch (e: IllegalArgumentException) {
        println("invalid-name")
    }
}

private fun case_match_group_size() {
    val r = Regex("(\\w+)-(\\w+)-(\\w+)")
    val m = r.find("a-b-c")
    println(m?.groups?.size)
    val r2 = Regex("\\w+")
    val m2 = r2.find("hello")
    println(m2?.groups?.size)
}

private fun case_match_group_regex_constructor() {
    val r = Regex("\\w+")
    println(r.containsMatchIn("hello world"))
    println(r.matches("hello"))
}

private fun case_match_group_value_range() {
    val group = MatchGroup("capture", 2..5)
    println(group.value)
    println(group.range.first)
    println(group.range.last)
}

private fun case_string_encode_charset() {
    // encodeToByteArray() — always UTF-8
    val utf8 = "Hello".encodeToByteArray()
    println(utf8.size)

    // toByteArray with Charsets
    val utf8Explicit = "Hello".toByteArray(Charsets.UTF_8)
    println(utf8Explicit.size)

    val ascii = "Hello".toByteArray(Charsets.US_ASCII)
    println(ascii.size)

    val iso = "Hello".toByteArray(Charsets.ISO_8859_1)
    println(iso.size)

    val utf16 = "Hello".toByteArray(Charsets.UTF_16)
    println(utf16.size)

    val utf16be = "Hello".toByteArray(Charsets.UTF_16BE)
    println(utf16be.size)

    val utf16le = "Hello".toByteArray(Charsets.UTF_16LE)
    println(utf16le.size)

    // Verify content: ASCII "A" in UTF-8 is [65]
    val a = "A".toByteArray(Charsets.UTF_8)
    println(a[0])
}

private fun case_string_encoding() {
    // toByteArray() default (UTF-8)
    val defaultBytes = "hello".toByteArray()
    println(defaultBytes.size)

    // toByteArray(Charsets.UTF_8)
    val utf8Bytes = "hello".toByteArray(Charsets.UTF_8)
    println(utf8Bytes.size)

    // toByteArray(Charsets.ISO_8859_1)
    val isoBytes = "hello".toByteArray(Charsets.ISO_8859_1)
    println(isoBytes.size)

    // toByteArray(Charsets.UTF_16) — includes BOM (2 bytes) + 2 bytes per char = 12 bytes for "hello"
    val utf16Bytes = "hello".toByteArray(Charsets.UTF_16)
    println(utf16Bytes.size)

    // Round-trip: String(ByteArray, Charset) decodes bytes back to string
    val bytes = "hello".toByteArray(Charsets.UTF_8)
    val decoded = String(bytes, Charsets.UTF_8)
    println(decoded)

    // Round-trip equality
    println("hello" == decoded)

    // toByteArray().size for ASCII
    val sizeCheck = "hello".toByteArray().size
    println(sizeCheck)

    // Verify byte values of ASCII "A" in UTF-8
    val aBytes = "A".toByteArray(Charsets.UTF_8)
    println(aBytes[0])

    // ISO-8859-1 byte values are same as UTF-8 for ASCII
    val isoA = "A".toByteArray(Charsets.ISO_8859_1)
    println(isoA[0])
}

private fun case_string_first_last_single() {
    println("hello".first())
    println("hello".last())
    println("x".single())
    println("".firstOrNull())
    println("".lastOrNull())
    println("".singleOrNull())
    try {
        println("".first())
    } catch (e: NoSuchElementException) {
        println("first empty: ${e.message}")
    }
    try {
        println("ab".single())
    } catch (e: IllegalArgumentException) {
        println("single many: ${e.message}")
    }
}

private fun case_string_firstnotnullof() {
    val s = "a1b2c3"

    println(s.firstNotNullOf { c -> if (c.isDigit()) c.digitToInt() else null })
    println(s.firstNotNullOfOrNull { c -> if (c.isDigit()) c.digitToInt() else null })
    println(s.firstNotNullOfOrNull { c -> if (c.isUpperCase()) c else null })

    try {
        s.firstNotNullOf { c -> if (c.isUpperCase()) c else null }
    } catch (e: NoSuchElementException) {
        println("firstNotNullOf none: ${e.message}")
    }
}

private fun case_string_format_byte_short_hex() {
    val b: Byte = -29
    val bm: Byte = -1
    val bp: Byte = 0x7f
    val sm: Short = -1
    val sn: Short = -30000
    val sp: Short = 0x7fff
    val im: Int = -29
    val lm: Long = -29L

    // JVM Formatter masks %x/%o to the boxed type's own width:
    // Byte -> 8 bits, Short -> 16 bits, Int -> 32 bits, Long -> 64 bits.
    println("%x".format(b))
    println("%02x".format(b))
    println("%04x".format(bm))
    println("%X".format(bm))
    println("%x".format(bp))
    println("%08x".format(bm))
    println("%5x".format(bm))
    println("%-8x|".format(bm))
    println("%#x".format(bm))
    println("%#o".format(bm))
    println("%x".format(Byte.MIN_VALUE))
    println("%o".format(Byte.MIN_VALUE))
    println("%o".format(bm))

    println("%x".format(sm))
    println("%02x".format(sn))
    println("%04x".format(sm))
    println("%X".format(sp))
    println("%08x".format(sm))
    println("%x".format(Short.MIN_VALUE))
    println("%o".format(sm))

    println("%x".format(im))
    println("%04x".format(im))
    println("%x".format(lm))
    println("%016x".format(-1L))
    println("%o".format(im))
    println("%o".format(lm))

    // %d keeps the signed value (no masking).
    println("%d".format(b))
    println("%d".format(bm))
    println("%d".format(sm))
    println("%05d".format(b))
    println("%(d".format(b))
    println("%d".format(200.toByte()))

    // Companion-object call form and argument indexing.
    println(String.format("%02x", bm))
    println("%1\$x %1\$x".format(bm))
    println("%2\$x %1\$x".format(bm, sm))
    println("%x %<X".format(bm))
    println("%02x %04x %08x %016x".format(bm, sm, im, -1L))
    println("%5.3s-%02x".format("abcdef", b))
}

private fun case_string_format_hash_hex_datetime() {
    println(String.format("%h", "abc"))
    println(String.format("%h %h", "abc", null))
    println(String.format("%H", "abc"))
    println(String.format("%8h", "abc"))
    println(String.format("%a", 1.5))
    println(String.format("%s %h", 42, 42))
    println(String.format("%tQ", 1700000000123L))
    println(String.format("%ts", 1700000000123L))
}

private fun case_string_format_previous_arg() {
    println(String.format("%s %<s", "x"))
    println(String.format("%d|%03d|%<d", 7, 8))
    println(String.format("%1\$s %<s", "a"))
    println("%s %s %<s %<s".format("a", "b", "c"))
    println("%s %<s %s".format("a", "b"))
    println("%2\$s %s %<s".format("a", "b", "c"))
    println("%d %<05d %<d".format(42))
    println("%s %<d".format(7))
    println("%s|%<5s|%-<5s".format("x"))
    println("%s %2\$<s".format("a", "b"))
}

private fun case_string_get_or_null() {
    val s = "hello"
    println(s.getOrNull(0))   // h
    println(s.getOrNull(4))   // o
    println(s.getOrNull(5))   // null
    println(s.getOrNull(-1))  // null
}

private fun case_string_ignore_case_final_sigma() {
    println("ς".startsWith("σ", ignoreCase = true))
    println("ς".endsWith("σ", ignoreCase = true))
    println("aςb".indexOf("σ", ignoreCase = true))
    println("aςb".lastIndexOf("σ", ignoreCase = true))
    println("ς".contentEquals("σ", ignoreCase = true))
    println("ς".equals("σ", ignoreCase = true))
    println("ς".compareTo("σ", ignoreCase = true))
}

private fun case_string_indexofany() {
    val text: CharSequence = "Kotlin"
    println(text.indexOfAny(charArrayOf('t', 'x'), 0, false))
    println(text.indexOfAny(charArrayOf('k'), 0, true))
    println("abc".indexOfAny(charArrayOf('x'), 0, false))
    println("abc".indexOfAny(charArrayOf('a'), 5, false))
    println("abc".indexOfAny(charArrayOf('B'), 0, true))
    println(text.indexOfAny(listOf("lin", "zz"), 0, false))
    println(text.indexOfAny(listOf("ko"), 0, true))
    println("abc".indexOfAny(listOf("x", "bc"), 0, false))
    println("abc".indexOfAny(listOf(""), 2, false))
    println("abc".indexOfAny(listOf("a"), 5, false))
}

private fun case_string_intern() {
    val a = "he" + "llo"
    println(a.intern() == "hello")
    println("already".intern() == "already")
}

private fun case_string_lastindexofany() {
    val text: CharSequence = "Kotlin"
    println(text.lastIndexOfAny(charArrayOf('t', 'o'), 5, false))
    println(text.lastIndexOfAny(charArrayOf('k'), 5, true))
    println("abca".lastIndexOfAny(charArrayOf('a'), 2, false))
    println("abc".lastIndexOfAny(charArrayOf('x'), 2, false))
    println("abc".lastIndexOfAny(charArrayOf('C'), 2, true))
    println("abc".lastIndexOfAny(charArrayOf('a'), -1, false))
    println(text.lastIndexOfAny(listOf("ot", "li"), 5, false))
    println(text.lastIndexOfAny(listOf("KO"), 5, true))
    println("abc".lastIndexOfAny(listOf("x", "bc"), 2, false))
    println("abc".lastIndexOfAny(listOf(""), 5, false))
    println("abc".lastIndexOfAny(listOf(""), 2, false))
    println("abc".lastIndexOfAny(listOf("a"), -1, false))
}

private fun case_string_linesequence_lazy() {
    // Test lazy semantics of lineSequence()
    // lineSequence() should be lazy - lines are computed only when consumed

    val largeText = "line1\nline2\nline3\nline4\nline5"

    // Test 1: Take only first element - should not compute all lines
    val firstLine = largeText.lineSequence().first()
    println("First line: $firstLine")

    // Test 2: Take only first 2 elements - should be efficient
    val firstTwoLines = largeText.lineSequence().take(2).toList()
    println("First two lines: $firstTwoLines")

    // Test 3: Compare with lines() which computes all lines immediately
    val allLines = largeText.lines()
    println("All lines: $allLines")

    // Test 4: Empty string handling
    val emptySequence = "".lineSequence()
    println("Empty sequence first: ${emptySequence.firstOrNull()}")
    println("Empty sequence toList: ${emptySequence.toList()}")

    // Test 5: Single line without newline
    val singleLine = "single line"
    println("Single line sequence: ${singleLine.lineSequence().toList()}")
    println("Single line lines: ${singleLine.lines()}")
}

// STDLIB-STRING-????: String materialization basics (toList / toCharArray / withIndex).
private fun case_string_materialization() {
    println("abc".toList())
    println("abc".toCharArray()[0])
    println("ab".withIndex().toList())
}

private fun case_string_replace_first_char_char_sequence() {
    println("hello".replaceFirstChar { it.uppercase() })
    println("hello".replaceFirstChar { it.uppercaseChar() })
    println("hello".replaceFirstChar(Char::titlecase))

    // KUU-654: Char.lowercase()/uppercase() return String, so they must bind to
    // replaceFirstChar((Char) -> CharSequence).
    println("aBc".replaceFirstChar { it.lowercase() })
    println("aBc".replaceFirstChar { it.uppercase() })
    println("".replaceFirstChar { it.lowercase() })
    println("x".replaceFirstChar { "YY" })
    println("aBc".replaceFirstChar { it.lowercaseChar() })
}

private fun case_string_replace_first_range() {
    // replaceFirst
    println("abcabc".replaceFirst("abc", "X"))
    println("hello".replaceFirst("l", "L"))

    // replaceRange(range) — IntRange, inclusive end
    println("hello".replaceRange(0..2, "HE"))
    println("kotlin".replaceRange(1..4, "ava"))

    // replaceRange(startIndex, endIndex) — exclusive end (STDLIB-TEXT-FN-062)
    println("hello".replaceRange(0, 3, "HE"))
    println("kotlin".replaceRange(1, 5, "ava"))
}

private fun case_string_sequence_bool() {
    println("hello".asSequence().toList())
    println("a".singleOrNull())
    println("ab".singleOrNull())
    println("".singleOrNull())
    println("true".toBooleanStrict())
    println("false".toBooleanStrict())
    try { "yes".toBooleanStrict() } catch (e: IllegalArgumentException) { println("caught: ${e.message}") }
}

private fun case_string_single_predicate_early_exit() {
    var calls = 0
    val failure = runCatching { "abacad".single { calls++; it == 'a' } }.exceptionOrNull()
    println("${failure?.javaClass?.simpleName} ${failure?.message} $calls")

    calls = 0
    println("${"abacad".singleOrNull { calls++; it == 'a' }} $calls")

    calls = 0
    println("${"xyz".single { calls++; it == 'y' }} $calls")

    calls = 0
    println("${"xyz".singleOrNull { calls++; it == 'q' }} $calls")

    val missing = runCatching { "xyz".single { it == 'q' } }.exceptionOrNull()
    println("${missing?.javaClass?.simpleName} ${missing?.message}")

    calls = 0
    val cs: CharSequence = StringBuilder("abacad")
    println("${cs.singleOrNull { calls++; it == 'a' }} $calls")
}

private fun case_string_split() {
    println("a,b,c".split(","))
    println("a,b,c,d".split(",", limit = 2))
    println("aXbxc".split("x", ignoreCase = true))
    println("aXbxc".split("x", ignoreCase = true, limit = 2))
    println("a,b,c".splitToSequence(",").toList())
    println("abc".split(""))
    println("abc".splitToSequence("").toList())
    println("abc".split("", limit = 2))
    println("abc".split("", ignoreCase = true))
}

private fun case_string_substring_slice_range() {
    // substring(startIndex)
    println("hello".substring(2))
    println("hello".substring(0))
    println("hello".substring(5) + "|")

    // substring(startIndex, endIndex)
    println("hello".substring(1, 3))
    println("hello".substring(0, 5))
    println("hello".substring(2, 2) + "|")


    @Suppress("DEPRECATION")
    run {
        // subSequence delegates to substring; toString() keeps kotlinc parity
        // because the stdlib subSequence returns CharSequence (no CharSequence.plus).
        println("hello".subSequence(1, 3).toString())
        println("hello".subSequence(2, 2).toString() + "|")
    }

    // slice(IntRange)
    println("hello".slice(1..3))
    println("hello".slice(0 until 2))
    println("hello".slice(1 until 1) + "|")

    // slice(Iterable<Int>)
    println("hello".slice(listOf(0, 2, 4)))
    println("hello".slice(listOf<Int>()) + "|")

    // removeRange
    println("hello".removeRange(1, 3))
    println("hello".removeRange(1..2))
    println("hello".removeRange(2, 2))

    // replaceRange
    println("hello".replaceRange(1, 3, "XY"))
    println("hello".replaceRange(1..2, "XY"))
    println("hello".replaceRange(2, 2, "Z"))
    val replacement: CharSequence = StringBuilder("XY")
    println("hello".replaceRange(1, 3, replacement))

    // empty string
    println("".substring(0) + "|")
    println("".slice(0 until 0) + "|")

    // BMP Unicode (each character is a single UTF-16 code unit)
    val u = "こんにちは"
    println(u.substring(1, 3))
    println(u.slice(1..2))
    println(u.removeRange(1, 3))
    println(u.replaceRange(1, 3, "X"))

    // invalid indices throw IndexOutOfBoundsException
    try {
        "hello".substring(-1)
    } catch (e: IndexOutOfBoundsException) {
        println("substring negative ioobe")
    }
    try {
        "hello".substring(0, 10)
    } catch (e: IndexOutOfBoundsException) {
        println("substring endGtLength ioobe")
    }
    try {
        "hello".substring(3, 1)
    } catch (e: IndexOutOfBoundsException) {
        println("substring startGtEnd ioobe")
    }
    try {
        "hello".slice(listOf(0, 9))
    } catch (e: IndexOutOfBoundsException) {
        println("slice index ioobe")
    }

    // chaining
    println("hello world".substring(0, 5).slice(1..3))
    println("hello world".substring(6).removeRange(0, 2))
}

private fun case_string_tobytearray() {
    // Basic encodeToByteArray
    val abc = "abc".encodeToByteArray()
    println(abc.size)
    println(abc[0])
    println(abc[1])
    println(abc[2])

    // Empty string
    val empty = "".encodeToByteArray()
    println(empty.size)

    // ASCII printable characters
    val hello = "hello".encodeToByteArray()
    println(hello.size)
    println(hello.joinToString(","))

    // Digits
    val digits = "0123456789".encodeToByteArray()
    println(digits.size)
    println(digits[0])
    println(digits[9])

    // Special ASCII characters
    val special = "!@#".encodeToByteArray()
    println(special.size)
    println(special[0])
    println(special[1])
    println(special[2])

    // Newline and tab
    val whitespace = "\n\t\r".encodeToByteArray()
    println(whitespace.size)
    println(whitespace[0])
    println(whitespace[1])
    println(whitespace[2])

    // Multi-byte UTF-8 (2-byte: e.g. ñ = C3 B1)
    val twoByte = "\u00F1".encodeToByteArray()
    println(twoByte.size)
    println(twoByte[0])
    println(twoByte[1])

    // Multi-byte UTF-8 (3-byte: e.g. あ = E3 81 82)
    val threeByte = "あ".encodeToByteArray()
    println(threeByte.size)
    println(threeByte[0])
    println(threeByte[1])
    println(threeByte[2])

    // Multi-byte UTF-8 (4-byte: e.g. 𝄞 U+1D11E)
    val fourByte = "\uD834\uDD1E".encodeToByteArray()
    println(fourByte.size)
    println(fourByte[0])
    println(fourByte[1])
    println(fourByte[2])
    println(fourByte[3])

    // Mixed ASCII and multi-byte
    val mixed = "aあb".encodeToByteArray()
    println(mixed.size)

    // encodeToByteArray with startIndex and endIndex
    val partial = "Hello, World!".encodeToByteArray(0, 5)
    println(partial.size)
    println(partial.joinToString(","))

    // encodeToByteArray partial from middle
    val mid = "Hello, World!".encodeToByteArray(7, 12)
    println(mid.size)
    println(mid.joinToString(","))

    // encodeToByteArray with same start and end (empty result)
    val emptySlice = "Hello".encodeToByteArray(2, 2)
    println(emptySlice.size)

    // encodeToByteArray full range
    val full = "Hi".encodeToByteArray(0, 2)
    println(full.size)
    println(full.joinToString(","))

    // toByteArray alias
    val tba = "abc".toByteArray()
    println(tba.size)
    println(tba[0])

    // Verify encodeToByteArray and toByteArray produce same result
    val s = "test"
    val a = s.encodeToByteArray()
    val b = s.toByteArray()
    println(a.size == b.size)
    println(a.contentEquals(b))

    // String with null byte
    val withNull = "a\u0000b".encodeToByteArray()
    println(withNull.size)
    println(withNull[0])
    println(withNull[1])
    println(withNull[2])

    // Longer string
    val long = "The quick brown fox jumps over the lazy dog".encodeToByteArray()
    println(long.size)
}

private fun case_string_to_list_receivers() {
    // String literal receiver
    println("hello".toList())

    // empty string yields an empty list
    println("".toList())

    // CharSequence receiver resolves to the same conversion
    val cs: CharSequence = "abc"
    println(cs.toList())
}

private fun case_string_to_list_list_operations() {
    val chars = "hi".toList()
    println(chars.size)
    println(chars.first())
    println(chars.last())
}

private fun case_string_tobytearray_charset() {
    // No-arg toByteArray (UTF-8 default)
    val utf8Bytes = "abc".toByteArray()
    println(utf8Bytes.size)

    // Explicit Charsets.UTF_8
    val utf8Explicit = "hello".toByteArray(Charsets.UTF_8)
    println(utf8Explicit.size)

    // ISO-8859-1 (Latin-1) — ASCII range is same size
    val latin1Bytes = "hello".toByteArray(Charsets.ISO_8859_1)
    println(latin1Bytes.size)

    // US-ASCII
    val asciiBytes = "hello".toByteArray(Charsets.US_ASCII)
    println(asciiBytes.size)

    // UTF-16BE — 2 bytes per BMP char, no BOM
    val utf16beBytes = "ab".toByteArray(Charsets.UTF_16BE)
    println(utf16beBytes.size)

    // UTF-16LE — 2 bytes per BMP char, no BOM
    val utf16leBytes = "ab".toByteArray(Charsets.UTF_16LE)
    println(utf16leBytes.size)

    // Non-ASCII bytes must retain Kotlin's signed Byte representation.
    val utf8NonASCII = "é".toByteArray(Charsets.UTF_8)
    println(utf8NonASCII.contentToString())
    println(utf8NonASCII[0])
    println(utf8NonASCII[0].toInt())

    val latin1NonASCII = "é".toByteArray(Charsets.ISO_8859_1)
    println(latin1NonASCII.contentToString())

    val utf16NonASCII = "é".toByteArray(Charsets.UTF_16)
    println(utf16NonASCII.contentToString())

    // encodeToByteArray (always UTF-8)
    val encoded = "hello".encodeToByteArray()
    println(encoded.size)
}

private fun case_string_trimstart_trimend_predicate() {
    println("[" + "xxhelloxy".trim { it == 'x' || it == 'y' } + "]")
    println("[" + "xxhelloxy".trimStart { it == 'x' || it == 'y' } + "]")
    println("[" + "xxhelloxy".trimEnd { it == 'x' || it == 'y' } + "]")
    println("[" + "".trim { it == 'x' } + "]")
    println("[" + "aba".trim { it == 'a' } + "]")
}

// Unicode edge cases: lone surrogate halves in Char case conversion, simple
// (not full) case mapping, Char-wise ignoreCase replace, Final_Sigma, split by
// UTF-16 code units, and surrogate-safe commonPrefixWith/commonSuffixWith.
private fun case_string_unicode_case_split_edges() {
    // Char.uppercase/lowercase/titlecase on a surrogate half is the identity.
    val emoji = "😀x"
    println(emoji[0].uppercase()[0].code)
    println(emoji[1].lowercase()[0].code)
    println(emoji.replaceFirstChar { it.titlecase() } == emoji)

    // uppercaseChar/lowercaseChar use the simple mapping.
    println('İ'.lowercaseChar().code)
    println('ᾀ'.uppercaseChar().code)
    println('ß'.uppercaseChar().code)
    println("İ".equals("i", ignoreCase = true))

    // replace(Char, Char, ignoreCase) compares like Char.equals(ignoreCase).
    println("ςσΣ".replace('σ', '*', ignoreCase = true))
    println("ıi".replace('i', '*', ignoreCase = true))

    // Final_Sigma.
    println("ΟΔΟΣ".lowercase())
    println("Σ".lowercase())
    println("ΣΟ".lowercase())
    println("ΟΣ Ο".lowercase())

    // split compares UTF-16 code units: no canonical equivalence, no full folding.
    println("café".split("é").size)
    println("café".split("é").size)
    println("café".split("é").size)
    println("straße".split("SS", ignoreCase = true).size)
    println("aéb".split("é").size)
    println("a,b,,c".split(",").size)
    println("a,b,,c".split(",", limit = 2))
    println("aXbxc".split("x", ignoreCase = true))

    // commonPrefixWith/commonSuffixWith never split a surrogate pair.
    println("x😀".commonPrefixWith("x😁").length)
    println("a🈀".commonSuffixWith("b😀").length)
    println("ab😀".commonPrefixWith("ab😀c"))
}

private fun case_string_views_sequences() {
    val text = "ab\ncd"
    val chars = "abc"
    val charSequence: CharSequence = chars

    var linesCount = 0
    for (line in text.lines()) {
        linesCount += 1
    }
    println(linesCount)

    println(text.lineSequence().toList().size)
    println(chars.asSequence().toList().size)
    chars.asIterable()
    chars.withIndex()
    charSequence.withIndex()
    println("views-ok")
}

private fun case_string_withindex() {
    for (iv in "hello".withIndex()) {
        println(iv)
    }

    for (iv in "".withIndex()) {
        println(iv)
    }
    println("done")
}

private fun case_string_zipwithnext_transform() {
    val s = "abcde"

    println(s.zipWithNext())

    val pairs = s.zipWithNext { a, b -> "$a$b" }
    println(pairs)

    println("".zipWithNext { a, b -> "$a$b" })
    println("x".zipWithNext { a, b -> "$a$b" })
}

private fun case_string_replace_remove_ranges() {
    // replaceFirst — only the first occurrence is replaced
    println("hello world hello".replaceFirst("hello", "hi"))
    println("hello world".replaceFirst("xyz", "abc"))

    // removeRange(startIndex, endIndex) — exclusive end
    println("hello world".removeRange(5, 11))
    println("hello world".removeRange(0, 6))
    println("hello".removeRange(2, 2))

    // removeRange(range) — IntRange, end is inclusive
    println("hello world".removeRange(5..10))
    println("hello world".removeRange(0..5))

    // replaceRange(range, replacement) — replaces chars in the given inclusive range
    println("hello world".replaceRange(0..4, "bye"))
    println("hello world".replaceRange(6..10, "Kotlin"))

    // replaceRange(startIndex, endIndex, replacement) — exclusive end (STDLIB-TEXT-FN-062)
    println("hello world".replaceRange(0, 5, "bye"))
    println("hello world".replaceRange(6, 11, "Kotlin"))
    println("hello".replaceRange(1, 4, "EL"))
    println("hello".replaceRange(0, 0, "HH"))
}

private fun case_string_replace_ignore_case() {
    println("abcABC".replaceFirst("abc", "X", ignoreCase = true))
    println("HELLO world HELLO".replaceFirst("hello", "hi", ignoreCase = true))
    println("hello".replaceFirst("xyz", "Z", ignoreCase = true))
}

private fun case_string_replace_first_kotlin_char_folding() {
    println("ςσΣ".replaceFirst('Σ', 'X', ignoreCase = true))
    println("Σςσ".replaceFirst('ς', 'X', ignoreCase = true))
    println("ıiIİ".replaceFirst('I', 'X', ignoreCase = true))
    println("İIıi".replaceFirst('i', 'X', ignoreCase = true))
    println("aAa".replaceFirst('A', 'X', ignoreCase = true))
    println("ςσΣ".replaceFirst('Σ', 'X'))
    println("ςσ".replaceFirst('Σ', 'X', ignoreCase = false))
    println("🙂ςσΣ".replaceFirst('Σ', 'X', ignoreCase = true))
    val surrogate = "🙂\uD800\uD800".replaceFirst('\uD800', 'X', ignoreCase = true)
    println("${surrogate[0].code},${surrogate[1].code},${surrogate[2].code},${surrogate[3].code}")
}

class MigrationNumberMoney0(private val cents: Int) : Number() {
    override fun toDouble(): Double = cents / 100.0
    override fun toFloat(): Float = (cents / 100.0).toFloat()
    override fun toLong(): Long = (cents / 100).toLong()
    override fun toInt(): Int = cents / 100
    override fun toShort(): Short = (cents / 100).toShort()
    override fun toByte(): Byte = (cents / 100).toByte()
}

fun migrationNumberDescribe(n: Number): Double = n.toDouble()

private fun case_number_coexist() {
    val n: Number = 42
    println(n.toInt())

    val m: Number = MigrationNumberMoney0(750)
    println(migrationNumberDescribe(m))
}

@Suppress("DEPRECATION", "DEPRECATION_ERROR")
private fun case_number_primitive_char() {
    val n: Number = 65
    println(n.toChar())
    val d: Number = 65.9
    println(d.toChar())
    val l: Number = 66L
    println(l.toChar())
    val f: Number = 67.5f
    println(f.toChar())
    val b: Number = (-1).toByte()
    println(b.toChar().code)
    val s: Number = (-1).toShort()
    println(s.toChar().code)
}

@Suppress("DEPRECATION", "DEPRECATION_ERROR")
fun <T : Number> migrationNumberFirstChar(a: T, b: T): Char = if (a.toInt() >= b.toInt()) a.toChar() else b.toChar()

private fun case_number_generic_char() {
    println(migrationNumberFirstChar(66, 65))
}

class MigrationNumberMoney3(private val cents: Int) : Number() {
    override fun toDouble(): Double = cents / 100.0
    override fun toFloat(): Float = (cents / 100.0).toFloat()
    override fun toLong(): Long = (cents / 100).toLong()
    override fun toInt(): Int = cents / 100
    override fun toShort(): Short = (cents / 100).toShort()
    override fun toByte(): Byte = (cents / 100).toByte()
}

@Suppress("DEPRECATION", "DEPRECATION_ERROR")
private fun case_number_subclass_default_char() {
    val n: Number = 66
    println(n.toChar())
    val m: Number = MigrationNumberMoney3(6700)
    println(m.toChar())
}

fun <T : Number?> migrationNullableNumberConvert(value: T): Int? = value?.toInt()
fun <T : Number?> migrationNullableNumberConvertAfterNullCheck(value: T): Int? =
    if (value == null) null else value.toInt()

private fun case_number_nullable_generic() {
    println(migrationNullableNumberConvert<Int?>(null))
    println(migrationNullableNumberConvert<Int?>(42))
    println(migrationNullableNumberConvertAfterNullCheck<Int?>(null))
    println(migrationNullableNumberConvertAfterNullCheck<Int?>(42))
}

private fun case_string_decimal_parsing_byte() {
    println("42".toByte())
    println("-42".toByte())
    println("+42".toByte())
    println("42".toByteOrNull())
    println("+42".toByteOrNull())
    println("127".toByteOrNull())
    println("128".toByteOrNull())
    println("abc".toByteOrNull())
    println(" 42 ".toByteOrNull())
    try { "999".toByte() } catch (e: Throwable) { println("overflow") }
    try { "abc".toByte() } catch (e: Throwable) { println("invalid") }
    try { " 42 ".toByte() } catch (e: Throwable) { println("whitespace") }
}

private fun case_string_decimal_parsing_short() {
    println("1000".toShort())
    println("-1000".toShort())
    println("+1000".toShort())
    println("32767".toShortOrNull())
    println("-32768".toShortOrNull())
    println("32768".toShortOrNull())
    println("40000".toShortOrNull())
    println("abc".toShortOrNull())
    println(" 1000 ".toShortOrNull())
    try { "40000".toShort() } catch (e: Throwable) { println("overflow") }
    try { "abc".toShort() } catch (e: Throwable) { println("invalid") }
    try { " 1000 ".toShort() } catch (e: Throwable) { println("whitespace") }
}

private fun case_numeric_boundary_conversion_truncation() {
    println(200.toByte())
    println(255.toByte())
    println(256.toByte())
    println(1000.toByte())
    println(40000.toShort())
    println(70000.toShort())
    println(65536.toShort())
    println(4294967296L.toInt())
    println(4294967297L.toInt())
    println(Long.MAX_VALUE.toInt())
    println(Long.MIN_VALUE.toInt())
    println((-1).toLong())
    println(Int.MIN_VALUE.toLong())
    val b: Byte = -1
    println(b.toInt())
    val s: Short = -1
    println(s.toInt())
}

private fun case_numeric_boundary_char_numeric_conversions_preserve_code_unit_semantics() {
    val high = '\uD800'
    val max = '\uFFFF'
    println(high.toByte())
    println(high.toShort())
    println(high.toInt())
    println(high.toLong())
    println(max.code)
    println(max.code.toUInt())
    println(max.code.toULong())
}

private fun case_numeric_boundary_float_to_int() {
    println(Double.NaN.toInt())
    println(Double.POSITIVE_INFINITY.toInt())
    println(Double.NEGATIVE_INFINITY.toInt())
    println(1e20.toInt())
    println((-1e20).toInt())
    println(3.99.toInt())
    println((-3.99).toInt())
    println(Double.NaN.toLong())
    println(Double.POSITIVE_INFINITY.toLong())
    println(Double.NEGATIVE_INFINITY.toLong())
    println(1e30.toLong())
    println((-1e30).toLong())
    println(Float.NaN.toInt())
    println(Float.POSITIVE_INFINITY.toInt())
    println(1e20f.toInt())
}

@Suppress("DEPRECATION", "DEPRECATION_ERROR")
private fun case_numeric_boundary_float_double_bundled_conversions() {
    println(Double.NaN.toInt())
    println(Double.POSITIVE_INFINITY.toLong())
    println((-0.5).toInt())
    println(Float.NaN.toInt())
    println(Float.POSITIVE_INFINITY.toLong())
    println(3.99f.toDouble())
    println(65536.0.toChar().code)
    println(65536.0f.toChar().code)
}

private fun case_numeric_boundary_int_source_backed_conversions() {
    val value: Int = 16777217
    println(value.toDouble() == 16777217.0)
    println(value.toChar().code)
    println((-1).toUInt())
    println(Int.MIN_VALUE.toShort())
    val nullable: Int? = value
    println(nullable?.toDouble())
    println(nullable?.toChar()?.code)
}

@Suppress("DEPRECATION", "DEPRECATION_ERROR")
private fun case_numeric_boundary_byte_short_suppressed_to_char() {
    println(65.toByte().toChar())
    println(66.toShort().toChar())
}

private fun case_numeric_boundary_char_arithmetic_basics() {
    println('A'.code)
    println('0'.code)
    println('Z' + 1)
    println('B' - 1)
    println('Z' - 'A')
    println('9' - '0')
    println(65.toChar())
    println(65.toChar().code)
}

private fun case_string_decimal_parsing_long() {
    println("9999999999".toLong())
    println("-9999999999".toLong())
    println("+9999999999".toLong())
    println("9999999999".toLongOrNull())
    println("99999999999999999999".toLongOrNull())
    println("abc".toLongOrNull())
    println(" 9999999999 ".toLongOrNull())
    try { "99999999999999999999".toLong() } catch (e: Throwable) { println("overflow") }
    try { "abc".toLong() } catch (e: Throwable) { println("invalid") }
    try { " 9999999999 ".toLong() } catch (e: Throwable) { println("whitespace") }
}

private fun case_string_decimal_parsing_unsigned() {
    println("255".toUByteOrNull())
    println("256".toUByteOrNull())
    println("65535".toUShortOrNull())
    println("65536".toUShortOrNull())
    println("4294967295".toUIntOrNull())
    println("4294967296".toUIntOrNull())
    // Compare ULong values by equality so we do not depend on signed raw rendering.
    println("18446744073709551615".toULongOrNull() == ULong.MAX_VALUE)
    println("18446744073709551616".toULongOrNull() == null)
    println(" 255 ".toUByteOrNull())
}

private fun case_string_decimal_parsing_float() {
    println("0.5".toFloat())
    println("-2.0".toFloat())
    println("+1.5".toFloat())
    println(" 0.5 ".toFloat())
    println("NaN".toFloat())
    println("Infinity".toFloat())
    println("1f".toFloat())
    println("1.5d".toFloat())
    println("0.5".toFloatOrNull())
    println("1f".toFloatOrNull())
    println("1.5d".toFloatOrNull())
    println("inf".toFloatOrNull())
    println("nan".toFloatOrNull())
    println("infinity".toFloatOrNull())
    println("-nan".toFloatOrNull())
    println("INFINITY".toFloatOrNull())
    println("abc".toFloatOrNull())
    println(" ".toFloatOrNull())
    try { "abc".toFloat() } catch (e: Throwable) { println("invalid") }
    try { "inf".toFloat() } catch (e: Throwable) { println("invalid-inf") }
    try { "  ".toFloat() } catch (e: Throwable) { println("empty") }
}

private fun case_string_decimal_parsing_boolean() {
    println("true".toBoolean())
    println("TRUE".toBoolean())
    println("True".toBoolean())
    println("false".toBoolean())
    println("False".toBoolean())
    println("yes".toBoolean())
    println("1".toBoolean())
    println("".toBoolean())
}

private fun case_string_decimal_parsing_strict_boolean() {
    println("true".toBooleanStrict())
    println("false".toBooleanStrict())
    try { "True".toBooleanStrict() } catch (e: Throwable) { println("mixed-case") }
    try { "FALSE".toBooleanStrict() } catch (e: Throwable) { println("uppercase") }
    try { "yes".toBooleanStrict() } catch (e: Throwable) { println("non-boolean") }
}

private fun case_string_decimal_parsing_nullable_strict_boolean() {
    println("true".toBooleanStrictOrNull())
    println("false".toBooleanStrictOrNull())
    println("True".toBooleanStrictOrNull())
    println("FALSE".toBooleanStrictOrNull())
    println("yes".toBooleanStrictOrNull())
    println("".toBooleanStrictOrNull())
}

private fun case_string_signed_long_radix_boundaries() {
    println("-8000000000000000".toLong(16))
    println("-8000000000000000".toLongOrNull(16))
    println("+7FFFFFFFFFFFFFFF".toLongOrNull(16))
    println("8000000000000000".toLongOrNull(16))
    println("-8000000000000001".toLongOrNull(16))
    println("٢Ｆ".toLongOrNull(16))
    println("𝟙".toLongOrNull())
    println("²".toLongOrNull())
    println("7\uD800".toLongOrNull())
    println("00".toLongOrNull(2))
    println("z".toLongOrNull(36))
    println("2".toLongOrNull(2))
    println("-".toLongOrNull())
    println("+".toLongOrNull())
    println("".toLongOrNull())
    println(" 1".toLongOrNull())
    println("−1".toLongOrNull())
    println("-0".toLongOrNull())
    println("-9223372036854775808".toLong())
    println("9223372036854775808".toLongOrNull())
    println(("٠".repeat(2048) + "١").toLongOrNull())
    try { "".toLongOrNull(1) } catch (e: IllegalArgumentException) { println(e.message) }
    try { "1".toLong(37) } catch (e: IllegalArgumentException) { println(e.message) }
    try { "bad!".toLong() } catch (e: NumberFormatException) { println(e.message) }
    try { "bad!".toLong(16) } catch (e: NumberFormatException) { println(e.message) }
}

private fun string_unsigned_int_radix_boundaries_throwing(text: String, radix: Int) {
    try { println(text.toUInt(radix)) }
    catch (e: NumberFormatException) { println("NFE:" + e.message) }
    catch (e: IllegalArgumentException) { println("IAE:" + e.message) }
}
private fun string_unsigned_int_radix_boundaries_nullable(text: String, radix: Int) {
    try { println(text.toUIntOrNull(radix)) }
    catch (e: IllegalArgumentException) { println("IAE:" + e.message) }
}
private fun case_string_unsigned_int_radix_boundaries() {
    println("4294967295".toUInt())
    println("4294967296".toUIntOrNull())
    println("2147483648".toUIntOrNull())
    string_unsigned_int_radix_boundaries_throwing("+ffffffff", 16)
    string_unsigned_int_radix_boundaries_nullable("100000000", 16)
    string_unsigned_int_radix_boundaries_nullable("zik0zj", 36)
    string_unsigned_int_radix_boundaries_nullable("1z141z3", 36)
    string_unsigned_int_radix_boundaries_nullable("1z141z4", 36)
    string_unsigned_int_radix_boundaries_nullable("11111111111111111111111111111111", 2)
    string_unsigned_int_radix_boundaries_nullable("100000000000000000000000000000000", 2)
    string_unsigned_int_radix_boundaries_nullable("٢Ｆ", 16)
    string_unsigned_int_radix_boundaries_nullable("𝟙", 10)
    string_unsigned_int_radix_boundaries_nullable("²", 10)
    string_unsigned_int_radix_boundaries_nullable("7\uD800", 10)
    string_unsigned_int_radix_boundaries_nullable("−1", 10)
    string_unsigned_int_radix_boundaries_nullable("-0", 10)
    string_unsigned_int_radix_boundaries_nullable("-1", 10)
    string_unsigned_int_radix_boundaries_nullable("+0", 10)
    string_unsigned_int_radix_boundaries_nullable("+", 10)
    string_unsigned_int_radix_boundaries_nullable("", 10)
    string_unsigned_int_radix_boundaries_nullable(" 1", 10)
    string_unsigned_int_radix_boundaries_nullable("2", 2)
    string_unsigned_int_radix_boundaries_nullable("٠".repeat(2048) + "١", 10)
    string_unsigned_int_radix_boundaries_nullable("", 1)
    string_unsigned_int_radix_boundaries_throwing("1", 37)
    string_unsigned_int_radix_boundaries_throwing("4294967296", 10)
}

class ConcatOverrideFoo(val x: Int) {
    override fun toString(): String = "Foo(" + x + ")"
}
private fun caseClassConcatenationAndInterpolationCallOverriddenToString() {
    val f = ConcatOverrideFoo(1)
    println("concat=" + f)
    println("interp=$f")
}

class NullableConcatFoo(val x: Int) {
    override fun toString(): String = "Foo(" + x + ")"
}
private fun caseNullableClassConcatenationPrintsNullForActualNull() {
    val nonNull: NullableConcatFoo? = NullableConcatFoo(1)
    println("a=" + nonNull)
    val absent: NullableConcatFoo? = null
    println("b=" + absent)
}

private fun caseNullableStringPlusAndCompoundAssignRenderNullLiteral() {
    var local: String? = null
    local += 42
    println(local)

    val nullableLeft: String? = null
    println(nullableLeft + 42)

    val nullableRight: String? = null
    println("prefix" + nullableRight)
}

open class Base {
    override fun toString(): String = "Base!"
}
class Derived : Base()
class Foo(val x: Int) {
    override fun toString(): String = "Foo(" + x + ")"
}
private fun caseInheritedAndAnyErasedClassToStringUseOverrides() {
    val derived: Derived = Derived()
    println("derived=" + derived)
    println(derived)
    val erased: Any = Foo(1)
    println("any=" + erased)
    println("method=" + erased.toString())
}

open class Code(val x: String) {
    override fun toString() = "$x"
    fun foo(): String = x
}
object K : Code("K")
object Own {
    override fun toString(): String = "Own"
}
private fun caseInheritedObjectToStringAcrossStringPaths() {
    println(K)
    println(K.toString())
    println("$K")
    val r = K
    println(r.toString())
    println(K.x)
    println(K.foo())
    println(Own)
    println(Own.toString())
}

private fun caseListOfStringJoinToStringDispatchesCharSequenceLength() {
    println(listOf("A", "B").joinToString("|"))
}

open class Animal {
    override fun toString(): String = "Animal"
}
class Dog : Animal() {
    override fun toString(): String = "Dog"
}
private fun casePolymorphicClassToStringUsesVirtualDispatchInConcatAndPrintln() {
    val a: Animal = Dog()
    println("poly=" + a)
    println(a)
}

private fun caseSortedResultJoinToStringBindsIterableExtension() {
    println(listOf(0.0, -0.0, 2.0).sorted().joinToString(","))
    val s = listOf(3.0, 1.0, 2.0).sorted()
    println(s.joinToString(","))
    println(listOf("b", "a").sorted().joinToString(","))
}

private fun caseStringBuilderCodePointMethodsUseUTF16() {
    val builder = StringBuilder("A\uD83D\uDE00B")
    println(builder.length)
    println(builder.codePointAt(0))
    println(builder.codePointAt(1))
    println(builder.codePointAt(2))
    println(builder.codePointBefore(3))
    println(builder.codePointBefore(4))
    println(builder.codePointCount(0, 4))
    println(builder.codePointCount(1, 3))
    println(builder.codePointCount(1, 2))
}

// End-to-end coverage of source-level dispatch, independent of KIR callee names.
private fun parseDecimal(text: String): Double = text.toDouble()
private fun parseDecimalOrNull(text: String): Double? = text.toDoubleOrNull()
private fun matchesPattern(text: String, pattern: Regex): Boolean = text.matches(pattern)

private fun caseStringDispatch() {
    println(parseDecimal("-1.25"))
    try {
        println(parseDecimal("invalid"))
    } catch (_: NumberFormatException) {
        println("NumberFormatException")
    }
    println(parseDecimalOrNull("2.5"))
    println(parseDecimalOrNull("invalid"))
    val pattern = Regex("[a-z]+")
    println(matchesPattern("abc", pattern))
    println(matchesPattern("abc1", pattern))
}

fun main() {
    println("[string_dispatch]")
    caseStringDispatch()
    println("[string_builder_code_point_methods_use_utf16]")
    caseStringBuilderCodePointMethodsUseUTF16()
    println("[inherited_and_any_erased_class_to_string_use_overrides]")
    caseInheritedAndAnyErasedClassToStringUseOverrides()
    println("[inherited_object_to_string_across_string_paths]")
    caseInheritedObjectToStringAcrossStringPaths()
    println("[list_of_string_join_to_string_dispatches_char_sequence_length]")
    caseListOfStringJoinToStringDispatchesCharSequenceLength()
    println("[polymorphic_class_to_string_uses_virtual_dispatch_in_concat_and_println]")
    casePolymorphicClassToStringUsesVirtualDispatchInConcatAndPrintln()
    println("[sorted_result_join_to_string_binds_iterable_extension]")
    caseSortedResultJoinToStringBindsIterableExtension()
    println("[nullable_string_plus_and_compound_assign_render_null_literal]")
    caseNullableStringPlusAndCompoundAssignRenderNullLiteral()
    println("[nullable_class_concatenation_prints_null_for_actual_null]")
    caseNullableClassConcatenationPrintsNullForActualNull()
    println("[class_concatenation_and_interpolation_call_overridden_to_string]")
    caseClassConcatenationAndInterpolationCallOverriddenToString()
    println("[string_replace_remove_ranges]")
    case_string_replace_remove_ranges()
    println("[string_replace_ignore_case]")
    case_string_replace_ignore_case()
    println("[string_replace_first_kotlin_char_folding]")
    case_string_replace_first_kotlin_char_folding()
    println("[number_coexist]")
    case_number_coexist()
    println("[number_primitive_char]")
    case_number_primitive_char()
    println("[number_generic_char]")
    case_number_generic_char()
    println("[number_subclass_default_char]")
    case_number_subclass_default_char()
    println("[number_nullable_generic]")
    case_number_nullable_generic()
    println("[string_decimal_parsing_byte]")
    case_string_decimal_parsing_byte()
    println("[string_decimal_parsing_short]")
    case_string_decimal_parsing_short()
    println("[numeric_boundary_conversion_truncation]")
    case_numeric_boundary_conversion_truncation()
    println("[numeric_boundary_char_numeric_conversions_preserve_code_unit_semantics]")
    case_numeric_boundary_char_numeric_conversions_preserve_code_unit_semantics()
    println("[numeric_boundary_float_to_int]")
    case_numeric_boundary_float_to_int()
    println("[numeric_boundary_float_double_bundled_conversions]")
    case_numeric_boundary_float_double_bundled_conversions()
    println("[numeric_boundary_int_source_backed_conversions]")
    case_numeric_boundary_int_source_backed_conversions()
    println("[numeric_boundary_byte_short_suppressed_to_char]")
    case_numeric_boundary_byte_short_suppressed_to_char()
    println("[numeric_boundary_char_arithmetic_basics]")
    case_numeric_boundary_char_arithmetic_basics()
    println("[string_decimal_parsing_long]")
    case_string_decimal_parsing_long()
    println("[string_decimal_parsing_unsigned]")
    case_string_decimal_parsing_unsigned()
    println("[string_decimal_parsing_float]")
    case_string_decimal_parsing_float()
    println("[string_decimal_parsing_boolean]")
    case_string_decimal_parsing_boolean()
    println("[string_decimal_parsing_strict_boolean]")
    case_string_decimal_parsing_strict_boolean()
    println("[string_decimal_parsing_nullable_strict_boolean]")
    case_string_decimal_parsing_nullable_strict_boolean()
    println("[string_signed_long_radix_boundaries]")
    case_string_signed_long_radix_boundaries()
    println("[string_unsigned_int_radix_boundaries]")
    case_string_unsigned_int_radix_boundaries()
    println("[string_affixes_replace]")
    case_string_affixes_replace()
    println("[string_builder_get_chars_native]")
    case_string_builder_get_chars_native()
    println("[string_builder_ksp311]")
    case_string_builder_ksp311()
    println("[string_char_to_hashset]")
    case_string_char_to_hashset()
    println("[string_chunked_windowed_transform]")
    case_string_chunked_windowed_transform()
    println("[string_collection_conversions]")
    case_string_collection_conversions()
    println("[string_decode_to_string]")
    case_string_decode_to_string()
    println("[match_group_index]")
    case_match_group_index()
    println("[match_group_named]")
    case_match_group_named()
    println("[match_group_size]")
    case_match_group_size()
    println("[match_group_regex_constructor]")
    case_match_group_regex_constructor()
    println("[match_group_value_range]")
    case_match_group_value_range()
    println("[string_encode_charset]")
    case_string_encode_charset()
    println("[string_encoding]")
    case_string_encoding()
    println("[string_first_last_single]")
    case_string_first_last_single()
    println("[string_firstnotnullof]")
    case_string_firstnotnullof()
    println("[string_format_byte_short_hex]")
    case_string_format_byte_short_hex()
    println("[string_format_hash_hex_datetime]")
    case_string_format_hash_hex_datetime()
    println("[string_format_previous_arg]")
    case_string_format_previous_arg()
    println("[string_get_or_null]")
    case_string_get_or_null()
    println("[string_ignore_case_final_sigma]")
    case_string_ignore_case_final_sigma()
    println("[string_indexofany]")
    case_string_indexofany()
    println("[string_intern]")
    case_string_intern()
    println("[string_lastindexofany]")
    case_string_lastindexofany()
    println("[string_linesequence_lazy]")
    case_string_linesequence_lazy()
    println("[string_materialization]")
    case_string_materialization()
    println("[string_replace_first_char_char_sequence]")
    case_string_replace_first_char_char_sequence()
    println("[string_replace_first_range]")
    case_string_replace_first_range()
    caseBigDecimalIntegerNarrowing()
    println("[string_sequence_bool]")
    case_string_sequence_bool()
    println("[string_single_predicate_early_exit]")
    case_string_single_predicate_early_exit()
    println("[string_split]")
    case_string_split()
    println("[string_substring_slice_range]")
    case_string_substring_slice_range()
    println("[string_tobytearray]")
    case_string_tobytearray()
    println("[string_to_list_receivers]")
    case_string_to_list_receivers()
    println("[string_to_list_list_operations]")
    case_string_to_list_list_operations()
    println("[string_tobytearray_charset]")
    case_string_tobytearray_charset()
    println("[string_trimstart_trimend_predicate]")
    case_string_trimstart_trimend_predicate()
    println("[string_unicode_case_split_edges]")
    case_string_unicode_case_split_edges()
    println("[string_views_sequences]")
    case_string_views_sequences()
    println("[string_withindex]")
    case_string_withindex()
    println("[string_zipwithnext_transform]")
    case_string_zipwithnext_transform()
    println("[compiles_char_compare_to]")
    case_compiles_char_compare_to()
    println("[char_plus_int]")
    case_char_plus_int()
    println("[char_minus_int]")
    case_char_minus_int()
    println("[char_minus_char]")
    case_char_minus_char()
    println("[char_range_for_each_ascending]")
    case_char_range_for_each_ascending()
    println("[char_range_for_each_empty]")
    case_char_range_for_each_empty()
    println("[char_progression_for_each_descending]")
    case_char_progression_for_each_descending()
    println("[char_is_java_identifier_part_typical_values]")
    case_char_is_java_identifier_part_typical_values()
    println("[char_is_java_identifier_part_digit_allowed_but_start_forbids]")
    case_char_is_java_identifier_part_digit_allowed_but_start_forbids()
    println("[for_loop_char_range_explicit_char_type]")
    case_for_loop_char_range_explicit_char_type()
    println("[char_predicate_helpers_match_expected_output]")
    case_char_predicate_helpers_match_expected_output()
    println("[char_is_identifier_ignorable_matches_expected_output]")
    case_char_is_identifier_ignorable_matches_expected_output()
    println("[char_is_surrogate_matches_expected_output]")
    case_char_is_surrogate_matches_expected_output()
    println("[char_is_title_case_matches_expected_output]")
    case_char_is_title_case_matches_expected_output()
    println("[char_case_conversion_helpers_handle_unicode_mappings]")
    case_char_case_conversion_helpers_handle_unicode_mappings()
    println("[string_get_by_index]")
    case_string_get_by_index()
    println("[for_loop_string_iteration_member_call]")
    case_for_loop_string_iteration_member_call()
    println("[for_loop_string_iteration_explicit_char_type]")
    case_for_loop_string_iteration_explicit_char_type()
    println("[for_loop_until_range_indexed_string_char_member_call]")
    case_for_loop_until_range_indexed_string_char_member_call()
    println("[for_loop_until_range_explicit_int_type]")
    case_for_loop_until_range_explicit_int_type()
    println("[string_capitalize_titlecases_first_char]")
    case_string_capitalize_titlecases_first_char()
    println("[string_capitalize_uses_digraph_titlecase]")
    case_string_capitalize_uses_digraph_titlecase()
    println("[string_capitalize_preserves_non_lowercase_first_char]")
    case_string_capitalize_preserves_non_lowercase_first_char()
    println("[string_capitalize_preserves_uppercase_expansions]")
    case_string_capitalize_preserves_uppercase_expansions()
    println("[string_capitalize_handles_edge_cases]")
    case_string_capitalize_handles_edge_cases()
    println("[string_pure_kotlin_encoding_and_string_builder_operations]")
    case_string_pure_kotlin_encoding_and_string_builder_operations()
    caseStringBuilderEditingOperations()
    caseStringBuilderRuntimeInterfaces()
    caseStringBuilderSurrogatesAndBounds()
    println("[string_index_of_last_uses_runtime_helper]")
    case_string_index_of_last_uses_runtime_helper()
    println("[string_remove_prefix_suffix_surrounding]")
    case_string_remove_prefix_suffix_surrounding()
    println("[string_replace_overloads]")
    case_string_replace_overloads()
    println("[string_slice_uses_range_and_iterable_runtime_helpers]")
    case_string_slice_uses_range_and_iterable_runtime_helpers()
    println("[string_slice_empty_range]")
    case_string_slice_empty_range()
    println("[string_literal_preserves_isolated_surrogate_escapes_as_utf16_code_units]")
    case_string_literal_preserves_isolated_surrogate_escapes_as_utf16_code_units()
    println("[negative_zero_double_member_render]")
    case_negative_zero_double_member_render()
    println("[negative_zero_float_member_render]")
    case_negative_zero_float_member_render()
    println("[tagged_any_sentinel_equality]")
    case_tagged_any_sentinel_equality()
    println("[negative_zero_return_value]")
    case_negative_zero_return_value()
}

private fun printConcrete(decimal: java.math.BigDecimal) {
    println(decimal.toInt())
    println(decimal.toShort())
    println(decimal.toByte())
}

private fun printErased(value: Number) {
    println(value.toInt())
    println(value.toShort())
    println(value.toByte())
}

private fun caseBigDecimalIntegerNarrowing() {
    println("[bigdecimal_narrowing]")
    for (text in listOf(
        "127.999", "128.25", "-128.25", "-129.999",
        "32767.99", "32768.01", "-32768.01", "-32769.99",
        "2147483647.5", "2147483648.5", "-2147483648.5", "-2147483649.5",
        "18446744073709551745.999", "-18446744073709551745.999",
        "1.23E+19", "-9.876E+123", "4.56E-18", "-0.01"
    )) {
        println(text)
        val decimal = java.math.BigDecimal(text)
        printConcrete(decimal)
        printErased(decimal)
    }
}

private fun caseStringBuilderEditingOperations() {
    println("[string_builder_editing_operations]")
    val sb = StringBuilder("hello")
    sb.append(' ').append(42).append(true).append(null as String?)
    println(sb)
    println(sb.indexOf("l"))
    println(sb.indexOf("l", 3))
    println(sb.lastIndexOf("l"))
    println(sb.lastIndexOf("l", 2))
    println(sb.indexOf(""))
    println(sb.lastIndexOf(""))
    println(sb.indexOf("zz"))
    println(sb.substring(1, 4))
    println(sb.substring(6))
    sb.insert(0, "[").insert(sb.length, ']').insert(1, 99).insert(1, null as String?)
    println(sb)
    sb.setLength(5)
    println(sb)
    sb.setLength(7)
    println(sb.toString().map { it.code })
    println(StringBuilder("hello").delete(1, 3))
    println(StringBuilder("hello").delete(3, 99))
    println(StringBuilder("hello").deleteCharAt(0))
    println(StringBuilder("hello").replace(1, 3, "EEEE"))
    println(StringBuilder("hello").replace(1, 4, ""))
    val s = StringBuilder("hello")
    s[0] = 'J'
    s.setCharAt(4, 'y')
    println(s)
    println(StringBuilder("0123").insert(2, charArrayOf('a', 'b')))
    println(StringBuilder("0123").insertRange(1, charArrayOf('a', 'b', 'c'), 1, 3))
    println(StringBuilder("0123").insertRange(4, "wxyz", 2, 4))
    println(StringBuilder().append(charArrayOf('p', 'q', 'r')).append(charArrayOf('s', 't', 'u'), 1, 2))
    val chars = CharArray(6) { '.' }
    StringBuilder("wxyz").toCharArray(chars, 1, 1, 3)
    println(chars.concatToString())
    val self = StringBuilder("ab")
    self.append(self)
    println(self)
}

data class Holder(val name: String, val sb: StringBuilder)

fun describe(cs: CharSequence): String = "len=${cs.length} first=${cs[0]} sub=${cs.subSequence(1, 3)}"

fun appendVia(a: Appendable) {
    a.append("x")
    a.append('y')
    a.append("abcdef", 1, 3)
}

private fun caseStringBuilderRuntimeInterfaces() {
    println("[string_builder_runtime_interfaces]")
    val sb = StringBuilder("hi")
    appendVia(sb)
    println(sb)
    println("<$sb>")
    println(describe(sb))
    println(sb is CharSequence)
    println((sb as Any) is Appendable)
    println(StringBuilder("abc").compareTo(StringBuilder("abd")))
    println(StringBuilder("abc") < StringBuilder("abcd"))
    println(Holder("n", StringBuilder("v")))
    println(listOf(StringBuilder("a"), StringBuilder("b")))
    println("abc".contentEquals(StringBuilder("abc")))
    println("xabcx".contains(StringBuilder("abc")))
    println(buildString { append("bs"); append(1); appendLine(); append("end") })
    println(buildString(4) { repeat(10) { append(it) } })
    println(String(charArrayOf('c', 'h')))
    val sw = StringWriter()
    sw.write("sw1")
    sw.append('!')
    println(sw.toString())
    println(sw.getBuffer())
}

private fun caseStringBuilderSurrogatesAndBounds() {
    println("[string_builder_surrogates_and_bounds]")
    val surr = StringBuilder()
    surr.appendCodePoint(0x1F600)
    surr.append('\uD800')
    println(surr.length)
    println(surr.toString().map { it.code })
    println(surr.reverse().toString().map { it.code })
    println(surr.substring(1).map { it.code })
    try { StringBuilder("ab")[5] } catch (e: IndexOutOfBoundsException) { println("get ${e.message}") }
    try { StringBuilder("ab").insert(5, "x") } catch (e: IndexOutOfBoundsException) { println("ins ${e.message}") }
    try { StringBuilder("ab").substring(1, 5) } catch (e: IndexOutOfBoundsException) { println("sub ${e.message}") }
    try { StringBuilder("ab").setLength(-1) } catch (e: IndexOutOfBoundsException) { println("len ${e.message}") }
    try { StringBuilder("ab").toCharArray(CharArray(1), 0, 0, 2) } catch (e: IndexOutOfBoundsException) { println("tca ${e.message}") }
}
