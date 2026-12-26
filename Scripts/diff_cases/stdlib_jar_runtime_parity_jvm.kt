// DIFF_JVM
// DIFF_SKIP_NATIVE: These suites preserve the original JVM jar emit mode.
// DIFF_JVM_RUNTIME_PARITY: jar

import kotlin.coroutines.*
import java.io.File

class FirstLetterGrouping(val values: List<String>) : Grouping<String, String> {
    override fun sourceIterator(): Iterator<String> = values.iterator()
    override fun keyOf(element: String): String = element.substring(0, 1)
}

private fun caseGroupingEachCountTo() {
    val grouping = FirstLetterGrouping(listOf("apple", "banana", "avocado"))
    val destination = mutableMapOf("a" to 10)
    val result = grouping.eachCountTo(destination)
    check(result.toString() == "{a=12, b=1}")
    check(destination.toString() == "{a=12, b=1}")
    check(result === destination)
    println(result)
    println(destination)
    println(result === destination)
}

private fun caseCollectionToBooleanArray() {
    val emptySize = emptyList<Boolean>().toBooleanArray().size
    check(emptySize == 0)
    println(emptySize)
    val flags = mutableListOf(true, false, true)
    val array = flags.toBooleanArray()
    flags[0] = false
    check(array[0] && !array[1] && array[2])
    println(array[0])
    println(array[1])
    println(array[2])
}

private fun caseIterableToHashSet() {
    val empty = emptyList<String>().toHashSet().isEmpty()
    check(empty)
    println(empty)
    val values = mutableListOf("first", null, "first")
    val set: HashSet<String?> = values.toHashSet()
    values.add("later")
    val containsNull = set.contains(null)
    val containsLater = set.contains("later")
    val addedFirst = set.add("first")
    val addedSecond = set.add("second")
    check(containsNull && !containsLater && !addedFirst && addedSecond)
    check(set.size == 3)
    println(containsNull)
    println(containsLater)
    println(addedFirst)
    println(addedSecond)
    println(set.size)
}

private fun caseArrayAsListSharesStorage() {
    val empty = emptyArray<String>().asList()
    check(empty.toString() == "[]")
    println(empty)
    val array = arrayOf<String?>("first", null)
    val view = array.asList()
    check(view.toString() == "[first, null]")
    println(view)
    array[0] = "second"
    check(view.toString() == "[second, null]")
    println(view)
    val mutableView = view as MutableList<String?>
    mutableView[1] = "third"
    check(array[1] == "third")
    println(array[1])
    var fixedSize = false
    try {
        mutableView.add("extra")
    } catch (_: UnsupportedOperationException) {
        fixedSize = true
        println("fixed size")
    }
    check(fixedSize)
}

private fun caseListOfNotNull() {
    val missing: String? = null
    val present: String? = "one"
    val absent = listOfNotNull(missing)
    check(absent.toString() == "[]")
    println(absent)
    val single = listOfNotNull(present)
    check(single.toString() == "[one]")
    println(single)
    val mixed = listOfNotNull(missing, "two", present, missing)
    check(mixed.toString() == "[two, one]")
    println(mixed)
    val values: Array<String?> = arrayOf(null, "one", "one", null)
    val spread = listOfNotNull(*values)
    check(spread.toString() == "[one, one]")
    println(spread)
    val empty = listOfNotNull<String>()
    check(empty.toString() == "[]")
    println(empty)
}

private fun caseMapToListPreservesOrder() {
    val empty = emptyMap<String, Int>().toList()
    check(empty.toString() == "[]")
    println(empty)
    val singleton = mapOf<String?, Int?>(Pair(null, null))
    val singletonPairs = singleton.toList()
    check(singletonPairs.toString() == "[(null, null)]")
    println(singletonPairs)
    val values = linkedMapOf(Pair("second", 2), Pair("first", 1))
    val pairs = values.toList()
    values.put("second", 3)
    check(pairs.toString() == "[(second, 2), (first, 1)]")
    println(pairs)
    val updated = values.toList()
    check(updated.toString() == "[(second, 3), (first, 1)]")
    println(updated)
}

private fun caseMutableMapIteratorEntryWriteThrough() {
    val map: MutableMap<String, Int> = mutableMapOf("key" to 1)
    val entry = map.iterator().next()
    val previous = entry.setValue(42)
    check(previous == 1 && entry.value == 42 && map["key"] == 42)
    println(previous)
    println(entry.value)
    println(map["key"])
}

private fun caseHashSetFactories() {
    val empty = hashSetOf<Int>()
    check(empty.isEmpty())
    println(empty.isEmpty())
    val values = hashSetOf(1, 2, 2)
    check(values.size == 2)
    println(values.size)
    check(values is HashSet<*>)
    println(values is HashSet<*>)
    check(values is MutableSet<*>)
    println(values is MutableSet<*>)
    val inserted = values.add(3)
    check(inserted && values.size == 3)
    println(inserted)
    println(values.size)
    val ordered = hashSetOf(1, 8)
    check(ordered.toString() == "[8, 1]")
    println(ordered)
}

private fun caseCharProgressionIterator() {
    val nextCharIterator = CharProgression.fromClosedRange('a', 'c', 1).iterator()
    val direct = nextCharIterator.nextChar()
    check(direct == 'a')
    println(direct)
    val nextIterator = CharProgression.fromClosedRange('a', 'c', 1).iterator()
    val boxed = nextIterator.next()
    check(boxed == 'a')
    println(boxed)
}

private fun caseDescendingRangeMembership() {
    val inside = 3 in (5 downTo 1)
    val outside = 0 in (5 downTo 1)
    check(inside && !outside)
    println(inside)
    println(outside)
}

private fun caseCharRangeDynamicStep() {
    val end = 'e'
    val stepped = ('a'..end step 2).toList()
    check(stepped.toString() == "[a, c, e]")
    println(stepped)
}

private fun caseSetBuilderFreezesResult() {
    val empty = buildSet<String> {}
    check(empty.toString() == "[]")
    println(empty)
    val values = buildSet<String?>(4) {
        add("second")
        addAll(listOf(null, "first", "second"))
    }
    check(values.toString() == "[second, null, first]")
    println(values)
    var frozen = false
    try {
        (values as MutableSet<String?>).add("third")
    } catch (_: UnsupportedOperationException) {
        frozen = true
        println("frozen")
    }
    check(frozen)
    var rejected = false
    try {
        buildSet<String>(-1) {}
    } catch (_: IllegalArgumentException) {
        rejected = true
        println("negative capacity")
    }
    check(rejected)
}

private fun caseNestedArrayFlatten() {
    val results = listOf(
        arrayOf(arrayOf(1, 2), arrayOf(3)).flatten().toString(),
        arrayOf(arrayOf(1), arrayOf(2, 3), arrayOf(4, 5, 6)).flatten().toString(),
        arrayOf(arrayOf("a", "b"), arrayOf("c")).flatten().toString(),
        arrayOf<Array<Int>>().flatten().toString(),
        arrayOf(arrayOf<Int>(), arrayOf(1)).flatten().toString(),
        arrayOf(arrayOf(1, 2), arrayOf<Int>(), arrayOf(3)).flatten().toString(),
    )
    check(results == listOf("[1, 2, 3]", "[1, 2, 3, 4, 5, 6]", "[a, b, c]", "[]", "[1]", "[1, 2, 3]"))
    for (result in results) println(result)
}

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

private fun caseLongCoerceInLinksPrecompiledKotlin() {
    println((-9000000000000000000L).coerceIn(-5L, 5L))
    println(0L.coerceIn(-5L, 5L))
    println(9000000000000000000L.coerceIn(-5L, 5L))
    try {
        println(0L.coerceIn(5L, -5L))
    } catch (failure: IllegalArgumentException) {
        println("empty range")
    }
}

private fun caseNullableListRemovalMatchesPrecompiledKotlin() {
    val items = mutableListOf<String?>(null, "left", "right")
    println(items.removeFirstOrNull())
    println(items.size)
    println(items.removeLastOrNull())
    println(items.removeFirstOrNull())
    println(items.removeFirstOrNull())
    println(items.removeLastOrNull())
}

fun render(value: CharSequence): String {
    val lines = value.lines()
    return lines.size.toString() + ":" + lines.joinToString("|")
}
private fun caseCharSequenceLinesMatchesPrecompiledKotlinConsumer() {
    println(render(StringBuilder("a\r\nb\nc\rd\n")))
    println(render(""))
    println(render("\r\n\n"))
    println("hello".lines().single())
}

private fun caseCreateCoroutineDefersInvocationAndCanOnlyResumeOnce() {
    val completion = object : Continuation<String> {
        override val context: CoroutineContext get() = EmptyCoroutineContext
        override fun resumeWith(result: Result<String>) {
            println(result.getOrThrow())
        }
    }
    val scoped: suspend String.() -> String = { this + "!" }
    val coroutine = scoped.createCoroutine("receiver", completion)
    println("created")
    coroutine.resume(Unit)
    try {
        coroutine.resume(Unit)
        println("resumed twice")
    } catch (failure: IllegalStateException) {
        println("already resumed")
    }
    val plain: suspend () -> String = { "plain" }
    plain.createCoroutine(completion).resume(Unit)
}

private fun expectResult(value: String, expected: String) {
    check(value == expected)
    println(value)
}

private fun caseFileResolve() {
    println("[file_resolve]")
    expectResult(File("parent").resolve("child").getPath(), "parent/child")
    expectResult(File("parent/").resolve("child").getPath(), "parent/child")
    expectResult(File("/tmp/parent").resolve("/abs").getPath(), "/abs")
    expectResult(File("parent").resolve("").getPath(), "parent")
    expectResult(File("parent").resolve("../child").getPath(), "parent/../child")
    expectResult(File("parent").resolve(File("child")).getPath(), "parent/child")
}

fun main() {
    casePrecompiledArrayLastIndex()
    println("[longCoerceInLinksPrecompiledKotlin]")
    caseLongCoerceInLinksPrecompiledKotlin()
    println("[nullableListRemovalMatchesPrecompiledKotlin]")
    caseNullableListRemovalMatchesPrecompiledKotlin()
    println("[charSequenceLinesMatchesPrecompiledKotlinConsumer]")
    caseCharSequenceLinesMatchesPrecompiledKotlinConsumer()
    println("[unsigned_string_conversions]")
    caseUnsignedStringConversions()
    println("[nested_array_flatten]")
    caseNestedArrayFlatten()
    println("[grouping_each_count_to]")
    caseGroupingEachCountTo()
    println("[collection_to_boolean_array]")
    caseCollectionToBooleanArray()
    println("[iterable_to_hash_set]")
    caseIterableToHashSet()
    println("[array_as_list_shares_storage]")
    caseArrayAsListSharesStorage()
    println("[list_of_not_null]")
    caseListOfNotNull()
    println("[map_to_list_preserves_order]")
    caseMapToListPreservesOrder()
    println("[mutable_map_iterator_entry_write_through]")
    caseMutableMapIteratorEntryWriteThrough()
    println("[hash_set_factories]")
    caseHashSetFactories()
    println("[char_progression_iterator]")
    caseCharProgressionIterator()
    println("[descending_range_membership]")
    caseDescendingRangeMembership()
    println("[char_range_dynamic_step]")
    caseCharRangeDynamicStep()
    println("[set_builder_freezes_result]")
    caseSetBuilderFreezesResult()
    println("[concrete_map_loops]")
    caseConcreteMapLoops()
    println("[map_entry_components]")
    caseMapEntryComponents()
    println("[char_sequence_views]")
    caseCharSequenceViews()
    println("[char_predicates]")
    caseCharPredicates()
    println("[create_coroutine_deferred_one_shot]")
    caseCreateCoroutineDefersInvocationAndCanOnlyResumeOnce()
    caseFileResolve()
}

private fun casePrecompiledArrayLastIndex() {
    println(longArrayOf(4L, 5L).lastIndex)
    println(longArrayOf().lastIndex)
    println(floatArrayOf(1f, 2f, 3f).lastIndex)
    println(floatArrayOf().lastIndex)
}
