// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve JVM JAR execution with both runtime pairings.
// DIFF_JVM_RUNTIME_PARITY: jar

private fun <T> recordCollectionParity(results: MutableList<String>, value: T) {
    val rendered = value.toString()
    results.add(rendered)
    println(rendered)
}

// `for` over a concrete JDK map type (LinkedHashMap, HashMap, SortedMap) used to
// call java/lang/Iterable.iterator and fail with IncompatibleClassChangeError.
private fun caseConcreteMapLoops() {
    val results = mutableListOf<String>()
    val linked = linkedMapOf("b" to 2, "a" to 1)
    for ((key, value) in linked) recordCollectionParity(results, "$key=$value")
    for (entry in linked) recordCollectionParity(results, entry.key + entry.value)
    val hashed = hashMapOf("x" to 1)
    for ((key, value) in hashed) recordCollectionParity(results, "$key:$value")
    val sorted = sortedMapOf("z" to 26, "y" to 25)
    for ((key, value) in sorted) recordCollectionParity(results, "$key$value")
    check(results == listOf(
        "b=2", "a=1", "b2", "a1",
        "x:1", "y25", "z26"
    ))
}

// Map.Entry.component1/component2 used to be declared twice for JVM consumers
// (collections.kt and map-operators.kt), so explicit calls were ambiguous.
private fun caseMapEntryComponents() {
    val results = mutableListOf<String>()
    val values = linkedMapOf("a" to 1, "b" to 2)
    for (entry in values.entries) {
        recordCollectionParity(results, entry.component1())
        recordCollectionParity(results, entry.component2())
    }
    val (key, value) = values.entries.first()
    recordCollectionParity(results, "$key=$value")
    check(results == listOf(
        "a", "1", "b", "2",
        "a=1"
    ))
}

// KSP-1365: CharSequence asIterable/asSequence preserve Char values, remain
// repeatable, and observe mutations made after the lazy views are created.

private fun caseCharSequenceViews() {
    val results = mutableListOf<String>()
    val text: CharSequence = "ab"
    val iterable: Iterable<Char> = text.asIterable()
    val sequence: Sequence<Char> = text.asSequence()
    recordCollectionParity(results, iterable is MutableIterable<*>)
    recordCollectionParity(results, iterable.iterator() is MutableIterator<*>)
    recordCollectionParity(results, iterable.toList())
    recordCollectionParity(results, iterable.toList())
    recordCollectionParity(results, sequence.toList())
    recordCollectionParity(results, sequence.toList())

    val empty: CharSequence = ""
    recordCollectionParity(results, empty.asIterable() is List<*>)
    recordCollectionParity(results, empty.asIterable().toList())
    recordCollectionParity(results, empty.asSequence().toList())

    val builder = StringBuilder("x")
    val builderIterable: Iterable<Char> = builder.asIterable()
    val builderSequence: Sequence<Char> = builder.asSequence()
    builder.append("y")
    recordCollectionParity(results, builderIterable.toList())
    recordCollectionParity(results, builderSequence.toList())
    check(results == listOf(
        "false", "false", "[a, b]", "[a, b]",
        "[a, b]", "[a, b]", "true", "[]",
        "[]", "[x, y]", "[x, y]"
    ))
}

private fun caseCharPredicates() {
    val results = mutableListOf<String>()
    recordCollectionParity(results, 'A'.isLetter())
    recordCollectionParity(results, '1'.isDigit())
    recordCollectionParity(results, ' '.isWhitespace())
    recordCollectionParity(results, '7'.isLetterOrDigit())
    recordCollectionParity(results, 'A'.isLetterOrDigit())
    recordCollectionParity(results, '!'.isLetterOrDigit())
    check(results == listOf("true", "true", "true", "true", "true", "false"))
}

private fun caseUnsignedStringConversions() {
    val results = mutableListOf<String>()
    recordCollectionParity(results, "+ff".toUInt(16).toString(16))
    recordCollectionParity(results, "4294967295".toUInt().toString(16))
    recordCollectionParity(results, "18446744073709551615".toULong().toString(16))
    recordCollectionParity(results, "1111111111111111111111111111111111111111111111111111111111111111".toULong(2).toString(16))
    recordCollectionParity(results, "١٥".toUInt().toString(16))
    recordCollectionParity(results, "255".toUByte().toString(16))
    recordCollectionParity(results, "65535".toUShort().toString(16))
    recordCollectionParity(results, "18446744073709551616".toULongOrNull() == null)
    recordCollectionParity(results, "4294967296".toUIntOrNull() == null)
    recordCollectionParity(results, "256".toUByteOrNull() == null)
    recordCollectionParity(results, "65536".toUShortOrNull() == null)
    recordCollectionParity(results, "-1".toUIntOrNull(16) == null)
    recordCollectionParity(results, " 0".toULongOrNull() == null)
    try {
        "z".toUInt(16)
    } catch (_: NumberFormatException) {
        recordCollectionParity(results, "invalid number")
    }
    try {
        "1".toULongOrNull(1)
    } catch (_: IllegalArgumentException) {
        recordCollectionParity(results, "invalid radix")
    }
    check(results == listOf(
        "ff", "ffffffff", "ffffffffffffffff", "ffffffffffffffff", "f", "ff",
        "ffff", "true", "true", "true", "true", "true",
        "true", "invalid number", "invalid radix"
    ))
}

fun main() {
    println("[concrete_map_loops]")
    caseConcreteMapLoops()
    println("[map_entry_components]")
    caseMapEntryComponents()
    println("[char_sequence_views]")
    caseCharSequenceViews()
    println("[char_predicates]")
    caseCharPredicates()
    println("[unsigned_string_conversions]")
    caseUnsignedStringConversions()
}
