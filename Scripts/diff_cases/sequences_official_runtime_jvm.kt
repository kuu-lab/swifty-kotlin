// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the JVM official-runtime producer contract of runM11.
// DIFF_JVM_RUNTIME_PARITY: official-class

import kotlin.sequences.*
import kotlin.sequences.sequence
import kotlin.sequences.iterator
import kotlin.sequences.sequence as seq
import kotlin.sequences.iterator as iter
import kotlin.sequences.flatMapIndexed
import kotlin.sequences.flatMapIndexed as indexedExpand

private val officialSequenceResults = mutableListOf<String>()

private fun <T> observeSequenceOfficial(actual: T) {
    val text = actual.toString()
    officialSequenceResults.add(text)
    println(text)
}

fun grow(b: StringBuilder, c: Char) { if (c == 'a') b.append('c') }
private fun caseM19MutableSequencesAndHigherOrderVariants() {
    var reduction = StringBuilder("ab")
    observeSequenceOfficial(reduction.reduce { a, c -> if (c == 'b') reduction.append('c'); c })
    reduction = StringBuilder("ab"); observeSequenceOfficial(reduction.reduceIndexedOrNull { i, a, c -> if (c == 'b') reduction.append('c'); c })
    var b = StringBuilder("ab"); observeSequenceOfficial(b.map { grow(b, it); it })
    b = StringBuilder("ab"); observeSequenceOfficial(b.filter { grow(b, it); true })
    b = StringBuilder("ab"); observeSequenceOfficial(b.filterNot { grow(b, it); false })
    b = StringBuilder("ab"); observeSequenceOfficial(b.filterIndexed { i, c -> grow(b, c); i >= 0 })
    b = StringBuilder("ab"); observeSequenceOfficial(b.fold("") { n, c -> grow(b, c); n + c })
    b = StringBuilder("ab"); observeSequenceOfficial(b.windowed(1) { if (it[0] == 'a') b.append('c'); it.toString() })
    b = StringBuilder("ab"); val same = b.onEach { grow(b, it) }; observeSequenceOfficial(same === b); observeSequenceOfficial(same)
    val cs: CharSequence = StringBuilder("abcd")
    observeSequenceOfficial(cs.filter { it != 'b' }); observeSequenceOfficial(cs.filter { true }.javaClass.name)
    observeSequenceOfficial(cs.takeLastWhile { it != 'b' }); observeSequenceOfficial(cs.dropLastWhile { it != 'b' })
    observeSequenceOfficial(cs.indexOfFirst { it == 'b' }); observeSequenceOfficial(cs.indexOfLast { it == 'b' })
    observeSequenceOfficial(cs.first { it == 'b' }); observeSequenceOfficial(cs.lastOrNull { it == 'z' }); observeSequenceOfficial(cs.findLast { it < 'c' })
    observeSequenceOfficial(cs.single { it == 'c' }); observeSequenceOfficial(cs.singleOrNull { it < 'c' })
    observeSequenceOfficial("abc".mapNotNull { if (it == 'b') null else it.code })
    observeSequenceOfficial("abc".mapIndexedNotNull { i, c -> if (i == 1) null else c.code + i })
    observeSequenceOfficial("ab".flatMap { listOf(it, it) }); observeSequenceOfficial("ab".flatMapIndexed { i, c -> listOf(i + c.code) })
    observeSequenceOfficial("abc".foldIndexed(0) { i, n, c -> n + i + c.code })
    observeSequenceOfficial("abc".foldRightIndexed("") { i, c, n -> n + i + c })
    observeSequenceOfficial("abc".reduce { a, b -> if (a > b) a else b }); observeSequenceOfficial("abc".reduceRight { a, b -> a })
    observeSequenceOfficial("".reduceOrNull { a, b -> a }); observeSequenceOfficial("abc".reduceIndexed { i, a, b -> if (i == 2) b else a })
    observeSequenceOfficial("abc".reduceRightIndexed { i, a, b -> if (i == 0) a else b })
    observeSequenceOfficial("abca".toSet()); observeSequenceOfficial("A😀".map { it.code }); observeSequenceOfficial("ab".toList())
    observeSequenceOfficial("abc".all { it < 'd' }); observeSequenceOfficial("abc".none { it == 'z' }); observeSequenceOfficial("".none()); observeSequenceOfficial("ab".count())
    observeSequenceOfficial("abcde".windowed(size = 3, partialWindows = true, step = 2) { it.length })
    observeSequenceOfficial("abcde".chunked(2) { it.length })
    try { "".reduce { a, b -> a } } catch (e: UnsupportedOperationException) { observeSequenceOfficial("empty") }
    try { "".first { true } } catch (e: NoSuchElementException) { observeSequenceOfficial("missing") }
    try { "ab".single { true } } catch (e: IllegalArgumentException) { observeSequenceOfficial("many") }
}

private fun caseM20LazySequencesAndTerminals() {
    var calls = 0
    val s = generateSequence(1) { if (it < 5) it + 1 else null }.map { calls++; it * 2 }.filter { it > 2 }.onEach { observeSequenceOfficial("seen$it") }
    observeSequenceOfficial(calls); observeSequenceOfficial(s.drop(1).take(2).joinToString()); observeSequenceOfficial(calls)
    observeSequenceOfficial(s.take(0).toList()); observeSequenceOfficial(calls)
    observeSequenceOfficial(sequenceOf(3, 1, 3, 2).distinct().sorted().toList())
    observeSequenceOfficial(sequenceOf("a", "bb", "c").groupBy { it.length })
    observeSequenceOfficial(sequenceOf(1, 2, 3).associate { it to "v$it" })
    observeSequenceOfficial(sequenceOf(1, 2, 3).partition { it > 1 })
    observeSequenceOfficial(sequenceOf(1, 2, 3).zipWithNext { a, b -> a + b }.toList())
    observeSequenceOfficial(sequenceOf(1, 2).flatMap { sequenceOf(it, it) }.toList())
    observeSequenceOfficial(sequenceOf(1, 2, 3).mapIndexed { i, n -> i + n }.toList())
    observeSequenceOfficial(sequenceOf(1, 2, 3).mapNotNull { if (it == 2) null else it }.toList())
    observeSequenceOfficial(sequenceOf<Int?>(null, 1, null).filterNotNull().toList())
    observeSequenceOfficial(sequenceOf(1, 2, 3).takeWhile { it < 3 }.toList())
    observeSequenceOfficial(sequenceOf(1, 2, 3).dropWhile { it < 2 }.toList())
    observeSequenceOfficial(sequenceOf(1, 2, 3).fold(0) { a, b -> a + b })
    observeSequenceOfficial(sequenceOf(1, 2, 3).any { it == 2 }); observeSequenceOfficial(sequenceOf(1, 2).all { it > 0 })
    observeSequenceOfficial(sequenceOf(1, 2, 3).first { it > 1 }); observeSequenceOfficial(emptySequence<Int>().firstOrNull())
    observeSequenceOfficial(sequenceOf(1, 2, 3).chunked(2).toList()); observeSequenceOfficial(sequenceOf(1, 2, 3).windowed(2, partialWindows = true).toList())
    var n = 0; val once = generateSequence { if (n < 2) ++n else null }; observeSequenceOfficial(once.toList())
    try { once.toList() } catch (e: IllegalStateException) { observeSequenceOfficial("once") }
    val iterator = listOf(4, 5).iterator(); val single = iterator.asSequence(); observeSequenceOfficial(single.toList())
    try { single.toList() } catch (e: IllegalStateException) { observeSequenceOfficial("iterator") }
    try { sequenceOf(1).take(-1) } catch (e: IllegalArgumentException) { observeSequenceOfficial("take") }
    observeSequenceOfficial(sequenceOf(1, 2, 1).distinctBy { it % 2 }.toList())
}

class Key(val n: Int) { override fun hashCode(): Int { observeSequenceOfficial("hash$n"); return n } }
fun second(): Pair<Key, Int> { observeSequenceOfficial("second"); return Key(2) to 2 }
fun element(): Int { observeSequenceOfficial("left"); return 1 }
fun container(): Sequence<Int> { observeSequenceOfficial("right"); return sequenceOf(1, 2) }
fun argument(n: Int): String { observeSequenceOfficial("arg$n"); return "[$n]" }
private fun caseM20SequenceEvaluationOrderAndBounds() {
    observeSequenceOfficial(element() in container()); observeSequenceOfficial(3 !in sequenceOf(1, 2)); observeSequenceOfficial(1 in listOf(1, 2))
    observeSequenceOfficial(1.to(that = 2))
    observeSequenceOfficial(setOf("a", "b", "a")); observeSequenceOfficial(mapOf(pair = "a" to 1)); observeSequenceOfficial(listOf(element = 1)); observeSequenceOfficial(setOf(element = 2)); observeSequenceOfficial(sequenceOf(element = 3).toList())
    val pairs = arrayOf("a" to 1, "b" to 2); observeSequenceOfficial(mapOf(*pairs)); observeSequenceOfficial(mutableMapOf(pairs = pairs))
    observeSequenceOfficial(mapOf(Key(9) to 9).size); observeSequenceOfficial(setOf(Key(8)).size)
    val first = Key(1) to 1; observeSequenceOfficial(mapOf(first, second()).size)
    var read = 0; observeSequenceOfficial(sequenceOf(1, 2, 3).onEach { read++ }.asIterable().zip(arrayOf(9))); observeSequenceOfficial(read)
    observeSequenceOfficial(sequenceOf("NaN".toDouble(), 1.0).minOrNull()); observeSequenceOfficial(sequenceOf("NaN".toFloat(), 1.0f).minOrNull())
    observeSequenceOfficial(sequenceOf("NaN".toDouble(), 1.0).maxOrNull()); observeSequenceOfficial(sequenceOf("NaN".toFloat(), 1.0f).maxOrNull())
    var consumed = 0; var transformed = 0
    val seq = sequenceOf(1, 2, 3).onEach { consumed++ }
    observeSequenceOfficial(seq.joinToString(limit = 1) { transformed++; "v$it" }); observeSequenceOfficial("$consumed/$transformed")
    consumed = 0; transformed = 0
    observeSequenceOfficial(seq.joinToString(limit = 0) { transformed++; "v$it" }); observeSequenceOfficial("$consumed/$transformed")
    observeSequenceOfficial(sequenceOf(1, 2).joinToString(postfix = argument(1), prefix = argument(2), separator = argument(3)))
    var left = 0; var right = 0
    val xs = sequenceOf(1, 2, 3).map { left++; it }.asIterable()
    val ys = sequenceOf(4).map { right++; it }.asIterable()
    observeSequenceOfficial(xs.zip(ys)); observeSequenceOfficial("$left/$right")
    val values = mutableListOf(1, 2); val view = values.asSequence(); values.add(3); observeSequenceOfficial(view.toList())
    val empty = emptySequence<Int>(); observeSequenceOfficial(empty.toList()); observeSequenceOfficial(sequenceOf<Int>().toList())
    observeSequenceOfficial(sequenceOf(3, 1, 2).sortedDescending().toList())
    observeSequenceOfficial(sequenceOf("bbb", "a", "cc").sortedBy { it.length }.toList())
    observeSequenceOfficial(sequenceOf("bbb", "a", "cc").sortedByDescending { it.length }.toList())
    observeSequenceOfficial(sequenceOf(1, 2).flatMap { listOf(it, it) }.toList())
    observeSequenceOfficial(sequenceOf(listOf(1, 2), listOf(3)).flatten().toList())
    observeSequenceOfficial(sequenceOf(sequenceOf(1), sequenceOf(2)).flatten().toList())
    observeSequenceOfficial(sequenceOf(1, 2, 3).filterIndexed { i, n -> i % 2 == 0 }.toList())
    observeSequenceOfficial(sequenceOf(1, 2, 3).mapIndexedNotNull { i, n -> if (i == 1) null else n }.toList())
    observeSequenceOfficial(sequenceOf(3, 1, 2).minOrNull()); observeSequenceOfficial(sequenceOf(3, 1, 2).maxOrNull())
    observeSequenceOfficial(sequenceOf(1, 2, 3).last()); observeSequenceOfficial(empty.lastOrNull()); observeSequenceOfficial(sequenceOf(1).single())
    observeSequenceOfficial(sequenceOf(1, 2).singleOrNull()); observeSequenceOfficial(sequenceOf(1, 2).elementAt(1)); observeSequenceOfficial(empty.elementAtOrNull(0))
    observeSequenceOfficial(sequenceOf("a" to 1, "a" to 2).toMap())
    observeSequenceOfficial(sequenceOf(1, 2, 1).toMutableSet()); observeSequenceOfficial(sequenceOf(1, 2).count())
    try { empty.first() } catch (e: NoSuchElementException) { observeSequenceOfficial("empty") }
    try { sequenceOf(1, 2).single() } catch (e: IllegalArgumentException) { observeSequenceOfficial("many") }
    try { sequenceOf(1).drop(-1) } catch (e: IllegalArgumentException) { observeSequenceOfficial("drop") }
    try { sequenceOf(1).windowed(0) } catch (e: IllegalArgumentException) { observeSequenceOfficial("window") }
    var seed = 0; val generator = generateSequence({ seed++; 1 }) { if (it < 2) it + 1 else null }
    observeSequenceOfficial(seed); observeSequenceOfficial(generator.toList()); observeSequenceOfficial(generator.toList()); observeSequenceOfficial(seed)
}

private fun caseM21BuildersYieldAllAndLazyIteration() {
    val values = sequence { observeSequenceOfficial("start"); yield(1); observeSequenceOfficial("next"); yieldAll(listOf(2, 3)); yieldAll(sequenceOf(4)); yieldAll(listOf(5).iterator()); observeSequenceOfficial("done") }
    observeSequenceOfficial("created")
    val it = values.iterator(); observeSequenceOfficial("iterator"); observeSequenceOfficial(it.hasNext()); observeSequenceOfficial(it.hasNext()); observeSequenceOfficial(it.next()); observeSequenceOfficial(it.next()); observeSequenceOfficial(values.toList()); observeSequenceOfficial(it.asSequence().toList())
    val empty = sequence<Int> { yieldAll(emptyList<Int>()); yieldAll(emptySequence<Int>()); yieldAll(emptyList<Int>().iterator()); observeSequenceOfficial("empty"); yield(9) }
    observeSequenceOfficial(empty.toList())
    val direct = iterator { yield("a"); yieldAll(sequenceOf("b", "c")) }
    observeSequenceOfficial(direct.next()); observeSequenceOfficial(direct.asSequence().joinToString()); observeSequenceOfficial(direct.hasNext())
    try { direct.next() } catch (e: NoSuchElementException) { observeSequenceOfficial("end") }
    observeSequenceOfficial(sequence<Int> {}.toList())
    observeSequenceOfficial(sequence<Int?>(block = { yield(null); yield(1); yieldAll(listOf(null, 2)) }).toList())
}

fun <I : Iterator<Int>> drain(it: I): Int { var sum = 0; for (n in it) sum += n; return sum }
private fun caseM21ForLoopOverIteratorUsesItAsCursor() {
    val values = iterator<Int> { yield(1); yield(2) }
    for (value in values) observeSequenceOfficial(value)
    var total = 0
    for (n in listOf(1, 2, 3).iterator()) total += n
    observeSequenceOfficial(total)
    for (n in mutableListOf(4, 5).iterator()) observeSequenceOfficial(n + 10)
    val halted = iterator<String> { yield("x"); yield("y"); yield("z") }
    for (s in halted) { if (s == "y") break; observeSequenceOfficial(s) }
    observeSequenceOfficial(drain(listOf(8, 9).iterator()))
    val exhausted = listOf(3).iterator()
    for (n in exhausted) observeSequenceOfficial(n)
    observeSequenceOfficial(exhausted.hasNext())
    for (n in sequenceOf(10, 11)) observeSequenceOfficial(n)
}

private fun caseM21ControlFlowFinallyAndFailure() {
    var finished = 0
    val values = sequence { try { yield(1); yield(2) } finally { finished++; observeSequenceOfficial("finally") } }
    observeSequenceOfficial(values.first()); observeSequenceOfficial(finished)
    val it = values.iterator(); observeSequenceOfficial(it.next()); observeSequenceOfficial(it.next()); observeSequenceOfficial(finished); observeSequenceOfficial(it.hasNext()); observeSequenceOfficial(finished)
    val broken = iterator<Int> { try { yield(3); throw IllegalArgumentException("boom") } finally { observeSequenceOfficial("failure-finally") } }
    observeSequenceOfficial(broken.next())
    try { broken.hasNext() } catch (e: IllegalArgumentException) { observeSequenceOfficial(e.message) }
    try { broken.hasNext() } catch (e: IllegalStateException) { observeSequenceOfficial(e.message) }
    val caught = sequence {
        try { yield(4); throw IllegalStateException("caught") }
        catch (e: IllegalStateException) { observeSequenceOfficial(e.message); yield(5) }
        finally { observeSequenceOfficial("caught-finally") }
        for (n in 1..4) { if (n == 2) continue; if (n == 4) break; yield(n) }
        return@sequence
    }
    observeSequenceOfficial(caught.toList())
    var outerFinally = false
    val delegated = sequence<Int> { try { yieldAll(sequence<Int> { yield(8); throw IllegalStateException("delegate") }) } finally { outerFinally = true } }.iterator()
    observeSequenceOfficial(delegated.next()); try { delegated.hasNext() } catch (e: IllegalStateException) { observeSequenceOfficial(e.message) }; observeSequenceOfficial(outerFinally)
    observeSequenceOfficial(sequence<Int> { try { yield(6); return@sequence } finally { yield(7) } }.toList())
    var calls = 0
    val endless = sequence { var n = 0; while (true) { calls++; yield(n++) } }
    observeSequenceOfficial(endless.take(3).toList()); observeSequenceOfficial(calls)
}

private val freshSequencePlusOverloadsCallKotlinRuntimeRows = mutableListOf<String>()
private fun <T> observeFreshSequencePlusOverloadsCallKotlinRuntime(value: T) {
    val text = value.toString()
    freshSequencePlusOverloadsCallKotlinRuntimeRows.add(text)
    println(text)
}

private fun caseSequencePlusOverloadsCallKotlinRuntime() {
    val first = sequenceOf(1, 2)
    val second = sequenceOf(3)
    observeFreshSequencePlusOverloadsCallKotlinRuntime((first + second).toList())
    observeFreshSequencePlusOverloadsCallKotlinRuntime(first.plus(second).toList())
    observeFreshSequencePlusOverloadsCallKotlinRuntime((first + listOf(4)).toList())
    observeFreshSequencePlusOverloadsCallKotlinRuntime((first + arrayOf(5)).toList())
    observeFreshSequencePlusOverloadsCallKotlinRuntime((first + 6).toList())
}

suspend fun <T> SequenceScope<T>.twice(value: T) { yield(value); this.yield(value) }
inline fun action(block: () -> Unit) { block() }
class Owner(val n: Int) {
    suspend fun SequenceScope<Int>.member() { twice(n); yield(n + 1) }
    fun values(): Sequence<Int> = sequence { member(); this.yield(this@Owner.n + 2) }
}
inline fun <reified T> selected(values: List<Any>): Sequence<T> = sequence { for (item in values) { if (item is T) yield(item) } }
private fun caseM21CaptureGenericHelpersAndReceiverFunctions() {
    observeSequenceOfficial(Owner(3).values().toList())
    val f: suspend SequenceScope<Int>.() -> Unit = { yield(7) }
    observeSequenceOfficial(sequence(block = f).toList()); observeSequenceOfficial(iterator(block = f).asSequence().toList())
    observeSequenceOfficial(sequence<Int> { f(); f(this); this.f() }.toList())
    var total = 10
    val shared = sequence { var local = 0; action { yield(total) }; listOf(1, 2).forEach { local += it; total++; yield(local + total) } }
    observeSequenceOfficial(shared.toList()); observeSequenceOfficial(shared.toList()); observeSequenceOfficial(total)
    val left = shared.iterator(); val right = shared.iterator(); observeSequenceOfficial(left.next()); observeSequenceOfficial(right.next()); observeSequenceOfficial(left.next()); observeSequenceOfficial(right.next())
    observeSequenceOfficial(selected<String>(listOf<Any>(1, "x", 2, "y")).toList())
    observeSequenceOfficial(sequence<Long> { yield(4294967296L); yieldAll(listOf(9L)) }.toList())
    observeSequenceOfficial(sequence<UInt> { yield(UInt.MAX_VALUE); yield(0u) }.toList())
    observeSequenceOfficial(sequence<Char> { yield('界'); yieldAll("ab".asSequence()) }.joinToString())
}

suspend fun <S: SequenceScope<Int>> S.genericYield() { yield(10) }
suspend fun forward(f: suspend SequenceScope<Int>.() -> Unit, scope: SequenceScope<Int>) { f(scope) }
suspend fun SequenceScope<Int>?.nullableSmart() { if (this != null) yield(2) }
@JvmInline value class Id(val value: Int)
private fun caseM21RestrictedReceiverTypesAndFunctionValues() {
    val f: suspend SequenceScope<Int>.() -> Unit = { yield(7) }
    val delegated: suspend SequenceScope<Int>.() -> Unit = { val alias = this; f(alias); this.f() }
    observeSequenceOfficial(sequence(block = delegated).toList())
    observeSequenceOfficial(sequence<Int> { nullableSmart(); genericYield() }.toList())
    val values = sequence { yieldAll(listOf(1, 2)); yieldAll(sequenceOf(3)) }; observeSequenceOfficial(values.toList())
    observeSequenceOfficial(iterator { yieldAll(listOf("x", "y")) }.asSequence().toList())
    observeSequenceOfficial(seq { yieldAll(listOf(5, 6)) }.toList()); observeSequenceOfficial(iter { yieldAll(listOf(7, 8)) }.asSequence().toList())
    observeSequenceOfficial(kotlin.sequences.sequence { yieldAll(listOf(9)) }.toList()); observeSequenceOfficial(kotlin.sequences.iterator { yieldAll(listOf(10)) }.asSequence().toList())
    observeSequenceOfficial(sequence<Int> { buildString { yield(11); append("x") }; yield(12) }.toList())
    observeSequenceOfficial(iter<Int> { yield(13); return@iter }.asSequence().toList())
    observeSequenceOfficial(sequence<Id> { yield(Id(1)); yieldAll(listOf(Id(2))) }.map { it.value }.toList())
    observeSequenceOfficial(sequence { yield(intArrayOf(3)); yieldAll(listOf(intArrayOf(4))) }.map { it[0] }.toList())
}

private fun caseSequenceFlatMapIndexedOverloads() {
    val trace = mutableListOf<String>()
    val input = sequenceOf(1, 2)
    val fromSequence = input.indexedExpand(transform = { i, value ->
        trace.add("sequence:$i")
        sequenceOf(value, value + i)
    })
    val fromIterable = input.flatMapIndexed(transform = { i, value ->
        trace.add("iterable:$i")
        listOf(value, value - i)
    })
    println(trace)
    println(fromSequence.toList())
    println(fromIterable.toList())
    println(trace)
    val typed: (Int, Int) -> Iterable<Int> = { i, value -> listOf(i + value) }
    println(input.indexedExpand(typed).toList())
    val absent: Sequence<Int>? = null
    println(absent?.flatMapIndexed(typed)?.toList())

    val throwing = input.flatMapIndexed { i, value ->
        if (i == 1) throw IllegalStateException("indexed")
        sequenceOf(value)
    }
    try {
        println(throwing.toList())
    } catch (e: IllegalStateException) {
        println(e.message)
    }
}

fun main() {
    println("[m19MutableSequencesAndHigherOrderVariants]")
    officialSequenceResults.clear()
    caseM19MutableSequencesAndHigherOrderVariants()
    check(officialSequenceResults == listOf(
        "b", "b", "[a, b, c]", "ab", "abc", "abc",
        "abc", "[a, b]", "true", "abc", "acd", "java.lang.StringBuilder",
        "cd", "ab", "1", "1", "b", "null",
        "b", "c", "null", "[97, 99]", "[97, 101]", "[a, a, b, b]",
        "[97, 99]", "297", "2c1b0a", "c", "a", "null",
        "c", "a", "[a, b, c]", "[65, 55357, 56832]", "[a, b]", "true",
        "true", "true", "2", "[3, 3, 1]", "[2, 2, 1]", "empty",
        "missing", "many"
    ))
    println("[m20LazySequencesAndTerminals]")
    officialSequenceResults.clear()
    caseM20LazySequencesAndTerminals()
    check(officialSequenceResults == listOf(
        "0", "seen4", "seen6", "seen8", "6, 8", "4",
        "[]", "4", "[1, 2, 3]", "{1=[a, c], 2=[bb]}", "{1=v1, 2=v2, 3=v3}", "([2, 3], [1])",
        "[3, 5]", "[1, 1, 2, 2]", "[1, 3, 5]", "[1, 3]", "[1]", "[1, 2]",
        "[2, 3]", "6", "true", "true", "2", "null",
        "[[1, 2], [3]]", "[[1, 2], [2, 3], [3]]", "[1, 2]", "once", "[4, 5]", "iterator",
        "take", "[1, 2]"
    ))
    println("[m20SequenceEvaluationOrderAndBounds]")
    officialSequenceResults.clear()
    caseM20SequenceEvaluationOrderAndBounds()
    check(officialSequenceResults == listOf(
        "right", "left", "true", "true", "true", "(1, 2)",
        "[a, b]", "{a=1}", "[1]", "[2]", "[3]", "{a=1, b=2}",
        "{a=1, b=2}", "1", "1", "second", "hash1", "hash2",
        "2", "[(1, 9)]", "2", "NaN", "NaN", "NaN",
        "NaN", "v1, ...", "2/1", "...", "1/0", "arg1",
        "arg2", "arg3", "[2]1[3]2[1]", "[(1, 4)]", "1/1", "[1, 2, 3]",
        "[]", "[]", "[3, 2, 1]", "[a, cc, bbb]", "[bbb, cc, a]", "[1, 1, 2, 2]",
        "[1, 2, 3]", "[1, 2]", "[1, 3]", "[1, 3]", "1", "3",
        "3", "null", "1", "null", "2", "null",
        "{a=2}", "[1, 2]", "2", "empty", "many", "drop",
        "window", "0", "[1, 2]", "[1, 2]", "2"
    ))
    println("[m21BuildersYieldAllAndLazyIteration]")
    officialSequenceResults.clear()
    caseM21BuildersYieldAllAndLazyIteration()
    check(officialSequenceResults == listOf(
        "created", "iterator", "start", "true", "true", "1",
        "next", "2", "start", "next", "done", "[1, 2, 3, 4, 5]",
        "done", "[3, 4, 5]", "empty", "[9]", "a", "b, c",
        "false", "end", "[]", "[null, 1, null, 2]"
    ))
    println("[m21ForLoopOverIteratorUsesItAsCursor]")
    officialSequenceResults.clear()
    caseM21ForLoopOverIteratorUsesItAsCursor()
    check(officialSequenceResults == listOf(
        "1", "2", "6", "14", "15", "x",
        "17", "3", "false", "10", "11"
    ))
    println("[m21ControlFlowFinallyAndFailure]")
    officialSequenceResults.clear()
    caseM21ControlFlowFinallyAndFailure()
    check(officialSequenceResults == listOf(
        "1", "0", "1", "2", "0", "finally",
        "false", "1", "3", "failure-finally", "boom", "Iterator has failed.",
        "caught", "caught-finally", "[4, 5, 1, 3]", "8", "delegate", "false",
        "[6, 7]", "[0, 1, 2]", "3"
    ))
    println("[sequencePlusOverloadsCallKotlinRuntime]")
    freshSequencePlusOverloadsCallKotlinRuntimeRows.clear()
    caseSequencePlusOverloadsCallKotlinRuntime()
    check(freshSequencePlusOverloadsCallKotlinRuntimeRows == listOf("[1, 2, 3]", "[1, 2, 3]", "[1, 2, 4]", "[1, 2, 5]", "[1, 2, 6]"))
    println("[m21CaptureGenericHelpersAndReceiverFunctions]")
    officialSequenceResults.clear()
    caseM21CaptureGenericHelpersAndReceiverFunctions()
    check(officialSequenceResults == listOf(
        "[3, 3, 4, 5]", "[7]", "[7]", "[7, 7, 7]", "[10, 12, 15]", "[12, 14, 17]", "14", "14", "14", "16", "17", "[x, y]", "[4294967296, 9]", "[4294967295, 0]", "界, a, b"
    ))
    println("[m21RestrictedReceiverTypesAndFunctionValues]")
    officialSequenceResults.clear()
    caseM21RestrictedReceiverTypesAndFunctionValues()
    check(officialSequenceResults == listOf(
        "[7, 7]", "[2, 10]", "[1, 2, 3]", "[x, y]", "[5, 6]", "[7, 8]", "[9]", "[10]", "[11, 12]", "[13]", "[1, 2]", "[3, 4]"
    ))
    println("[sequence_flat_map_indexed]")
    caseSequenceFlatMapIndexedOverloads()
}
