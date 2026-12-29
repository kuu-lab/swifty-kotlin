// DIFF_JVM
// DIFF_SKIP_NATIVE: This suite checks both JVM library implementations.
// DIFF_JVM_RUNTIME_PARITY: class

import java.lang.IllegalArgumentException
import java.security.InvalidParameterException
import java.util.Arrays.sort
import java.util.Collections
import java.util.Comparator
import kotlin.sequences.*
import kotlin.sequences.sequence
import kotlin.sequences.iterator
import kotlin.sequences.sequence as seq
import kotlin.sequences.iterator as iter

private fun caseSharedIteratorAbi() {
    val items: Iterable<Int> = listOf(2, 3, 4)
    println(items.sum())
    println(items.fold(1) { acc, item -> println("fold:$item"); acc + item })
    println(items.reduce { acc, item -> println("reduce:$item"); acc + item })
    println(items.runningReduce { acc, item -> println("running:$item"); acc + item })
    println(emptyList<Int>().runningReduce { acc, item -> acc + item })
    println(emptyList<Int>().sum())
    val map = linkedMapOf("a" to 1, "b" to 2)
    println(map.mapValues { entry -> println("map:${entry.key}"); entry.value * 2 })
    println(map.filterValues { value -> println("filter:$value"); value > 1 })
    println(map)
    println(emptyMap<String, Int>().mapValues { entry -> entry.value })
}

private fun caseIterableSignedSum() {
    val byteSum: Int = listOf(127.toByte(), 1.toByte()).sum()
    val shortSum: Int = listOf(32767.toShort(), 1.toShort()).sum()
    val intSum: Int = listOf(Int.MAX_VALUE, 1).sum()
    val longSum: Long = listOf(Long.MAX_VALUE, 1L).sum()
    val floatSum: Float = listOf(1.25f, 2.75f).sum()
    val doubleSum: Double = listOf(1.25, 2.75).sum()
    val widened: Iterable<Int> = 1..5
    check(byteSum == 128 && shortSum == 32768)
    check(intSum == Int.MIN_VALUE && longSum == Long.MIN_VALUE)
    check(floatSum == 4.0f && doubleSum == 4.0)
    check(widened.sum() == 15)
    println(byteSum)
    println(shortSum)
    println(intSum)
    println(longSum)
    println(floatSum)
    println(doubleSum)
    println(widened.sum())
    check(emptyList<Byte>().sum() == 0)
    check(emptyList<Short>().sum() == 0)
    check(emptyList<Int>().sum() == 0)
    check(emptyList<Long>().sum() == 0L)
    check(emptyList<Float>().sum() == 0.0f)
    check(emptyList<Double>().sum() == 0.0)
    println("empty sums are zero")
    check(listOf(Float.POSITIVE_INFINITY, Float.NEGATIVE_INFINITY).sum().isNaN())
    check(listOf(Double.NaN, 1.0).sum().isNaN())
    println("non-finite sums propagate")
}

private fun caseGroupingAggregateToConcreteMaps() {
    val grouping = listOf("apple", "banana", "avocado", "blueberry", "cherry")
        .groupingBy { it.substring(0, 1) }

    val linked = linkedMapOf("a" to 1)
    val linkedResult = grouping.aggregateTo(linked) { _, n: Int?, e, _ -> (n ?: 0) + e.length }
    check(linkedResult.toString() == "{a=13, b=15, c=6}")
    check(linkedResult === linked)
    println(linkedResult)
    println(linkedResult === linked)

    val hashed = hashMapOf("z" to 5)
    val hashedResult = grouping.aggregateTo(hashed) { _, n: Int?, e, first ->
        if (first) e.length else n!! + e.length
    }
    check(hashedResult.toString() == "{a=12, z=5, b=15, c=6}")
    println(hashedResult)
}

private fun casePrecompiledMapSequenceJoin() {
    val values = linkedMapOf("first" to 1, "second" to 2)
    val entries = values.asSequence()
    values.put("third", 3)
    println(entries.joinToString { it.key + "=" + it.value })
    values.remove("second")
    println(entries.map { it.key }.toList())
    println(emptyMap<String, Int>().asSequence().count())
}

private class JoinObservationBuffer : Appendable {
    val events = mutableListOf<String>()
    override fun append(value: CharSequence?): Appendable {
        events.add(if (value == null) "null" else "sequence:$value")
        return this
    }
    override fun append(value: CharSequence?, startIndex: Int, endIndex: Int): Appendable {
        events.add("range:$value:$startIndex:$endIndex")
        return this
    }
    override fun append(value: Char): Appendable {
        events.add("char:$value")
        return this
    }
}

private fun casePrecompiledJoinToBuffer() {
    val buffer = StringBuilder("before ")
    val joined = listOf(1, 2, 3).joinTo(buffer, prefix = "[", postfix = "]", limit = 1) { "n" + it }
    println(joined === buffer)
    println(joined)
    println(listOf(null, 'x').joinTo(StringBuilder()))
    println(emptyList<Int>().joinTo(StringBuilder(), prefix = "<", postfix = ">"))
    val observed = JoinObservationBuffer()
    val mixed: Iterable<Any?> = listOf(null, "null", 'x', 42, StringBuilder("builder"))
    println(mixed.joinTo(observed, "|", "<", ">") === observed)
    println(observed.events)
    val limited = JoinObservationBuffer()
    println(mixed.joinTo(limited, "|", "<", ">", 1, "..") === limited)
    println(limited.events)
    val zero = JoinObservationBuffer()
    mixed.joinTo(zero, "|", "<", ">", 0, "..")
    println(zero.events)
    val transformed = JoinObservationBuffer()
    mixed.joinTo(transformed, "|", "<", ">", 2, "..") { if (it == null) "replacement" else "transformed:$it" }
    println(transformed.events)
    val empty = JoinObservationBuffer()
    emptyList<Any?>().joinTo(empty, "|", "<", ">")
    println(empty.events)
}

private fun caseOwnIteratorForUsesCursor() {
    val builder = iterator<Int> { yield(1); yield(2) }
    for (value in builder) println(value)
    val offset = 10
    val captured = iterator<Int> { for (value in 1..2) yield(value + offset) }
    for (value in captured) println(value)
    val ordinary: Iterator<Int> = listOf(3, 4).iterator()
    for (value in ordinary) println(value)
    for (value in iterator<Int> {}) println("unexpected")
    val direct = iterator<Int> { yield(5) }
    while (direct.hasNext()) println(direct.next())
    for (value in sequence<Int> { yield(6) }) println(value)
    for (value in listOf(7)) println(value)
    for (value in arrayOf(8)) println(value)
    for (value in "a") println(value)
    for (value in 9..10) println(value)
    val primitive = kotlin.ranges.IntRange(12, 13).iterator()
    for (value in primitive) println(value)
}

private fun caseIterableNumericAverage() {
    val ascending: IntRange = 1..5
    val descending: IntProgression = 5 downTo 1
    val stepped = 2..10 step 3
    val empty: IntRange = 4..1
    val emptyDescending: IntProgression = 1 downTo 4
    val asIterable: Iterable<Int> = descending
    val high = (Int.MAX_VALUE - 2)..Int.MAX_VALUE
    val low = Int.MIN_VALUE..(Int.MIN_VALUE + 2)
    val longRange = 3L..5L
    val values = listOf(
        ascending.average(),
        descending.average(),
        stepped.average(),
        asIterable.average(),
        high.average(),
        low.average(),
        longRange.average(),
        listOf(1.toByte(), 3.toByte()).average(),
        listOf(2.toShort(), 6.toShort()).average(),
        listOf(2L, 8L).average(),
        listOf(1.5f, 2.5f).average(),
        listOf(1.25, 2.75).average()
    )
    check(values == listOf(3.0, 3.0, 5.0, 3.0, 2147483646.0, -2147483647.0, 4.0, 2.0, 4.0, 5.0, 2.0, 2.0))
    for (value in values) println(value)
    check(empty.average().isNaN())
    check(emptyDescending.average().isNaN())
    check(emptyList<Int>().average().isNaN())
    check(emptyList<Double>().average().isNaN())
    println("empty averages are NaN")
}

private fun <T : Comparable<T>> minimum(values: Array<out T>): T? = values.minOrNull()

private fun caseArrayExtrema() {
    val emptyMin = emptyArray<Int>().minOrNull()
    val emptyMax = emptyArray<Int>().maxOrNull()
    check(emptyMin == null && emptyMax == null)
    println(emptyMin)
    println(emptyMax)
    val sortedCandidate = arrayOf(3, -2, 1)
    val genericMin = minimum(sortedCandidate)
    val genericMax = sortedCandidate.maxOrNull()
    check(genericMin == -2 && genericMax == 3)
    println(genericMin)
    println(genericMax)
    val textMin = arrayOf("pear", "apple", "plum").minOrNull()
    val textMax = arrayOf("pear", "apple", "plum").maxOrNull()
    check(textMin == "apple" && textMax == "plum")
    println(textMin)
    println(textMax)
    val emptyIntsMin = intArrayOf().minOrNull()
    val emptyIntsMax = intArrayOf().maxOrNull()
    check(emptyIntsMin == null && emptyIntsMax == null)
    println(emptyIntsMin)
    println(emptyIntsMax)
    val ints = intArrayOf(9, -2, 5)
    val intsMin = ints.minOrNull()
    val intsMax = ints.maxOrNull()
    check(intsMin == -2 && intsMax == 9)
    println(intsMin)
    println(intsMax)
    val minNaN = arrayOf(2.0f, Float.NaN).minOrNull()
    val maxNaN = arrayOf(Float.NaN, 2.0f).maxOrNull()
    check(minNaN.toString() == "NaN" && maxNaN.toString() == "NaN")
    println(minNaN)
    println(maxNaN)
    val minZero = arrayOf(0.0, -0.0).minOrNull()
    val maxZero = arrayOf(-0.0, 0.0).maxOrNull()
    check(minZero.toString() == "-0.0" && maxZero.toString() == "0.0")
    println(minZero)
    println(maxZero)
}

enum class Room { NORTH, SOUTH }

fun containsSouth(rooms: Iterable<Room>): Boolean {
    rooms.firstOrNull { if (it == Room.SOUTH) return true; false }
    return false
}

private val resultsArrayFirstOrNullPredicatePreservesShortCircuitAndNullability = mutableListOf<String>()
private fun observeArrayFirstOrNullPredicatePreservesShortCircuitAndNullability(value: Any?) {
    val text = value.toString()
    resultsArrayFirstOrNullPredicatePreservesShortCircuitAndNullability.add(text)
    println(text)
}

private fun arrayShortCircuitAccepted(values: Array<out String>): String {
    values.firstOrNull { if (it == "hit") return "non-local"; false }
    return "none"
}
private fun caseArrayFirstOrNullPredicatePreservesShortCircuitAndNullability() {
    val values: Array<out String?> = arrayOf(null, "hit", "last")
    var calls = 0
    observeArrayFirstOrNullPredicatePreservesShortCircuitAndNullability(values.firstOrNull { calls++; it == null })
    observeArrayFirstOrNullPredicatePreservesShortCircuitAndNullability(calls)
    calls = 0
    observeArrayFirstOrNullPredicatePreservesShortCircuitAndNullability(values.firstOrNull { calls++; it == "hit" })
    observeArrayFirstOrNullPredicatePreservesShortCircuitAndNullability(calls)
    calls = 0
    observeArrayFirstOrNullPredicatePreservesShortCircuitAndNullability(values.firstOrNull { calls++; false })
    observeArrayFirstOrNullPredicatePreservesShortCircuitAndNullability(calls)
    calls = 0
    observeArrayFirstOrNullPredicatePreservesShortCircuitAndNullability(emptyArray<String>().firstOrNull { calls++; true })
    observeArrayFirstOrNullPredicatePreservesShortCircuitAndNullability(calls)
    observeArrayFirstOrNullPredicatePreservesShortCircuitAndNullability(arrayShortCircuitAccepted(arrayOf("skip", "hit", "last")))
    observeArrayFirstOrNullPredicatePreservesShortCircuitAndNullability(arrayShortCircuitAccepted(arrayOf("skip")))
}

private fun caseIterableFirstOrNullStopsAtFirstMatch() {
    val south = Room.entries.firstOrNull { it.name == "SOUTH" }
    val west = Room.entries.firstOrNull { it.name == "WEST" }
    check(south == Room.SOUTH && west == null)
    println(south)
    println(west)
    val visited = mutableListOf<String?>()
    val rooms: Iterable<String?> = listOf(null, "north", "south")
    val first = rooms.firstOrNull { visited.add(it); it != null }
    check(first == "north" && visited.toString() == "[null, north]")
    println(first)
    println(visited)
    val absent = emptyList<String>().firstOrNull { visited.add(it); true }
    check(absent == null && visited.toString() == "[null, north]")
    println(absent)
    println(visited)
    val found = containsSouth(Room.entries)
    check(found)
    println(found)
}

private fun caseOwnedM20PairsGroupingAssociationsAndZip() {
    println(listOf(1, 2).zip(listOf("a", "b")).map { (a, b) -> "$a$b" });
    println(listOf(1) zip listOf(2)); println((sequenceOf(1) zip sequenceOf(2)).toList())
    val p = "a" to 1; println(p); println(p.first); println(p.second); val (a, b) = p; println("$a:$b")
    println(p == Pair("a", 1)); println(p.copy(second = 2)); println(listOf(p).joinToString())
    val words = listOf("a", "bb", "c", "dd")
    println(words.groupBy { it.length }); println(words.groupBy({ it.length }) { it.uppercase() })
    println(words.associate { it.length to it }); println(words.associateBy { it.length })
    println(words.associateBy({ it.length }) { it.uppercase() }); println(words.associateWith { it.length })
    val (yes, no) = words.partition { it.length == 1 }; println(yes); println(no)
    println(words.zip(listOf(1, 2))); println(words.zip(arrayOf(1, 2)) { x, y -> "$x$y" })
    println(words.zipWithNext()); println(words.zipWithNext { x, y -> x + y })
    println(listOf("a", "b", "a").associateWith { if (it == "a") null else 2 })
    println(words.groupBy { if (it.length == 1) null else 2 })
    println(listOf("b" to 1, "a" to 2, "b" to 3).toMap())
    println(words.joinToString(separator = "/", prefix = "[", postfix = "]", limit = 2) { it.uppercase() })
    println(emptyList<String>().joinToString()); println(words.take(2)); println(words.drop(2))
    println(listOf(3, 1, 2, 1).distinct().sorted()); println(words.sortedBy { it.length })
    println(words.asSequence().zip(sequenceOf(1, 2)).toList())
}

private fun caseOwnedM20LazySequencesAndTerminals() {
    var calls = 0
    val s = generateSequence(1) { if (it < 5) it + 1 else null }.map { calls++; it * 2 }.filter { it > 2 }.onEach { println("seen$it") }
    println(calls); println(s.drop(1).take(2).joinToString()); println(calls)
    println(s.take(0).toList()); println(calls)
    println(sequenceOf(3, 1, 3, 2).distinct().sorted().toList())
    println(sequenceOf("a", "bb", "c").groupBy { it.length })
    println(sequenceOf(1, 2, 3).associate { it to "v$it" })
    println(sequenceOf(1, 2, 3).partition { it > 1 })
    println(sequenceOf(1, 2, 3).zipWithNext { a, b -> a + b }.toList())
    println(sequenceOf(1, 2).flatMap { sequenceOf(it, it) }.toList())
    println(sequenceOf(1, 2, 3).mapIndexed { i, n -> i + n }.toList())
    println(sequenceOf(1, 2, 3).mapNotNull { if (it == 2) null else it }.toList())
    println(sequenceOf<Int?>(null, 1, null).filterNotNull().toList())
    println(sequenceOf(1, 2, 3).takeWhile { it < 3 }.toList())
    println(sequenceOf(1, 2, 3).dropWhile { it < 2 }.toList())
    println(sequenceOf(1, 2, 3).fold(0) { a, b -> a + b })
    println(sequenceOf(1, 2, 3).any { it == 2 }); println(sequenceOf(1, 2).all { it > 0 })
    println(sequenceOf(1, 2, 3).first { it > 1 }); println(emptySequence<Int>().firstOrNull())
    println(sequenceOf(1, 2, 3).chunked(2).toList()); println(sequenceOf(1, 2, 3).windowed(2, partialWindows = true).toList())
    var n = 0; val once = generateSequence { if (n < 2) ++n else null }; println(once.toList())
    try { once.toList() } catch (e: IllegalStateException) { println("once") }
    val iterator = listOf(4, 5).iterator(); val single = iterator.asSequence(); println(single.toList())
    try { single.toList() } catch (e: IllegalStateException) { println("iterator") }
    try { sequenceOf(1).take(-1) } catch (e: IllegalArgumentException) { println("take") }
    println(sequenceOf(1, 2, 1).distinctBy { it % 2 }.toList())
}

private fun caseOwnedM20ArraysTextAndBoxedValues() {
    println(arrayOf("a", "bb", "c").groupBy { it.length })
    println(intArrayOf(1, 2, 3).associate { it to it * 2 })
    println(charArrayOf('a', 'b').zip(listOf(1, 2)))
    println(uintArrayOf(0u, UInt.MAX_VALUE, 1u).groupBy { it > 0u })
    println(ubyteArrayOf(0u, 255u).associateWith { it.toInt() })
    println(ushortArrayOf(0u, 65535u).partition { it > 0u })
    val chars: CharSequence = StringBuilder("abcd")
    val parts = chars.partition { it < 'c' }; println(parts); println(parts.first.javaClass.name)
    val strings = "abcd".partition { it < 'c' }; println(strings); println(strings.first.javaClass.name)
    println("abca".groupBy { it }); println("abc".associate { it to it.code })
    println("abc".zip("XY")); println("abc".zip("XY") { a, b -> "$a$b" })
    println(intArrayOf(1, 2, 3).joinToString()); println(arrayOf("a", "b").joinToString { it.uppercase() })
    val array = uintArrayOf(1u, UInt.MAX_VALUE); val sequence = array.asSequence(); array[0] = 2u
    println(sequence.toList()); println(array.joinToString())
    println("a界".asSequence().map { it.code }.joinToString())
    println(arrayOf(1, 2).asSequence().toList()); println(charArrayOf('a', 'b').asSequence().toList())
    val elements = arrayOf(1, 2); val seq = sequenceOf(*elements, 3); elements[0] = 9; println(seq.toList())
}

class Key(val n: Int) { override fun hashCode(): Int { println("hash$n"); return n } }
fun second(): Pair<Key, Int> { println("second"); return Key(2) to 2 }
fun element(): Int { println("left"); return 1 }
fun container(): Sequence<Int> { println("right"); return sequenceOf(1, 2) }
fun argument(n: Int): String { println("arg$n"); return "[$n]" }
private fun caseOwnedM20SequenceEvaluationOrderAndBounds() {
    println(element() in container()); println(3 !in sequenceOf(1, 2)); println(1 in listOf(1, 2))
    println(1.to(that = 2))
    println(setOf("a", "b", "a")); println(mapOf(pair = "a" to 1)); println(listOf(element = 1)); println(setOf(element = 2)); println(sequenceOf(element = 3).toList())
    val pairs = arrayOf("a" to 1, "b" to 2); println(mapOf(*pairs)); println(mutableMapOf(pairs = pairs))
    println(mapOf(Key(9) to 9).size); println(setOf(Key(8)).size)
    val first = Key(1) to 1; println(mapOf(first, second()).size)
    var read = 0; println(sequenceOf(1, 2, 3).onEach { read++ }.asIterable().zip(arrayOf(9))); println(read)
    println(sequenceOf("NaN".toDouble(), 1.0).minOrNull()); println(sequenceOf("NaN".toFloat(), 1.0f).minOrNull())
    println(sequenceOf("NaN".toDouble(), 1.0).maxOrNull()); println(sequenceOf("NaN".toFloat(), 1.0f).maxOrNull())
    var consumed = 0; var transformed = 0
    val seq = sequenceOf(1, 2, 3).onEach { consumed++ }
    println(seq.joinToString(limit = 1) { transformed++; "v$it" }); println("$consumed/$transformed")
    consumed = 0; transformed = 0
    println(seq.joinToString(limit = 0) { transformed++; "v$it" }); println("$consumed/$transformed")
    println(sequenceOf(1, 2).joinToString(postfix = argument(1), prefix = argument(2), separator = argument(3)))
    var left = 0; var right = 0
    val xs = sequenceOf(1, 2, 3).map { left++; it }.asIterable()
    val ys = sequenceOf(4).map { right++; it }.asIterable()
    println(xs.zip(ys)); println("$left/$right")
    val values = mutableListOf(1, 2); val view = values.asSequence(); values.add(3); println(view.toList())
    val empty = emptySequence<Int>(); println(empty.toList()); println(sequenceOf<Int>().toList())
    println(sequenceOf(3, 1, 2).sortedDescending().toList())
    println(sequenceOf("bbb", "a", "cc").sortedBy { it.length }.toList())
    println(sequenceOf("bbb", "a", "cc").sortedByDescending { it.length }.toList())
    println(sequenceOf(1, 2).flatMap { listOf(it, it) }.toList())
    println(sequenceOf(listOf(1, 2), listOf(3)).flatten().toList())
    println(sequenceOf(sequenceOf(1), sequenceOf(2)).flatten().toList())
    println(sequenceOf(1, 2, 3).filterIndexed { i, n -> i % 2 == 0 }.toList())
    println(sequenceOf(1, 2, 3).mapIndexedNotNull { i, n -> if (i == 1) null else n }.toList())
    println(sequenceOf(3, 1, 2).minOrNull()); println(sequenceOf(3, 1, 2).maxOrNull())
    println(sequenceOf(1, 2, 3).last()); println(empty.lastOrNull()); println(sequenceOf(1).single())
    println(sequenceOf(1, 2).singleOrNull()); println(sequenceOf(1, 2).elementAt(1)); println(empty.elementAtOrNull(0))
    println(sequenceOf("a" to 1, "a" to 2).toMap())
    println(sequenceOf(1, 2, 1).toMutableSet()); println(sequenceOf(1, 2).count())
    try { empty.first() } catch (e: NoSuchElementException) { println("empty") }
    try { sequenceOf(1, 2).single() } catch (e: IllegalArgumentException) { println("many") }
    try { sequenceOf(1).drop(-1) } catch (e: IllegalArgumentException) { println("drop") }
    try { sequenceOf(1).windowed(0) } catch (e: IllegalArgumentException) { println("window") }
    var seed = 0; val generator = generateSequence({ seed++; 1 }) { if (it < 2) it + 1 else null }
    println(seed); println(generator.toList()); println(generator.toList()); println(seed)
}

private fun caseHashMapFactoryOrderAfterGrowth() {
    val keys = listOf("z", "a", "q", "b", "y", "c", "p")
    val empty = hashMapOf<String, Int>()
    for (k in keys) empty.put(k, k.length)
    check(empty.toString() == "{p=1, a=1, q=1, b=1, c=1, y=1, z=1}")
    println(empty)

    val noPairs: HashMap<String, Int> = hashMapOf(*arrayOf<Pair<String, Int>>())
    for (k in keys) noPairs.put(k, k.length)
    check(noPairs.toString() == "{p=1, a=1, q=1, b=1, c=1, y=1, z=1}")
    println(noPairs)

    val one = hashMapOf("z" to 0)
    for (k in keys.drop(1)) one.put(k, k.length)
    check(one.toString() == "{p=1, a=1, q=1, b=1, c=1, y=1, z=0}")
    println(one)
    val multiple = hashMapOf("z" to 5, "a" to 1, "b" to 2, "c" to 3)
    check(multiple.toString() == "{a=1, z=5, b=2, c=3}")
    println(multiple)
}

private fun observeBoundary(values: IntArray, range: IntRange, label: String): String {
    val outcome = try {
        values.sliceArray(range)
        "accepted"
    } catch (_: ArrayIndexOutOfBoundsException) {
        "start"
    } catch (_: IndexOutOfBoundsException) {
        "end"
    }
    println("$label:$outcome")
    return outcome
}

private val outputIndexedArrayOperatorsPreserveResolvedGetSetAndEvaluationOrder = StringBuilder()

private fun observeIndexedArrayOperatorsPreserveResolvedGetSetAndEvaluationOrder(value: Any?) {
    val text = value.toString()
    outputIndexedArrayOperatorsPreserveResolvedGetSetAndEvaluationOrder.append(text).append('\n')
    println(text)
}

fun observeIndexedArrayOperatorsPreserveResolvedGetSetAndEvaluationOrderFragment(value: Any?) {
    val text = value.toString()
    outputIndexedArrayOperatorsPreserveResolvedGetSetAndEvaluationOrder.append(text)
    print(text)
}

data class ArrayAccessPoint(val x: Int, val y: Int)
class ArrayAccessNotification
val arrayAccessData = arrayOf(charArrayOf('O'))
operator fun Array<CharArray>.set(at: ArrayAccessPoint, c: Char) {
    observeIndexedArrayOperatorsPreserveResolvedGetSetAndEvaluationOrderFragment("S"); this[at.y][at.x] = c
}
operator inline fun Array<CharArray>.get(at: ArrayAccessPoint): Char {
    observeIndexedArrayOperatorsPreserveResolvedGetSetAndEvaluationOrderFragment("T"); return this[at.y][at.x]
}
operator fun Array<CharArray>.get(at: ArrayAccessNotification) { observeIndexedArrayOperatorsPreserveResolvedGetSetAndEvaluationOrderFragment("U") }
fun arrayAccessGrid(): Array<CharArray> { observeIndexedArrayOperatorsPreserveResolvedGetSetAndEvaluationOrderFragment("G"); return arrayAccessData }
fun arrayAccessPoint(): ArrayAccessPoint { observeIndexedArrayOperatorsPreserveResolvedGetSetAndEvaluationOrderFragment("P"); return ArrayAccessPoint(0, 0) }
fun arrayAccessValue(): Char { observeIndexedArrayOperatorsPreserveResolvedGetSetAndEvaluationOrderFragment("V"); return '.' }
private fun caseIndexedArrayOperatorsPreserveResolvedGetSetAndEvaluationOrder() {
    arrayAccessGrid()[arrayAccessPoint()] = arrayAccessValue(); observeIndexedArrayOperatorsPreserveResolvedGetSetAndEvaluationOrder(arrayAccessData[0][0])
    observeIndexedArrayOperatorsPreserveResolvedGetSetAndEvaluationOrder(arrayAccessGrid()[arrayAccessPoint()])
    arrayAccessGrid().set(arrayAccessPoint(), arrayAccessValue()); observeIndexedArrayOperatorsPreserveResolvedGetSetAndEvaluationOrder(arrayAccessData[0][0])
    observeIndexedArrayOperatorsPreserveResolvedGetSetAndEvaluationOrder(arrayAccessGrid().get(arrayAccessPoint()))
    arrayAccessData[0][0] = '#'; observeIndexedArrayOperatorsPreserveResolvedGetSetAndEvaluationOrder(arrayAccessData[0][0])
    val ints = intArrayOf(1); ints[0] = 7; observeIndexedArrayOperatorsPreserveResolvedGetSetAndEvaluationOrder(ints[0])
    arrayAccessData[ArrayAccessNotification()]; observeIndexedArrayOperatorsPreserveResolvedGetSetAndEvaluationOrder(""); arrayAccessData.get(ArrayAccessNotification()); observeIndexedArrayOperatorsPreserveResolvedGetSetAndEvaluationOrder("")
}

private val outputJdkSortProfilesPreserveGenericSAMAndExceptions = StringBuilder()

private fun observeJdkSortProfilesPreserveGenericSAMAndExceptions(value: Any?) {
    val text = value.toString()
    outputJdkSortProfilesPreserveGenericSAMAndExceptions.append(text).append('\n')
    println(text)
}

data class Job(val finish: Int, val name: String)
private fun caseJdkSortProfilesPreserveGenericSAMAndExceptions() {
    val numbers = intArrayOf(4, -2, 4, 1)
    sort(numbers); observeJdkSortProfilesPreserveGenericSAMAndExceptions(numbers.joinToString())
    sort(intArrayOf())
    val jobs: List<Job> = mutableListOf(Job(2, "a"), Job(1, "b"), Job(2, "c"))
    Collections.sort(jobs, Comparator.comparingInt { x: Job -> x.finish })
    for (job in jobs) observeJdkSortProfilesPreserveGenericSAMAndExceptions(job.name)
    try { throw InvalidParameterException("negative") }
    catch (e: IllegalArgumentException) { observeJdkSortProfilesPreserveGenericSAMAndExceptions(e.message) }
    observeJdkSortProfilesPreserveGenericSAMAndExceptions(InvalidParameterException().message)
}

private val outputJavaLangConstantsExceptionsAndArraycopy = StringBuilder()

private fun observeJavaLangConstantsExceptionsAndArraycopy(value: Any?) {
    val text = value.toString()
    outputJavaLangConstantsExceptionsAndArraycopy.append(text).append('\n')
    println(text)
}

private fun caseJavaLangConstantsExceptionsAndArraycopy() {
    observeJavaLangConstantsExceptionsAndArraycopy(Math.PI); observeJavaLangConstantsExceptionsAndArraycopy(Math.E)
    val values = intArrayOf(1, 2, 3, 4)
    System.arraycopy(values, 0, values, 1, 3)
    observeJavaLangConstantsExceptionsAndArraycopy(values.joinToString())
    val objects = arrayOf("a", "b", "c")
    System.arraycopy(objects, 1, objects, 0, 2)
    observeJavaLangConstantsExceptionsAndArraycopy(objects.joinToString())
    try { System.arraycopy(null, 0, objects, 0, 0) }
    catch (e: NullPointerException) { observeJavaLangConstantsExceptionsAndArraycopy("null") }
    try { System.arraycopy(values, 0, values, 0, -1) }
    catch (e: IndexOutOfBoundsException) { observeJavaLangConstantsExceptionsAndArraycopy("bounds") }
    try { throw IllegalArgumentException("expected") }
    catch (e: kotlin.IllegalArgumentException) { observeJavaLangConstantsExceptionsAndArraycopy(e.message) }
}

private val outputMapFilterPreservesIterationOrderAndTheInputMap = StringBuilder()

private fun observeMapFilterPreservesIterationOrderAndTheInputMap(value: Any?) {
    val text = value.toString()
    outputMapFilterPreservesIterationOrderAndTheInputMap.append(text).append('\n')
    println(text)
}

private fun caseMapFilterPreservesIterationOrderAndTheInputMap() {
    val items = linkedMapOf("one" to 1, "two" to 2, "three" to 3)
    observeMapFilterPreservesIterationOrderAndTheInputMap(items.filter { it.value % 2 != 0 }.keys.joinToString())
    observeMapFilterPreservesIterationOrderAndTheInputMap(items.filter { entry -> entry.key == "absent" }.isEmpty())
    observeMapFilterPreservesIterationOrderAndTheInputMap(items.toList().map { it.first }.joinToString())
}

private val outputOwnStdlibUntilAndRangeAll = StringBuilder()

private fun observeOwnStdlibUntilAndRangeAll(value: Any?) {
    val text = value.toString()
    outputOwnStdlibUntilAndRangeAll.append(text).append('\n')
    println(text)
}

fun findFirst(): Int { (1..3).all { if (it == 2) return it; true }; return -1 }
private fun caseOwnStdlibUntilAndRangeAll() {
    var sum = 0
    val end = 4
    for (i in 1 until end) sum += i
    observeOwnStdlibUntilAndRangeAll(sum)
    val range = 2 until 5
    observeOwnStdlibUntilAndRangeAll(range.first); observeOwnStdlibUntilAndRangeAll(range.last)
    observeOwnStdlibUntilAndRangeAll((1 until Int.MIN_VALUE).isEmpty())
    observeOwnStdlibUntilAndRangeAll((Int.MAX_VALUE until Int.MAX_VALUE).isEmpty())
    var calls = 0
    observeOwnStdlibUntilAndRangeAll((2..5).all { calls++; it < 4 }); observeOwnStdlibUntilAndRangeAll(calls)
    observeOwnStdlibUntilAndRangeAll((1..0).all { calls++; false }); observeOwnStdlibUntilAndRangeAll(calls)
    observeOwnStdlibUntilAndRangeAll((Int.MAX_VALUE..Int.MAX_VALUE).all { it == Int.MAX_VALUE })
    observeOwnStdlibUntilAndRangeAll(findFirst())
}

private fun caseIntArraySliceArrayBoundaries() {
    val values = intArrayOf(1, 2, 3)
    val all = values.sliceArray(0..2).contentToString()
    val end = values.sliceArray(1..2).contentToString()
    check(all == "[1, 2, 3]" && end == "[2, 3]")
    println(all)
    println(end)
    val reverse = values.sliceArray(2..1).contentToString()
    val reversedPastEnd = values.sliceArray(4..3).contentToString()
    val empty = IntArray(0).sliceArray(0..-1).contentToString()
    check(reverse == "[]" && reversedPastEnd == "[]" && empty == "[]")
    println(reverse)
    println(reversedPastEnd)
    println(empty)
    check(observeBoundary(values, -1..1, "negative") == "start")
    check(observeBoundary(values, 0..3, "past-end") == "end")
}

private fun <T> renderArrayWithIndexEntries(entries: Iterable<IndexedValue<T>>): String {
    val result = StringBuilder()
    for ((index, value) in entries) result.append("$index:$value ")
    return result.toString().trimEnd()
}

private fun <T> checkArrayWithIndexResult(actual: T, expected: T) {
    check(actual == expected)
    println(actual)
}

private fun <T> printArrayWithIndexDirect(array: Array<out T>, expected: List<String>) {
    var count = 0
    for ((index, value) in array.withIndex()) {
        checkArrayWithIndexResult("$index:$value", expected[count])
        count++
    }
    check(count == expected.size)
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun caseArrayWithIndex() {
    val objects = arrayOf<String?>(null, "before")
    printArrayWithIndexDirect(objects, listOf("0:null", "1:before"))
    val indexedObjects: Iterable<IndexedValue<String?>> = objects.withIndex()
    objects[1] = "after"
    checkArrayWithIndexResult(renderArrayWithIndexEntries(indexedObjects), "0:null 1:after")

    val ints = intArrayOf(10, 20, 30)
    var directCount = 0
    val directExpected = listOf(10, 21, 32)
    for ((index, value) in ints.withIndex()) {
        checkArrayWithIndexResult(index + value, directExpected[directCount])
        directCount++
    }
    check(directCount == directExpected.size)
    val indexedInts: Iterable<IndexedValue<Int>> = ints.withIndex()
    val cursor = indexedInts.iterator()
    checkArrayWithIndexResult(cursor.hasNext(), true)
    ints[0] = 9
    val first = cursor.next()
    checkArrayWithIndexResult("${first.index}:${first.value}", "0:9")
    ints[1] = 8
    checkArrayWithIndexResult(renderArrayWithIndexEntries(indexedInts), "0:9 1:8 2:30")
    val second = cursor.next()
    checkArrayWithIndexResult("${second.index}:${second.value}", "1:8")

    checkArrayWithIndexResult(renderArrayWithIndexEntries(byteArrayOf(-128, 127).withIndex()), "0:-128 1:127")
    checkArrayWithIndexResult(renderArrayWithIndexEntries(shortArrayOf(-32768, 32767).withIndex()), "0:-32768 1:32767")
    checkArrayWithIndexResult(renderArrayWithIndexEntries(longArrayOf(2147483648L, -1L).withIndex()), "0:2147483648 1:-1")
    checkArrayWithIndexResult(renderArrayWithIndexEntries(floatArrayOf(1.5f, -2.0f).withIndex()), "0:1.5 1:-2.0")
    checkArrayWithIndexResult(renderArrayWithIndexEntries(doubleArrayOf(2.5, -3.0).withIndex()), "0:2.5 1:-3.0")
    checkArrayWithIndexResult(renderArrayWithIndexEntries(booleanArrayOf(true, false).withIndex()), "0:true 1:false")
    checkArrayWithIndexResult(renderArrayWithIndexEntries(charArrayOf('a', 'z').withIndex()), "0:a 1:z")

    var uintCount = 0
    val uintExpected = listOf("0:4294967295", "1:1")
    for ((index, value) in uintArrayOf(4294967295u, 1u).withIndex()) {
        checkArrayWithIndexResult("$index:$value", uintExpected[uintCount])
        uintCount++
    }
    check(uintCount == uintExpected.size)
    var ulongCount = 0
    for ((index, value) in ulongArrayOf(18446744073709551615uL).withIndex()) {
        checkArrayWithIndexResult("$index:$value", "0:18446744073709551615")
        ulongCount++
    }
    check(ulongCount == 1)
    val uints = uintArrayOf(1u, 2u)
    val indexedUInts: Iterable<IndexedValue<UInt>> = uints.withIndex()
    uints[0] = 4294967295u
    checkArrayWithIndexResult(renderArrayWithIndexEntries(indexedUInts), "0:4294967295 1:2")
    checkArrayWithIndexResult(renderArrayWithIndexEntries(ulongArrayOf(18446744073709551615uL, 3uL).withIndex()), "0:18446744073709551615 1:3")
    checkArrayWithIndexResult(renderArrayWithIndexEntries(ubyteArrayOf(255u, 4u).withIndex()), "0:255 1:4")
    checkArrayWithIndexResult(renderArrayWithIndexEntries(ushortArrayOf(65535u, 5u).withIndex()), "0:65535 1:5")

    for ((index, value) in intArrayOf().withIndex()) error("unexpected $index:$value")
    checkArrayWithIndexResult(emptyArray<String>().withIndex().iterator().hasNext(), false)
    checkArrayWithIndexResult(uintArrayOf().withIndex().iterator().hasNext(), false)
    val empty = intArrayOf().withIndex().iterator()
    checkArrayWithIndexResult(empty.hasNext(), false)
    try {
        empty.next()
        error("unexpected element")
    } catch (e: NoSuchElementException) {
        println("exhausted")
    }
}

fun sum(values: IntArray): Int { var total = 0; for (value in values) { total += value }; return total }
private fun caseOwnedPrimitiveAndReferenceArraysExecute() {
    val values = intArrayOf(2, 3, 4)
    values[1] = 8
    values[2] += 1
    println(values.size)
    println(sum(values))
    val zero = LongArray(2)
    zero[0] = 9L
    println(zero[0] + zero[1])
    val words = arrayOf("one", "two")
    words[1] = "three"
    for (word in words) { println(word) }
    val nullable = arrayOfNulls<String>(2)
    nullable[0] = "ok"
    println(nullable[0])
    println(nullable[1])
    val nested = arrayOf(intArrayOf(6))
    println(nested[0][0])
    println(booleanArrayOf(true, false)[1])
    println(doubleArrayOf(1.5, 2.5)[0])
}

private fun caseOwnedCollectionsAndIterationExecute() {
    val values = mutableListOf(2, 3, 4)
    values.add(5)
    values[0] = 10
    println(values.size)
    println(values.removeAt(1))
    var sum = 0
    for (value in values) { if (value == 4) continue; sum += value }
    println(sum)
    val view: List<Int> = values
    println(view[1])
    val names = setOf("a", "b", "a")
    println(names.size)
    for (name in names) { println(name) }
    val counts = mutableMapOf<String, Int>()
    counts["answer"] = 42
    println(counts["answer"]!!)
    println(counts["absent"])
    println(counts.containsKey("answer"))
    for (key in counts.keys) { println(key) }
    val initial = mapOf("a" to 1, "b" to 2)
    println(initial["b"])
    println(emptyList<String>().isEmpty())
}

private fun caseOwnedCollectionHigherOrderOperationsAndArrayInitializers() {
    var total = 0
    val mapped = listOf(1, 2, 3).map { it * 2 }.filter { it > 2 }
    mapped.forEach { value -> if (value == 4) return@forEach; total += value }
    println(total)
    println(mapped.fold(10) { sum, value -> sum + value })
    val values = IntArray(3) { index -> index + 1 }
    println(values.fold(0) { sum, value -> sum + value })
    val words = Array<String>(2) { index -> if (index == 0) "first" else "second" }
    words.forEach { println(it) }
    val emit: (String) -> Unit = { println(it) }
    words.forEach(emit)
    val action: () -> Unit = { println("unit") }
    action()
    val square: (Int) -> Int = { it * it }
    val squared = values.map(square)
    println(squared[2])
}

private fun caseOwnedM21BuildersYieldAllAndLazyIteration() {
    val values = sequence { println("start"); yield(1); println("next"); yieldAll(listOf(2, 3)); yieldAll(sequenceOf(4)); yieldAll(listOf(5).iterator()); println("done") }
    println("created")
    val it = values.iterator(); println("iterator"); println(it.hasNext()); println(it.hasNext()); println(it.next()); println(it.next()); println(values.toList()); println(it.asSequence().toList())
    val empty = sequence<Int> { yieldAll(emptyList<Int>()); yieldAll(emptySequence<Int>()); yieldAll(emptyList<Int>().iterator()); println("empty"); yield(9) }
    println(empty.toList())
    val direct = iterator { yield("a"); yieldAll(sequenceOf("b", "c")) }
    println(direct.next()); println(direct.asSequence().joinToString()); println(direct.hasNext())
    try { direct.next() } catch (e: NoSuchElementException) { println("end") }
    println(sequence<Int> {}.toList())
    println(sequence<Int?>(block = { yield(null); yield(1); yieldAll(listOf(null, 2)) }).toList())
}

private fun caseOwnedM21ControlFlowFinallyAndFailure() {
    var finished = 0
    val values = sequence { try { yield(1); yield(2) } finally { finished++; println("finally") } }
    println(values.first()); println(finished)
    val it = values.iterator(); println(it.next()); println(it.next()); println(finished); println(it.hasNext()); println(finished)
    val broken = iterator<Int> { try { yield(3); throw IllegalArgumentException("boom") } finally { println("failure-finally") } }
    println(broken.next())
    try { broken.hasNext() } catch (e: IllegalArgumentException) { println(e.message) }
    try { broken.hasNext() } catch (e: IllegalStateException) { println(e.message) }
    val caught = sequence {
        try { yield(4); throw IllegalStateException("caught") }
        catch (e: IllegalStateException) { println(e.message); yield(5) }
        finally { println("caught-finally") }
        for (n in 1..4) { if (n == 2) continue; if (n == 4) break; yield(n) }
        return@sequence
    }
    println(caught.toList())
    var outerFinally = false
    val delegated = sequence<Int> { try { yieldAll(sequence<Int> { yield(8); throw IllegalStateException("delegate") }) } finally { outerFinally = true } }.iterator()
    println(delegated.next()); try { delegated.hasNext() } catch (e: IllegalStateException) { println(e.message) }; println(outerFinally)
    println(sequence<Int> { try { yield(6); return@sequence } finally { yield(7) } }.toList())
    var calls = 0
    val endless = sequence { var n = 0; while (true) { calls++; yield(n++) } }
    println(endless.take(3).toList()); println(calls)
}

suspend fun <T> SequenceScope<T>.twice(value: T) { yield(value); this.yield(value) }
inline fun action(block: () -> Unit) { block() }
class Owner(val n: Int) {
    suspend fun SequenceScope<Int>.member() { twice(n); yield(n + 1) }
    fun values(): Sequence<Int> = sequence { member(); this.yield(this@Owner.n + 2) }
}
inline fun <reified T> selected(values: List<Any>): Sequence<T> = sequence { for (item in values) { if (item is T) yield(item) } }
private fun caseOwnedM21CaptureGenericHelpersAndReceiverFunctions() {
    println(Owner(3).values().toList())
    val f: suspend SequenceScope<Int>.() -> Unit = { yield(7) }
    println(sequence(block = f).toList()); println(iterator(block = f).asSequence().toList())
    println(sequence<Int> { f(); f(this); this.f() }.toList())
    var total = 10
    val shared = sequence { var local = 0; action { yield(total) }; listOf(1, 2).forEach { local += it; total++; yield(local + total) } }
    println(shared.toList()); println(shared.toList()); println(total)
    val left = shared.iterator(); val right = shared.iterator(); println(left.next()); println(right.next()); println(left.next()); println(right.next())
    println(selected<String>(listOf<Any>(1, "x", 2, "y")).toList())
    println(sequence<Long> { yield(4294967296L); yieldAll(listOf(9L)) }.toList())
    println(sequence<UInt> { yield(UInt.MAX_VALUE); yield(0u) }.toList())
    println(sequence<Char> { yield('界'); yieldAll("ab".asSequence()) }.joinToString())
}

suspend fun <S: SequenceScope<Int>> S.genericYield() { yield(10) }
suspend fun forward(f: suspend SequenceScope<Int>.() -> Unit, scope: SequenceScope<Int>) { f(scope) }
suspend fun SequenceScope<Int>?.nullableSmart() { if (this != null) yield(2) }
@JvmInline value class Id(val value: Int)
private fun caseOwnedM21RestrictedReceiverTypesAndFunctionValues() {
    val f: suspend SequenceScope<Int>.() -> Unit = { yield(7) }
    val delegated: suspend SequenceScope<Int>.() -> Unit = { val alias = this; f(alias); this.f() }
    println(sequence(block = delegated).toList())
    println(sequence<Int> { nullableSmart(); genericYield() }.toList())
    val values = sequence { yieldAll(listOf(1, 2)); yieldAll(sequenceOf(3)) }; println(values.toList())
    println(iterator { yieldAll(listOf("x", "y")) }.asSequence().toList())
    println(seq { yieldAll(listOf(5, 6)) }.toList()); println(iter { yieldAll(listOf(7, 8)) }.asSequence().toList())
    println(kotlin.sequences.sequence { yieldAll(listOf(9)) }.toList()); println(kotlin.sequences.iterator { yieldAll(listOf(10)) }.asSequence().toList())
    println(sequence<Int> { buildString { yield(11); append("x") }; yield(12) }.toList())
    println(iter<Int> { yield(13); return@iter }.asSequence().toList())
    println(sequence<Id> { yield(Id(1)); yieldAll(listOf(Id(2))) }.map { it.value }.toList())
    println(sequence { yield(intArrayOf(3)); yieldAll(listOf(intArrayOf(4))) }.map { it[0] }.toList())
}

private fun stopFilterNotEarly(values: Iterable<String?>): String {
    values.filterNot { if (it == null) return "early" else false }
    return "finished"
}
private fun caseIterableFilterNotOwnedStdlib() {
    val values: Iterable<String?> = listOf("first", null, "second", "first")
    println(values.filterNot { it == "first" })
    println(values.filterNot { true })
    println(emptyList<String>().filterNot { error("must not run") })
    println(stopFilterNotEarly(values))
}

private fun caseSequenceAveragePublicFacade() {
    val averages = listOf(
        sequenceOf(1.toByte(), 3.toByte()).average(),
        sequenceOf(2.toShort(), 6.toShort()).average(),
        sequenceOf(Int.MAX_VALUE, Int.MAX_VALUE).average(),
        sequenceOf(2L, 8L).average(),
        sequenceOf(1.5f, 2.5f).average(),
        sequenceOf(1.25, 2.75).average()
    )
    check(averages == listOf(2.0, 4.0, 2147483647.0, 5.0, 2.0, 2.0))
    println(averages)
    val empty = listOf(
        emptySequence<Byte>().average(), emptySequence<Short>().average(),
        emptySequence<Int>().average(), emptySequence<Long>().average(),
        emptySequence<Float>().average(), emptySequence<Double>().average()
    )
    check(empty.all { it.isNaN() })
    println(empty)
    var reads = 0
    val lazyValues = sequenceOf(1, 2, 3).map { reads++; it }
    check(reads == 0)
    val mean = lazyValues.average()
    check(mean == 2.0 && reads == 3)
    println("$mean:$reads")
}

private fun caseNumericAggregateAccumulatorInitialization() {
    val bytes: Iterable<UByte> = listOf(255.toUByte(), 1.toUByte())
    val shorts: Iterable<UShort> = listOf(65535.toUShort(), 1.toUShort())
    val uints: Iterable<UInt> = listOf(UInt.MAX_VALUE, 1u)
    val ulongs: Iterable<ULong> = listOf(ULong.MAX_VALUE, 1uL)
    println(bytes.sum())
    println(shorts.sum())
    println(uints.sum())
    println(ulongs.sum())
    println(emptyList<UByte>().sum())
    println(emptyList<UShort>().sum())
    println(emptyList<UInt>().sum())
    println(emptyList<ULong>().sum())
    println(1.0 / emptyList<Double>().sum())
    println(1.0 / listOf(-0.0).sum())
    println(1.0f / emptyList<Float>().sum())
    println(1.0f / listOf(-0.0f).sum())
    println(emptyList<Float>().average())
}

fun main() {
    println("[numeric_aggregate_accumulator_initialization]")
    caseNumericAggregateAccumulatorInitialization()
    println("[sequence_average_public_facade]")
    caseSequenceAveragePublicFacade()
    println("[PrecompiledMapSequenceJoin]")
    casePrecompiledMapSequenceJoin()
    println("[PrecompiledJoinToBuffer]")
    casePrecompiledJoinToBuffer()
    println("[grouping_aggregate_to_concrete_maps]")
    caseGroupingAggregateToConcreteMaps()
    println("[iterable_numeric_average]")
    caseIterableNumericAverage()
    println("[iterator_for_uses_cursor]")
    caseOwnIteratorForUsesCursor()
    println("[array_extrema]")
    caseArrayExtrema()
    println("[array_first_or_null_predicate_preserves_short_circuit_and_nullability]")
    resultsArrayFirstOrNullPredicatePreservesShortCircuitAndNullability.clear()
    caseArrayFirstOrNullPredicatePreservesShortCircuitAndNullability()
    check(resultsArrayFirstOrNullPredicatePreservesShortCircuitAndNullability == listOf(
        "null", "1", "hit", "2", "null",
        "3", "null", "0", "non-local", "none"
    ))
    println("[iterable_first_or_null_stops_at_first_match]")
    caseIterableFirstOrNullStopsAtFirstMatch()
    println("[iterable_signed_sum]")
    caseIterableSignedSum()
    println("[owned_m20_pairs_grouping_associations_and_zip]")
    caseOwnedM20PairsGroupingAssociationsAndZip()
    println("[owned_m20_lazy_sequences_and_terminals]")
    caseOwnedM20LazySequencesAndTerminals()
    println("[owned_m20_arrays_text_and_boxed_values]")
    caseOwnedM20ArraysTextAndBoxedValues()
    println("[owned_m20_sequence_evaluation_order_and_bounds]")
    caseOwnedM20SequenceEvaluationOrderAndBounds()
    println("[hash_map_factory_order_after_growth]")
    caseHashMapFactoryOrderAfterGrowth()
    println("[indexed_array_operators_preserve_resolved_get_set_and_evaluation_order]")
    outputIndexedArrayOperatorsPreserveResolvedGetSetAndEvaluationOrder.setLength(0)
    caseIndexedArrayOperatorsPreserveResolvedGetSetAndEvaluationOrder()
    check(outputIndexedArrayOperatorsPreserveResolvedGetSetAndEvaluationOrder.toString() == listOf(
        "GPVS.", "GPT.", "GPVS.", "GPT.", "#",
        "7", "U", "U"
    ).joinToString("\n", postfix = "\n"))
    println("[jdk_sort_profiles_preserve_generic_samand_exceptions]")
    outputJdkSortProfilesPreserveGenericSAMAndExceptions.setLength(0)
    caseJdkSortProfilesPreserveGenericSAMAndExceptions()
    check(outputJdkSortProfilesPreserveGenericSAMAndExceptions.toString() == listOf(
        "-2, 1, 4, 4", "b", "a", "c", "negative",
        "null"
    ).joinToString("\n", postfix = "\n"))
    println("[java_lang_constants_exceptions_and_arraycopy]")
    outputJavaLangConstantsExceptionsAndArraycopy.setLength(0)
    caseJavaLangConstantsExceptionsAndArraycopy()
    check(outputJavaLangConstantsExceptionsAndArraycopy.toString() == listOf(
        "3.141592653589793", "2.718281828459045", "1, 1, 2, 3", "b, c, c", "null",
        "bounds", "expected"
    ).joinToString("\n", postfix = "\n"))
    println("[map_filter_preserves_iteration_order_and_the_input_map]")
    outputMapFilterPreservesIterationOrderAndTheInputMap.setLength(0)
    caseMapFilterPreservesIterationOrderAndTheInputMap()
    check(outputMapFilterPreservesIterationOrderAndTheInputMap.toString() == listOf(
        "one, three", "true", "one, two, three"
    ).joinToString("\n", postfix = "\n"))
    println("[own_stdlib_until_and_range_all]")
    outputOwnStdlibUntilAndRangeAll.setLength(0)
    caseOwnStdlibUntilAndRangeAll()
    check(outputOwnStdlibUntilAndRangeAll.toString() == listOf(
        "6", "2", "4", "true", "true",
        "false", "3", "true", "3", "true",
        "2"
    ).joinToString("\n", postfix = "\n"))
    println("[int_array_slice_array_boundaries]")
    caseIntArraySliceArrayBoundaries()
    println("[array_with_index]")
    caseArrayWithIndex()
    println("[owned_primitive_and_reference_arrays_execute]")
    caseOwnedPrimitiveAndReferenceArraysExecute()
    println("[owned_collections_and_iteration_execute]")
    caseOwnedCollectionsAndIterationExecute()
    println("[owned_collection_higher_order_operations_and_array_initializers]")
    caseOwnedCollectionHigherOrderOperationsAndArrayInitializers()
    println("[owned_m21_builders_yield_all_and_lazy_iteration]")
    caseOwnedM21BuildersYieldAllAndLazyIteration()
    println("[owned_m21_control_flow_finally_and_failure]")
    caseOwnedM21ControlFlowFinallyAndFailure()
    println("[owned_m21_capture_generic_helpers_and_receiver_functions]")
    caseOwnedM21CaptureGenericHelpersAndReceiverFunctions()
    println("[owned_m21_restricted_receiver_types_and_function_values]")
    caseOwnedM21RestrictedReceiverTypesAndFunctionValues()
    println("[shared_iterator_abi]")
    caseSharedIteratorAbi()
    println("[iterable_filter_not_owned_stdlib]")
    caseIterableFilterNotOwnedStdlib()
}
