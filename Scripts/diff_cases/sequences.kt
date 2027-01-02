import kotlin.sequences.indexOf
import kotlin.sequences.indexOf as sequenceIndexOf
import kotlin.random.Random
import kotlin.sequences.count
import kotlin.sequences.lastIndexOf
import kotlin.sequences.lastIndexOf as sequenceLastIndexOf
import kotlin.sequences.flatMap
import kotlin.sequences.flatMap as expandSequence
import kotlin.sequences.flatMapIndexed
import kotlin.sequences.flatMapIndexed as expandSequenceIndexed

private fun case_stdlib_kotlin_collections_Sequence_n() {
    val source = sequenceOf("first" to 1, "second" to 2, "first" to 3)
    val fresh: Map<String, Int> = source.toMap()
    println(fresh)

    val destination = mutableMapOf("existing" to 0, "first" to -1)
    val returned: MutableMap<String, Int> = source.toMap(destination)
    println(returned === destination)
    println(destination)

    val nullable: Map<String?, Int?> = sequenceOf(
        Pair<String?, Int?>(null, null),
        Pair<String?, Int?>("x", 1),
        Pair<String?, Int?>(null, 2)
    ).toMap()
    println(nullable)

    val emptyDestination = mutableMapOf("keep" to 7)
    emptySequence<Pair<String, Int>>().toMap(emptyDestination)
    println(emptyDestination)
}


private fun caseSequenceToMapEmptyFactory() {
    for (values in listOf(
        emptyList<Pair<Int, String?>>(),
        listOf<Pair<Int, String?>>(1 to null),
        listOf<Pair<Int, String?>>(1 to "first", 1 to "last"),
        listOf<Pair<Int, String?>>(1 to null, 2 to "second", 1 to "last")
    )) {
        val trace = mutableListOf<String>()
        val source = object : Sequence<Pair<Int, String?>> {
            override fun iterator(): Iterator<Pair<Int, String?>> {
                trace.add("iterator")
                val cursor = values.iterator()
                return object : Iterator<Pair<Int, String?>> {
                    var index = 0
                    override fun hasNext(): Boolean {
                        trace.add("has:" + index)
                        return cursor.hasNext()
                    }

                    override fun next(): Pair<Int, String?> {
                        trace.add("next:" + index)
                        index++
                        return cursor.next()
                    }
                }
            }
        }
        val result = source.toMap()
        println(trace.joinToString())
        println(result.entries.map { Pair(it.key, it.value) })
        if (values.isEmpty()) {
            println(result === emptyMap<Int, String?>())
            try {
                (result as MutableMap<Int, String?>)[9] = "unexpected"
                println("mutated")
            } catch (e: ClassCastException) {
                println("ClassCastException")
            } catch (e: UnsupportedOperationException) {
                println("UnsupportedOperationException")
            }
            println(result)
        }
        println(values)
    }
    val trace = mutableListOf<String>()
    val broken = object : Sequence<Pair<Int, String?>> {
        override fun iterator(): Iterator<Pair<Int, String?>> {
            trace.add("iterator")
            throw IllegalStateException("source")
        }
    }
    try { println(broken.toMap()) }
    catch (e: IllegalStateException) { println(e.message) }
    println(trace.joinToString())
}

private fun caseInfiniteGenerateSequenceTake() {
    val naturals = generateSequence(1) { it + 1 }
    val first5 = naturals.take(5).toList()
    println(first5)
}

fun edgeGenerateSequenceUnboundedForwardedCallbacksSeeded(next: (Int) -> Int?): Sequence<Int> = generateSequence(0, next)
fun edgeGenerateSequenceUnboundedForwardedCallbacksNullable(next: () -> Int?): Sequence<Int> = generateSequence(next)

private fun caseGenerateSequenceUnboundedForwardedCallbacks() {
    println(generateSequence(0) { it + 1 }.take(150000).last())
    println(edgeGenerateSequenceUnboundedForwardedCallbacksSeeded { it + 1 }.take(150000).last())
    var next = 0
    println(edgeGenerateSequenceUnboundedForwardedCallbacksNullable {
        val value = next
        next += 1
        value
    }.take(150000).last())
    println(next)
}

private fun caseGenerateSequenceIteratorPullsLazily() {
    var seen = 0
    val tracked = generateSequence(1) { seen++; it + 1 }
    println(tracked.joinToString(", ", "", "", 3, "..."))
    println("seen=$seen")
}

private fun caseGenerateSequenceNullTermination() {
    val counted = generateSequence(1) { current ->
        if (current >= 4) null else current + 1
    }
    println(counted.toList())
}

private fun caseGenerateSequenceNoArgElementsBoxed() {
    val values: Sequence<Any> = generateSequence { 42 }
    for (v in values.take(2).toList()) {
        println("" + (v is Int) + " " + (v is Long) + " " + (v is Char))
    }
}

// Int alone also matches the backend's numeric fallback. Long and Char
// must be false for both the boxed seed and every boxed successor.
private fun caseGenerateSequenceSeededFiniteElementsBoxed() {
    val values: Sequence<Any> = generateSequence(1) { if (it < 3) it + 1 else null }
    for (v in values.toList()) {
        println("" + (v is Int) + " " + (v is Long) + " " + (v is Char))
    }
}

private fun caseGenerateSequenceSeededUnboundedElementsBoxed() {
    val naturals: Sequence<Any> = generateSequence(1) { it + 1 }
    for (v in naturals.take(3).toList()) {
        println("" + (v is Int) + " " + (v is Long) + " " + (v is Char))
    }
}

private fun caseGenerateSequenceNoArgCapturedState() {
    var n = 0
    val values: Sequence<Any> = generateSequence {
        n = n + 1
        if (n <= 3) n else null
    }
    println(values.toList())
}

private fun caseGenerateSequenceFilterIsInstance() {
    val values: Sequence<Any> = generateSequence(1) { if (it < 3) it + 1 else null } + sequenceOf("two")
    println(values.filterIsInstance<Int>().toList())
}

var edgeSequenceBuilderYieldAllLazyCounter = 0

private fun caseSequenceBuilderYieldAllLazy() {
    val inner = sequence { edgeSequenceBuilderYieldAllLazyCounter++; yield(10); edgeSequenceBuilderYieldAllLazyCounter++; yield(20); edgeSequenceBuilderYieldAllLazyCounter++; yield(30) }
    val outer = sequence { yieldAll(inner) }
    // consume only first element — inner should evaluate lazily
    val first = outer.take(1).toList()
    println(first)
    println(edgeSequenceBuilderYieldAllLazyCounter <= 1)
}

private fun caseSequenceBuilderYieldAndIterableYieldAll() {
    val seq = sequence {
        yield(1)
        yieldAll(listOf(2, 3, 4))
        yield(5)
    }
    println(seq.toList())
    val chars = sequence {
        yield('a')
        this.yield('b')
    }
    println(chars.toList())
}

private fun caseGenerateSequenceChar() {
    println(generateSequence('A') { null }.toList())
    println(generateSequence('A') { if (it == 'A') 'B' else null }.toList())
}

var edgeSequenceFlatMapLazyCounter = 0

private fun caseSequenceFlatMapLazy() {
    val result = sequenceOf(1, 2, 3)
        .flatMap { x -> edgeSequenceFlatMapLazyCounter++; sequenceOf(x, x * 10) }
        .take(2)
        .toList()
    println(result)
    // flatMap of first input (1) produces [1, 10]; take(2) gets them → edgeSequenceFlatMapLazyCounter == 1
    println(edgeSequenceFlatMapLazyCounter)

    val source = sequenceOf(1, 2)
    val trace = mutableListOf<String>()
    val iterable = source.expandSequence(transform = { value ->
        trace.add("iterable:$value")
        listOf(value, value + 10)
    })
    val indexed = source.expandSequenceIndexed(transform = { index, value ->
        trace.add("indexed:$index")
        sequenceOf(value + index)
    })
    println(trace)
    println(iterable.toList())
    println(indexed.toList())
    println(trace)
    try {
        println(source.flatMapIndexed { index, value ->
            if (index == 1) throw IllegalStateException("indexed")
            listOf(value)
        }.toList())
    } catch (failure: IllegalStateException) {
        println(failure.message)
    }
}

private fun caseGenerateSequenceDouble() {
    println(generateSequence(1.5) { if (it == 1.5) 2.5 else null }.toList())
}

private fun caseGenerateSequenceInt() {
    println(generateSequence(1) { if (it < 3) it + 1 else null }.toList())
}

private fun caseGenerateSequenceZero() {
    println(generateSequence(0) { null }.toList())
}

enum class SequenceSeedDirection { NORTH }

private fun caseGenerateSequenceEnum() {
    println(generateSequence(SequenceSeedDirection.NORTH) { null }.toList())
}

private fun caseGenerateSequenceNoArg() {
    println(generateSequence { null }.toList())
}

private class SharedSequenceViewProbe(private val values: MutableList<String?>) : Sequence<String?> {
    var acquisitions = 0
    var pulls = 0
    override fun iterator(): Iterator<String?> {
        acquisitions++
        val delegate = values.iterator()
        return object : Iterator<String?> {
            override fun hasNext(): Boolean = delegate.hasNext()
            override fun next(): String? { pulls++; return delegate.next() }
        }
    }
}

private fun sharedSequenceViewProbe() {
    val values = mutableListOf<String?>("a", null)
    val source = SharedSequenceViewProbe(values)
    val view = source.asIterable()
    println("${source.acquisitions}/${source.pulls}")
    values.add("b")
    println(view.toList())
    values.add("c")
    println(view.toList())
    println("${source.acquisitions}/${source.pulls}")
    val empty = emptySequence<String?>().asIterable().iterator()
    println(empty.hasNext())
    try { empty.next() } catch (_: NoSuchElementException) { println("exhausted") }
    val once = sequenceOf("one").constrainOnce().asIterable()
    println(once.toList())
    try { once.iterator() } catch (_: IllegalStateException) { println("second rejected") }
    val throwing = object : Sequence<Int> { override fun iterator(): Iterator<Int> = throw IllegalStateException("acquire") }
    val delayed = throwing.asIterable()
    println("created")
    try { delayed.iterator() } catch (e: IllegalStateException) { println(e.message) }
}

private fun caseSequenceAsIterableToList() {
    val iterable = sequenceOf(1, 2, 3).asIterable()
    println(iterable.toList())
    sharedSequenceViewProbe()
}

private fun caseSequenceBuilderPrimitives() {
    println(sequence { yield('X'); yield('Y') }.toList())
    println(sequence { yield(1.5); yield(2.5) }.toList())
}

interface Seq<out T> {
    operator fun iterator(): Iterator<T>
}

fun <T, R> Seq<T>.mapManual(transform: (T) -> R): Seq<R> {
    val source = this
    val t = transform
    return object : Seq<R> {
        override fun iterator(): Iterator<R> {
            val src = source
            val tr = t
            val it = src.iterator()
            return object : Iterator<R> {
                override fun hasNext(): Boolean = it.hasNext()
                override fun next(): R = tr(it.next())
            }
        }
    }
}

fun makeSeq(limit: Int): Seq<Int> = object : Seq<Int> {
    override fun iterator(): Iterator<Int> {
        val l = limit
        return object : Iterator<Int> {
            var count = 0
            override fun hasNext(): Boolean = count < l
            override fun next(): Int {
                val r = count
                count++
                return r
            }
        }
    }
}

private fun caseSequenceDistinct() {
    val result = sequenceOf(3, 1, 2, 1, 3, 4).distinct().toList()
    println(result)
}

private fun caseSequenceDistinctBy() {
    var selectorCalls = 0
    val result = sequenceOf(3, 1, 2, 5, 4, 7).distinctBy {
        selectorCalls++
        it % 2
    }
    println(selectorCalls)
    println(result.toList())
    println(selectorCalls)
    println(result.toList())
    println(selectorCalls)
}

private fun caseSequenceZip() {
    val result = sequenceOf(1, 2, 3, 4)
        .zip(sequenceOf("a", "b"))
        .toList()
    println(result)
}

private fun caseSequenceDrop() {
    val result = sequenceOf(1, 2, 3, 4, 5).drop(2).toList()
    println(result)
}

private fun caseSequenceElementAtOrElse() {
    println(sequenceOf(10, 20, 30).elementAtOrElse(4) { it * 10 })
    fun probe(index: Int) {
        val trace = mutableListOf<String>()
        val source = Sequence { trace.add("iterator"); listOf(4, 5).iterator() }
        val captured: Int
        val result = source.elementAtOrElse(index) {
            captured = it * 10
            trace.add("default:$captured")
            captured
        }
        println("$index:$result:$trace")
    }
    probe(-1)
    probe(0)
    probe(2)
    println(sequenceOf<Int?>(null, 1).elementAtOrElse(0) { error("Unexpected default") })
    val constrained = sequenceOf(1).constrainOnce()
    println(constrained.elementAtOrElse(-1) { 7 })
    println(constrained.elementAtOrElse(0) { error("Unexpected default") })
}

private fun caseSequenceDropWhile() {
    val result = sequenceOf(1, 2, 3, 1, 4).dropWhile { it < 3 }.toList()
    println(result)
}

private fun caseSequenceElementAtOrNull() {
    val values = sequenceOf(10, 20, 30)
    println(values.elementAtOrNull(1) ?: -1)
    println(values.elementAtOrNull(5) ?: -1)
}

private fun caseSequenceElementAt() {
    println(sequenceOf(10, 20, 30).elementAt(1))
}

private fun caseForInGenericObjectExpressionSequenceExecution() {
    val mapped = makeSeq(3).mapManual { it * 10 }
    for (i in mapped) {
        println(i)
    }
}

private class SequenceToMapProbeKey(val value: Int, val trace: MutableList<String>) {
    override fun hashCode(): Int {
        trace.add("key:$value")
        return value
    }
    override fun equals(other: Any?): Boolean = other is SequenceToMapProbeKey && value == other.value
}

private fun caseSequenceToMapOneShotRuntime() {
    var pairEvaluations = 0
    val destination = mutableMapOf<Int, Int>()
    sequenceOf(1, 2, 3).map {
        pairEvaluations += 1
        it to it
    }.toMap(destination)
    println(pairEvaluations)
    println(destination)

    val oneShot = listOf(1 to "one", 2 to "two").iterator().asSequence()
    println(oneShot.toMap())
    try {
        oneShot.toMap()
        println("unexpected")
    } catch (error: IllegalStateException) {
        println("one-shot")
    }

    val trace = mutableListOf<String>()
    val observed = mutableListOf<Boolean>()
    val values = sequenceOf(1, 2, 1).map {
        observed.add(if (it == 2) trace.contains("key:1") else trace.contains("key:2"))
        Pair(SequenceToMapProbeKey(it, trace), if (observed.size == 3) 9 else it)
    }
    val map = values.toMap()
    val visible = mutableListOf<Pair<Int, Int>>()
    for (entry in map.entries) visible.add(Pair(entry.key.value, entry.value))
    println(observed)
    println(visible)
}

private fun sequenceProbeSource(label: String, items: Int, trace: MutableList<String>): Sequence<Int> =
    object : Sequence<Int> {
        override fun iterator(): Iterator<Int> {
            trace.add("iterator:$label")
            return object : Iterator<Int> {
                var seen = 0
                override fun hasNext(): Boolean {
                    trace.add("hasNext:$label:$seen")
                    return seen < items
                }
                override fun next(): Int {
                    trace.add("next:$label:$seen")
                    if (seen >= items) throw NoSuchElementException()
                    return ++seen
                }
            }
        }
    }

private fun traceIfEmptyProbes(items: Int) {
    val trace = mutableListOf<String>()
    val it = sequenceProbeSource("source", items, trace).ifEmpty {
        trace.add("default")
        sequenceProbeSource("fallback", 2, trace)
    }.iterator()
    println(trace)
    println(it.hasNext())
    println(it.hasNext())
    println(it.next())
    println(it.next())
    println(it.hasNext())
    println(it.hasNext())
    println(trace)
}

private fun caseEmptySequenceTerminals() {
    val empty = emptySequence<Int>()

    println(empty.count())
    println(empty.toList())
    println(empty.firstOrNull())

    traceIfEmptyProbes(2)
    traceIfEmptyProbes(0)
}

private fun caseSequenceFirstRuntime() {
    val result = sequenceOf(4, 5, 6).first()
    println(result)
}

private fun caseSequenceFirstOnEmpty() {
    try {
        emptySequence<Int>().first()
        println("unexpected")
    } catch (e: NoSuchElementException) {
        println("no-element")
    }
}

private fun caseSequenceFirstOrNullRuntime() {
    val result = sequenceOf(4, 5, 6).firstOrNull()
    println(result)
}

private fun caseSequenceFirstOrNull() {
    val result = emptySequence<Int>().firstOrNull()
    println(result)
    val result2 = sequenceOf(1, 2, 3).firstOrNull { it > 10 }
    println(result2)
}

private fun caseAsSequenceFromList() {
    val list = listOf(10, 20, 30)
    val result = list.asSequence()
        .map { it + 1 }
        .toList()
    println(result)
}

private fun caseSequenceToMapExceptionRuntime() {
    var sourcePairEvaluations = 0
    try {
        sequenceOf(1, 2, 3).map {
            sourcePairEvaluations += 1
            if (it == 2) throw IllegalStateException("boom")
            it to it
        }.toMap()
        println("unexpected")
    } catch (error: IllegalStateException) {
        println("caught")
    }
    println(sourcePairEvaluations)

    var runtimePairEvaluations = 0
    try {
        listOf(1, 2, 3).asSequence().map {
            runtimePairEvaluations += 1
            if (it == 2) throw IllegalStateException("boom")
            it to it
        }.toMap()
        println("unexpected")
    } catch (error: IllegalStateException) {
        println("caught-runtime")
    }
    println(runtimePairEvaluations)
}

class CountingSeq : Sequence<Int> {
    var pulls = 0
    var marker = 41

    override fun iterator(): Iterator<Int> = object : Iterator<Int> {
        private var cur = 0
        override fun hasNext(): Boolean { pulls++; return cur < 5 }
        override fun next(): Int { cur++; return cur }
    }
}

private fun caseSequenceConversionsAfterSorting() {
    val sequence = sequenceOf(3, 1, 2)
    println(sequence.asSequence().toList())
    println(sequence.asIterable().toList())
    println(sequence.sortedDescending().asSequence().toList())
    println(sequence.sortedWith(Comparator { left, right -> left.compareTo(right) }).toList())
    println(sequenceOf("z", "aa", "b").sortedWith(
        comparator = Comparator { left, right -> right.length.compareTo(left.length) }
    ).toList())
    val descending: Comparator<Int> = Comparator { left, right -> right.compareTo(left) }
    println(sequence.sortedWith(descending).toList())
}

private class SequenceComparatorReplayItem(val key: Int, val name: String)

private fun caseSequenceComparatorSortReplay() {
    var reads = 0
    var comparisons = 0
    val values = mutableListOf(3, 1, 2)
    val ordered = values.asSequence().map {
        reads++
        it
    }.sortedWith(Comparator { a, b ->
        comparisons++
        a.compareTo(b)
    })
    println("create:$reads:$comparisons")
    val first = ordered.iterator()
    println("iterator:$reads:${comparisons > 0}")
    println("first:${first.next()}:$reads")
    val previous = comparisons
    values.add(0)
    val second = ordered.iterator()
    println("replay:$reads:${comparisons > previous}:${second.next()}")
    println("original:${first.next()}:${first.next()}:${first.hasNext()}")

    val items = sequenceOf(
        SequenceComparatorReplayItem(2, "a"), SequenceComparatorReplayItem(1, "b"),
        SequenceComparatorReplayItem(2, "c"), SequenceComparatorReplayItem(1, "d")
    )
    val comparator: Comparator<SequenceComparatorReplayItem> = Comparator { a, b -> a.key.compareTo(b.key) }
    val stable = items.sortedWith(comparator)
    println(stable.map { it.name }.toList())
    println(stable.map { it.name }.toList())
    println(emptySequence<Int>().sortedWith(Comparator { a, b -> a.compareTo(b) }).toList())

    var attempts = 0
    val failing = sequenceOf(2, 1).sortedWith(Comparator { a, b ->
        attempts++
        if (attempts == 1) throw IllegalStateException("first")
        a.compareTo(b)
    })
    println("attempts-at-create:$attempts")
    try {
        failing.iterator()
        println("unexpected")
    } catch (e: IllegalStateException) {
        println("caught:${e.message}")
    }
    println("retry:${failing.toList()}:${attempts > 1}")

    val once = sequenceOf(2, 1).constrainOnce().sortedWith(Comparator { a, b -> a.compareTo(b) })
    println(once.toList())
    try {
        once.iterator()
        println("unexpected-once")
    } catch (e: IllegalStateException) {
        println("once-rejected")
    }
}

private fun caseSequenceSelectorSortReplay() {
    var reads = 0
    var selects = 0
    val values = mutableListOf(3, 1, 2)
    val ordered = values.asSequence().map {
        reads++
        it
    }.sortedBy {
        selects++
        it
    }
    println("create:$reads:$selects")
    val first = ordered.iterator()
    println("iterator:$reads:${selects > 0}")
    println("first:${first.next()}:$reads")
    val previous = selects
    values.add(0)
    val second = ordered.iterator()
    println("replay:$reads:${selects > previous}:${second.next()}")
    println("original:${first.next()}:${first.next()}:${first.hasNext()}")
    var downReads = 0
    var downSelects = 0
    val down = sequenceOf(3, 1, 2).map {
        downReads++
        it
    }.sortedByDescending {
        downSelects++
        it
    }
    println("descending-create:$downReads:$downSelects")
    println("descending:${down.toList()}:$downReads:${downSelects > 0}")
    val prev = downSelects
    println("descending-replay:${down.toList()}:$downReads:${downSelects > prev}")
}

private class SequenceSelectorSortRow(val key: Int?, val name: String)

private fun sequenceSelectorSortKey(row: SequenceSelectorSortRow): Int? = row.key

private fun caseSequenceSelectorSortNullable() {
    val rows = sequenceOf(
        SequenceSelectorSortRow(2, "a"), SequenceSelectorSortRow(null, "b"),
        SequenceSelectorSortRow(1, "c"), SequenceSelectorSortRow(2, "d"),
        SequenceSelectorSortRow(null, "e")
    )
    println(rows.sortedBy { it.key }.map { it.name }.toList())
    println(rows.sortedByDescending { it.key }.map { it.name }.toList())
    val nullableSelector: (SequenceSelectorSortRow) -> Int? = { it.key }
    println(rows.sortedBy(selector = nullableSelector).map { it.name }.toList())
    println(rows.sortedByDescending(::sequenceSelectorSortKey).map { it.name }.toList())
    println(emptySequence<SequenceSelectorSortRow>().sortedBy { it.key }.toList().size)
    println(sequenceOf("a", "b", "c").sortedBy { null as Int? }.toList())
    println(sequenceOf("a", "b", "c").sortedByDescending { null as Int? }.toList())
}

private fun caseSequenceSelectorSortContract() {
    var attempts = 0
    val failing = sequenceOf(2, 1).sortedBy {
        attempts++
        if (attempts == 1) throw IllegalStateException("first")
        it
    }
    println("attempts-at-create:$attempts")
    try {
        failing.iterator()
        println("unexpected")
    } catch (e: IllegalStateException) {
        println("caught:${e.message}")
    }
    println("retry:${failing.toList()}:${attempts > 1}")
    val once = sequenceOf(2, 1).constrainOnce().sortedByDescending { it }
    println(once.toList())
    try {
        once.iterator()
        println("unexpected-once")
    } catch (e: IllegalStateException) {
        println("once-rejected")
    }
    val singleton = sequenceOf(7).sortedBy { error("selector should not run for singleton") as Int }
    println(singleton.toList())
}

private fun caseSequenceSelectorSortShadow() {
    fun Sequence<Int>.sortedBy(label: String): String = label
    fun Sequence<Int>.sortedByDescending(label: String): String = label
    println(sequenceOf(1).sortedBy(label = "user-ascending"))
    println(sequenceOf(1).sortedByDescending(label = "user-descending"))
}

private fun caseSequenceIdentityLazyIterator() {
    val iterable = sequenceOf(1, 2, 3).asIterable()
    println(iterable.toList())
    println(iterable.toList())
}

private fun caseSequenceAsIterableConsumer() {
    val destination = mutableListOf<Int>()
    println(destination.addAll(sequenceOf(4, 5).asIterable()))
    println(destination)
}

private fun caseConstrainOnce() {
    val seq = sequenceOf(1, 2, 3).constrainOnce()
    println(seq.asSequence().toList())
    try {
        seq.asSequence().toList()
        println("unexpected")
    } catch (e: IllegalStateException) {
        println("constrain-once-error")
    }

    val direct = sequenceOf(7).constrainOnce()
    println(direct.iterator().next())
    try {
        direct.iterator()
        println("unexpected second iterator")
    } catch (e: IllegalStateException) {
        println(e.message)
    }

    val trace = mutableListOf<String>()
    val throwing = object : Sequence<Int> {
        override fun iterator(): Iterator<Int> {
            trace.add("acquire")
            throw IllegalStateException("upstream acquisition")
        }
    }.constrainOnce()
    println(trace)
    repeat(2) {
        try {
            throwing.iterator()
            println("unexpected acquired")
        } catch (e: IllegalStateException) {
            println(e.message)
        }
    }
    println(trace)
}

var edgeSequenceAnyShortCircuitCounter = 0

private fun caseSequenceAnyShortCircuit() {
    val found = sequenceOf(1, 2, 3, 4, 5).any { edgeSequenceAnyShortCircuitCounter++; it == 2 }
    println(found)
    // any stops at element 2 → edgeSequenceAnyShortCircuitCounter should be <= 2
    println(edgeSequenceAnyShortCircuitCounter <= 2)
}

var edgeSequenceAllShortCircuitCounter = 0

private fun caseSequenceAllShortCircuit() {
    val allPositive = sequenceOf(1, -2, 3, 4, 5).all { edgeSequenceAllShortCircuitCounter++; it > 0 }
    println(allPositive)
    // all stops at element -2 → edgeSequenceAllShortCircuitCounter should be <= 2
    println(edgeSequenceAllShortCircuitCounter <= 2)
}

var edgeSequenceFindShortCircuitCounter = 0

private fun caseSequenceFindShortCircuit() {
    val found = sequenceOf(1, 2, 3, 4, 5).find { edgeSequenceFindShortCircuitCounter++; it == 3 }
    println(found)
    // find stops at element 3 → edgeSequenceFindShortCircuitCounter should be <= 3
    println(edgeSequenceFindShortCircuitCounter <= 3)
}

private fun caseSequenceFindLastRuntime() {
    val lastEven = sequenceOf(1, 2, 3, 4, 5).findLast { value -> value % 2 == 0 }
    println(lastEven)
    val trace = mutableListOf<String>()
    val source = object : Sequence<Int?> {
        override fun iterator(): Iterator<Int?> {
            trace.add("iterator")
            val values = listOf(1, null, 3)
            var index = 0
            return object : Iterator<Int?> {
                override fun hasNext(): Boolean {
                    trace.add("has:$index")
                    return index < values.size
                }
                override fun next(): Int? {
                    trace.add("next:$index")
                    return values[index++]
                }
            }
        }
    }
    println(source.find { trace.add("predicate:$it"); it == null })
    println(trace.joinToString(","))
    trace.clear()
    println(source.findLast { trace.add("predicate:$it"); it != 1 })
    println(trace.joinToString(","))
    println(sequenceFindNonLocalReturn(source))
    println(sequenceFindLastNonLocalReturn(source))
}

private fun sequenceFindNonLocalReturn(source: Sequence<Int?>): Int {
    source.find { if (it == null) return 42; false }
    return -1
}

private fun sequenceFindLastNonLocalReturn(source: Sequence<Int?>): Int {
    source.findLast { if (it == null) return 43; false }
    return -1
}

private fun caseObjectLiteralIteratorMutatesOuterReceiverProperties() {
    val s = CountingSeq()
    val it = s.iterator()
    println(it.hasNext())
    println(it.next())
    println(it.next())
    println("pulls=${s.pulls} marker=${s.marker}")
}

fun caseSequenceCaptureAndLaziness(): String {
    val visited = mutableListOf<Int>()
    var factor = 2
    val values = sequence {
        for (value in 1..4) {
            visited += value
            yield(value * factor)
        }
    }.filter { it > 3 }

    factor = 3
    val result = values.take(2).toList()
    return "${result.joinToString(",")}|${visited.joinToString(",")}"
}

fun caseSequenceShortCircuit(): String {
    val visited = mutableListOf<Int>()
    val first = sequenceOf(1, 2, 3, 4)
        .onEach { visited += it }
        .first { it == 3 }
    return "$first|${visited.joinToString(",")}"
}

private class SequenceLastIndexKey(val id: Int, val onCompare: ((Int) -> Unit)? = null) {
    override fun equals(other: Any?): Boolean {
        if (other !is SequenceLastIndexKey) return false
        val callback = onCompare ?: return false
        callback(other.id)
        return id == other.id
    }

    override fun hashCode(): Int = id
}

private fun caseMigratedSequenceLastIndexOfReturnsFinalMatchingIndexOrMinusOne() {
    val ints = sequenceOf(1, 2, 3, 2)
    println(ints.sequenceLastIndexOf(element = 2))
    println(ints.lastIndexOf(4))

    val words = sequenceOf("alpha", "beta", "alpha")
    println(words.lastIndexOf("alpha"))
    println(words.lastIndexOf("gamma"))

    val comparisons = mutableListOf<Int>()
    val keys = sequenceOf(SequenceLastIndexKey(3), SequenceLastIndexKey(5), SequenceLastIndexKey(4), SequenceLastIndexKey(3))
    println(keys.lastIndexOf(element = SequenceLastIndexKey(3) { comparisons.add(it) }))
    println(comparisons)
    println(sequenceOf<Int?>(null, 1, null).lastIndexOf(null))

    val throwing = sequenceOf(SequenceLastIndexKey(1), SequenceLastIndexKey(2)).map {
        if (it.id == 2) throw IllegalArgumentException("upstream")
        it
    }
    comparisons.clear()
    try {
        println(throwing.lastIndexOf(SequenceLastIndexKey(1) { comparisons.add(it) }))
    } catch (failure: IllegalArgumentException) {
        println(failure.message)
    }
    println(comparisons)
}

private fun caseMigratedSequenceLastOrNullReturnsLastElementOrNull() {
    val ints = sequenceOf(1, 2, 3)
    println(ints.lastOrNull() ?: -1)

    val emptyInts = emptySequence<Int>()
    println(emptyInts.lastOrNull() ?: -1)

    val words = sequenceOf("alpha", "beta")
    println(words.lastOrNull() ?: "missing")

    val emptyWords = emptySequence<String>()
    println(emptyWords.lastOrNull() ?: "missing")
}

private fun caseMigratedSequenceLastReturnsFinalElement() {
    println(sequenceOf(1, 2, 3).last())
    println(sequenceOf("a", "b", "c").last())
}

private fun caseSequenceFirstPredicate(): String {
    val values = generateSequence(0) { if (it < 4) it + 1 else null }
    val implicit: Int = values.first { it > 2 }
    val explicit: Int = values.first { value -> value > 2 }
    val missing: Int? = values.firstOrNull { it > 4 }
    return "$implicit|$explicit|$missing"
}

fun caseYieldAllLaziness(): String {
    val events = mutableListOf<String>()
    val inner = sequence {
        events += "inner:1"
        yield(1)
        events += "inner:2"
        yield(2)
        events += "inner:3"
        yield(3)
    }
    val outer = sequence {
        events += "outer:before"
        yieldAll(inner)
        events += "outer:after"
        yield(99)
    }
    val iterator = outer.iterator()
    val first = iterator.next()
    val second = iterator.next()
    return "$first,$second|${events.joinToString(",")}"
}

private fun caseEdgeSequencePartition() {
    val (evens, odds) = sequenceOf(1, 2, 3, 4, 5).partition { value -> value % 2 == 0 }
    val (emptyYes, emptyNo) = emptySequence<Int>().partition { value -> value > 0 }

    println(evens)
    println(odds)
    println(emptyYes.size)
    println(emptyNo.size)

    val events = mutableListOf<String>()
    val nullable = sequenceOf<Int?>(1, null, 2).map {
        events.add("read:$it")
        it
    }
    val (present, missing) = nullable.partition(predicate = {
        events.add("test:$it")
        it != null
    })
    println(present)
    println(missing)
    println(events)

    val laterFailure = sequenceOf(1, 2).map {
        if (it == 2) throw IllegalArgumentException("later iterator failure")
        it
    }
    try {
        println(laterFailure.partition { throw IllegalStateException("first predicate failure") })
    } catch (failure: IllegalStateException) {
        println(failure.message)
    } catch (failure: IllegalArgumentException) {
        println(failure.message)
    }
}

private fun caseEdgeSequenceNoneOverloads() {
    println(emptySequence<Int>().none())
    println(sequenceOf(1, 2, 3).none())
    println(sequenceOf(1, 3, 5).none { value -> value % 2 == 0 })
    println(sequenceOf(1, 2, 3).none { value -> value % 2 == 0 })
}

private fun caseEdgeSequencePlus() {
    val memberResult = sequenceOf(1, 2).plus(sequenceOf(3, 4)).toList()
    val operatorResult = (sequenceOf(5, 6) + sequenceOf(7, 8)).toList()

    println(memberResult)
    println(operatorResult)
}

private fun caseEdgeSequenceContains() {
    val values = sequenceOf(1, 2, 3)
    println(values.contains(2))
    println(values.contains(9))
}

private fun caseEdgeSequenceReduceOrNull() {
    val reduced = sequenceOf(1, 2, 3, 4).reduceOrNull { acc, value -> acc + value }
    val empty = emptySequence<Int>().reduceOrNull { acc, value -> acc + value }
    val single = sequenceOf(42).reduceOrNull { acc, value -> acc + value }

    println(reduced)
    println(empty)
    println(single)
}

private fun caseEdgeSequenceSumOfSelectorException() {
    var seenBeforeException = 0
    try {
        sequenceOf(1, 2, 3).sumOf {
            if (it == 3) throw IllegalStateException("selector stop")
            seenBeforeException = seenBeforeException * 10 + it
            it
        }
    } catch (_: IllegalStateException) {
        println("IllegalStateException")
        println(seenBeforeException)
    }

    val trace = mutableListOf<String>()
    val doubles: (Int) -> Double = { value ->
        trace.add("double:$value")
        value * 0.5
    }
    val values = sequenceOf(1, 2, 3).map { value ->
        trace.add("read:$value")
        value
    }
    println(values.sumOf(selector = doubles))
    println(trace)

    val integers: (Int) -> Int = { throw IllegalStateException("selector first") }
    try {
        val throwing = sequenceOf(1, 2).map { value ->
            if (value == 2) throw IllegalStateException("iterator later")
            value
        }
        println(throwing.sumOf(selector = integers))
    } catch (error: IllegalStateException) {
        println(error.message)
    }
}

private fun caseEdgeSequenceMinus() {
    println((sequenceOf(1, 2, 3, 2) - 2).toList())
    println(sequenceOf(1, 2, 3).minus(99).toList())

    var otherReads = 0
    var sourceReads = 0
    var exclude = 2
    val source = sequenceOf(1, 2, 3).map {
        sourceReads += 1
        it
    }
    val other = sequenceOf(0).map {
        otherReads += 1
        exclude
    }
    val retained = source.minus(elements = other)
    println("$sourceReads/$otherReads")
    println(retained.toList())
    println("$sourceReads/$otherReads")
    exclude = 3
    println(retained.toList())
    println("$sourceReads/$otherReads")
    val snapshotTrace = mutableListOf<String>()
    val snapshotSource = object : Sequence<Int> {
        override fun iterator(): Iterator<Int> {
            snapshotTrace.add("source.iterator")
            return listOf(1, 2, 3).iterator()
        }
    }
    val snapshotOther = object : Sequence<Int> {
        override fun iterator(): Iterator<Int> {
            snapshotTrace.add("rhs.iterator")
            return object : Iterator<Int> {
                private var available = true
                override fun hasNext(): Boolean {
                    snapshotTrace.add("rhs.hasNext:$available")
                    return available
                }
                override fun next(): Int {
                    snapshotTrace.add("rhs.next")
                    available = false
                    return 2
                }
            }
        }
    }
    val snapshotResult = snapshotSource.minus(elements = snapshotOther)
    println(snapshotTrace)
    val snapshotIterator = snapshotResult.iterator()
    println(snapshotTrace)
    println(snapshotIterator.next())
    snapshotTrace.clear()
    val emptyOther = object : Sequence<Int> {
        override fun iterator(): Iterator<Int> {
            snapshotTrace.add("empty.iterator")
            return emptyList<Int>().iterator()
        }
    }
    println(snapshotSource.minus(elements = emptyOther).iterator().next())
    println(snapshotTrace)
    snapshotTrace.clear()
    val failingOther = object : Sequence<Int> {
        override fun iterator(): Iterator<Int> {
            snapshotTrace.add("failing.iterator")
            return object : Iterator<Int> {
                override fun hasNext(): Boolean = true
                override fun next(): Int = error("rhs-stop")
            }
        }
    }
    try { snapshotSource.minus(elements = failingOther).iterator() }
    catch (e: IllegalStateException) { println(e.message) }
    println(snapshotTrace)

    val singlePass = sequenceOf(1, 2, 3).minus(sequenceOf(2).constrainOnce())
    println(singlePass.toList())
    try {
        println(singlePass.toList())
    } catch (_: IllegalStateException) {
        println("right-hand sequence already consumed")
    }

    val effectTrace = mutableListOf<String>()
    var removeValue = 2
    val effectful = object : Iterable<Int> {
        override fun iterator(): Iterator<Int> {
            effectTrace.add("iterable:$removeValue")
            return listOf(removeValue).iterator()
        }
    }
    val lazyRemoval = sequenceOf(1, 2, 3).minus(elements = effectful)
    println("created:$effectTrace")
    println(lazyRemoval.toList())
    removeValue = 3
    println(lazyRemoval.toList())
    println(effectTrace)

    val live = mutableListOf(2)
    val liveRemoval = sequenceOf(1, 2, 3).minus(elements = live)
    live[0] = 1
    println(liveRemoval.toList())
    val liveIterator = liveRemoval.iterator()
    live[0] = 2
    println(liveIterator.next())
    println(liveIterator.next())
    println(liveIterator.hasNext())

    val containsTrace = mutableListOf<String>()
    val custom = object : Collection<Int> {
        override val size: Int get() = 1
        override fun isEmpty(): Boolean = false
        override fun iterator(): Iterator<Int> {
            containsTrace.add("iterator")
            return listOf(99).iterator()
        }
        override fun contains(element: Int): Boolean {
            containsTrace.add("contains:$element")
            return element == 2
        }
        override fun containsAll(elements: Collection<Int>): Boolean = elements.all { contains(it) }
    }
    val customRemoval = sequenceOf(1, 2, 3).minus(elements = custom)
    println(containsTrace)
    println(customRemoval.toList())
    println(containsTrace)

    val emptyRhsSource = sequenceOf(1).constrainOnce()
    val emptyRhs = emptyRhsSource.minus(elements = emptyList<Int>())
    println(emptyRhs === emptyRhsSource)
    println(emptyRhs.toList())
    println(sequenceOf<Int?>(null, 1, null).minus(elements = listOf<Int?>(null)).toList())

    val equalityTrace = mutableListOf<String>()
    class AsymmetricValue(val label: String, val accepts: Boolean) {
        override fun equals(other: Any?): Boolean {
            if (other !is AsymmetricValue) return false
            equalityTrace.add("$label:${other.label}")
            return accepts
        }
        override fun hashCode(): Int = 0
    }
    val stored = AsymmetricValue("stored", false)
    val matching = AsymmetricValue("matching", true)
    val nonmatching = AsymmetricValue("nonmatching", false)
    val asymmetric = sequenceOf(matching, nonmatching).minus(elements = mutableListOf(stored))
    println(asymmetric.map { it.label }.toList())
    println(equalityTrace)
}

private class SequenceMinusEqualityValue(val key: Int, val label: String, val calls: MutableList<String>) {
    override fun equals(other: Any?): Boolean {
        if (other is SequenceMinusEqualityValue) {
            calls.add("$label:${other.label}")
            return key == other.key
        }
        return false
    }
    override fun hashCode(): Int = key
}

private fun caseSequenceMinusArrayLive() {
    var reads = 0
    val source = sequenceOf(1, 2, 3, 1).map {
        reads++
        it
    }
    val removal = arrayOf(1)
    val result = source.minus(elements = removal)
    println("create:$reads")
    println("first:${result.toList()}:$reads")
    removal[0] = 2
    println("replay:${result.toList()}:$reads")
    val iterator = result.iterator()
    removal[0] = 1
    println("live-first:${iterator.next()}:$reads")
    removal[0] = 3
    println("live-rest:${iterator.next()}:${iterator.hasNext()}:$reads")
    println((source - emptyArray<Int>()) === source)
    val single = sequenceOf(1).constrainOnce()
    println((single - emptyArray<Int>()) === single)
    println(single.toList())
    val nullable = sequenceOf<String?>("b", null, "a", "b", null, "c")
    println(nullable.minus(elements = arrayOf<String?>(null, "b")).toList())
    println(nullable.minus(elements = emptyArray<String?>()).toList())
    val calls = mutableListOf<String>()
    val key = SequenceMinusEqualityValue(2, "stored", calls)
    val a = SequenceMinusEqualityValue(1, "a", calls)
    val b = SequenceMinusEqualityValue(2, "b", calls)
    val c = SequenceMinusEqualityValue(3, "c", calls)
    val tracked = sequenceOf(a, b, c).minus(arrayOf(key))
    println(tracked.map { it.label }.toList())
    println(calls.joinToString(","))
}

private fun Sequence<Int>.minusDeclaredInputs(
    array: Array<Int>, iterable: Iterable<Int>, other: Sequence<Int>
): List<List<Int>> = listOf(
    minus(elements = array).toList(),
    minus(elements = iterable).toList(),
    minus(elements = other).toList(),
    minus(element = 2).toList()
)

private fun caseSequenceMinusImplicitReceiver() {
    println(sequenceOf(1, 2, 2, 3).minusDeclaredInputs(arrayOf(2), listOf(1), sequenceOf(3)))
}

private fun caseEdgeSourceSeqTerminalHof() {
    println(sequenceOf(1, 2, 3).map { it * 2 }.sumBy { it })
    println(emptySequence<Int>().sumBy { 5 })
}

private fun caseEdgeSequenceRunningReduceIndexed() {
    val reduced = sequenceOf(1, 2, 3, 4)
        .runningReduceIndexed { index, acc, value -> acc + index * value }
        .toList()
    val empty = emptySequence<Int>()
        .runningReduceIndexed { index, acc, value -> acc + index * value }
        .toList()

    println(reduced)
    println(empty)
}

private fun caseSequenceRunningReduceLaziness() {
    var read = 0
    var calls = 0
    val source = sequenceOf(1, 2, 3).map { read++; it }
    val reduced: Sequence<Number> = source.runningReduce(operation = { acc: Number, item: Int ->
        calls++
        acc.toDouble() + item
    })
    val first = reduced.iterator()
    println("$read:$calls")
    println(first.hasNext())
    println(first.hasNext())
    println("$read:$calls")
    println(first.next())
    println(first.next())
    println("$read:$calls")
    println(reduced.iterator().next())
    println("$read:$calls")

    val nullable: Sequence<Int?> = sequenceOf<Int?>(null, 2, 3).runningReduceIndexed(
        operation = { index, acc, item -> (acc ?: 0) + (item ?: 0) + index }
    )
    println(nullable.toList())
}

private class SequenceCollectionTraceDestination(
    private val trace: MutableList<String>,
    private val fail: Boolean
) : MutableCollection<Any?> {
    val values: MutableList<Any?> = mutableListOf("seed")
    override val size: Int get() = values.size
    override fun isEmpty(): Boolean = values.isEmpty()
    override fun contains(element: Any?): Boolean = values.contains(element)
    override fun containsAll(elements: Collection<Any?>): Boolean = values.containsAll(elements)
    override fun iterator(): MutableIterator<Any?> = values.iterator()
    override fun add(element: Any?): Boolean {
        trace.add("add:$element")
        if (fail && element == "stop") throw IllegalStateException("stop")
        if (element == "skip") return false
        return values.add(element)
    }
    override fun addAll(elements: Collection<Any?>): Boolean = values.addAll(elements)
    override fun clear() { values.clear() }
    override fun remove(element: Any?): Boolean = values.remove(element)
    override fun removeAll(elements: Collection<Any?>): Boolean = values.removeAll(elements)
    override fun retainAll(elements: Collection<Any?>): Boolean = values.retainAll(elements)
}

private class NativeRetainEmptyDestination(
    initial: List<Int?>,
    private val mode: Int,
    private val trace: MutableList<String>
) : MutableCollection<Int?> {
    val values = initial.toMutableList()
    override val size: Int get() {
        trace.add("size")
        if (mode == 4) throw IllegalStateException("size-stop")
        return values.size
    }
    override fun isEmpty(): Boolean {
        trace.add("empty")
        if (mode == 1) return true
        if (mode == 2) return false
        if (mode == 3) throw IllegalStateException("empty-stop")
        return values.isEmpty()
    }
    override fun clear() {
        trace.add("clear")
        if (mode == 5) {
            if (values.isNotEmpty()) values.removeAt(0)
            throw IllegalStateException("clear-stop")
        }
        values.clear()
    }
    override fun retainAll(elements: Collection<Int?>): Boolean {
        trace.add("retain")
        return values.retainAll(elements)
    }
    override fun contains(element: Int?): Boolean = values.contains(element)
    override fun containsAll(elements: Collection<Int?>): Boolean = values.containsAll(elements)
    override fun iterator(): MutableIterator<Int?> = values.iterator()
    override fun add(element: Int?): Boolean = values.add(element)
    override fun addAll(elements: Collection<Int?>): Boolean = values.addAll(elements)
    override fun remove(element: Int?): Boolean = values.remove(element)
    override fun removeAll(elements: Collection<Int?>): Boolean = values.removeAll(elements)
}

private fun caseNativeRetainEmptyDispatch() {
    for (initial in listOf(emptyList<Int?>(), listOf(1, null))) {
        for (mode in 0..5) {
            for (data in listOf(emptyArray<Int?>(), arrayOf<Int?>(null))) {
                for (sourceMode in 0..2) {
                    val trace = mutableListOf<String>()
                    val destination = NativeRetainEmptyDestination(initial, mode, trace)
                    val receiver: MutableCollection<Int?> = destination
                    val source = object : Sequence<Int?> {
                        override fun iterator(): Iterator<Int?> {
                            trace.add("iterator")
                            return object : Iterator<Int?> {
                                var index = 0
                                override fun hasNext(): Boolean {
                                    trace.add("has:$index")
                                    if (sourceMode == 2) throw IllegalStateException("source-stop")
                                    return index < data.size
                                }
                                override fun next(): Int? {
                                    trace.add("next:$index")
                                    return data[index++]
                                }
                            }
                        }
                    }
                    try {
                        println(if (sourceMode == 0) receiver.retainAll(data) else receiver.retainAll(source))
                    } catch (e: IllegalStateException) {
                        println(e.message)
                    }
                    println(trace)
                    println(destination.values)
                }
            }
        }
    }
}

private fun caseSequenceSharedToCollection() {
    for (data in listOf(emptyArray<String?>(), arrayOf("a", "skip", null, "a"), arrayOf("a", "stop", "never"))) {
        val trace = mutableListOf<String>()
        val destination = SequenceCollectionTraceDestination(trace, data.size == 3)
        val source = object : Sequence<String?> {
            override fun iterator(): Iterator<String?> {
                trace.add("iterator")
                return object : Iterator<String?> {
                    var index = 0
                    override fun hasNext(): Boolean {
                        trace.add("has:$index")
                        return index < data.size
                    }
                    override fun next(): String? {
                        trace.add("pull:$index:${destination.values}")
                        return data[index++]
                    }
                }
            }
        }
        try {
            val result = source.toCollection(destination = destination)
            println("${result === destination}:${destination.values}:$trace")
        } catch (e: IllegalStateException) {
            println("${e.message}:${destination.values}:$trace")
        }
    }
    val destination = linkedSetOf<Any?>("seed")
    val result = sequenceOf("x", "x", null).toCollection(destination)
    println("${result === destination}:$destination")
}

private fun caseEdgeSequenceToCollectionEdgeCases() {
    val seq = sequenceOf(1, 2, 2, 3)

    val listDest = mutableListOf(0)
    val listResult = seq.toCollection(listDest)
    listResult.add(4)
    println(listDest)

    val setDest = mutableSetOf(10, 2)
    val setResult = sequenceOf(1, 2, 2, 3).toCollection(setDest)
    setResult.add(4)
    println(setDest)
}

private fun caseEdgeSequenceFlatMapIndexedEdgeCases() {
    val iterableResult = sequenceOf("a", "bc")
        .flatMapIndexed { index, value -> listOf(index.toString() + ":" + value, value + value) }
        .toList()

    val sequenceResult = sequenceOf("x", "yz")
        .flatMapIndexed { index, value -> sequenceOf(index.toString(), value) }
        .toList()

    println(iterableResult)
    println(sequenceResult)
}

private fun caseEdgeSequenceZipWithNextTransform() {
    val transformed = sequenceOf(1, 2, 4, 8)
        .zipWithNext { left, right -> right - left }
        .toList()
    val empty = emptySequence<Int>()
        .zipWithNext { left, right -> right - left }
        .toList()
    val single = sequenceOf(42)
        .zipWithNext { left, right -> right - left }
        .toList()

    println(transformed.toList())
    println(empty.toList())
    println(single.toList())
}

private fun caseSequenceNullableTransformReadySlots() {
    fun consume(source: Sequence<String?>) {
        val cursor = source.iterator()
        println(cursor.hasNext())
        println(cursor.hasNext())
        println(cursor.next())
        println(cursor.next())
        while (cursor.hasNext()) {
            println(cursor.hasNext())
            println(cursor.next())
        }
        println(cursor.hasNext())
        try {
            cursor.next()
            println("unexpected next")
        } catch (_: NoSuchElementException) {
            println("exhausted")
        }
    }

    val windows: Sequence<String?> = sequenceOf<Int?>(null, 2, null, 4, 5).windowed(2, 1, true) { window ->
        if (window[0] == null) null else "window:" + window[0]
    }
    consume(windows)
    consume(windows)
    val pairs: Sequence<String?> = sequenceOf<Int?>(null, 2, null, 4, 5).zipWithNext { left, right ->
        if (left == null) null else "pair:$left:$right"
    }
    consume(pairs)
    consume(pairs)

    val emptyWindows: Sequence<String?> = emptySequence<Int>().windowed(2) { null }
    val emptyPairs: Sequence<String?> = sequenceOf(1).zipWithNext { _, _ -> null }
    println(emptyWindows.iterator().hasNext())
    println(emptyPairs.iterator().hasNext())
    val throwingWindow: Sequence<String?> = sequenceOf(1, 2).windowed(2) { error("window failed") }
    val throwingPair: Sequence<String?> = sequenceOf(1, 2).zipWithNext { _, _ -> error("pair failed") }
    for (source in listOf(throwingWindow, throwingPair)) {
        try {
            source.iterator().next()
            println("unexpected transform")
        } catch (failure: IllegalStateException) {
            println(failure.message)
        }
    }
}

private fun caseEdgeSequenceOnEachIndexed() {
    var trace = ""
    val result = sequenceOf(10, 20, 30)
        .onEachIndexed { index, value -> trace += "$index:$value;" }
        .take(2)
        .toList()

    println(result)
    println(trace)
}

private fun caseEdgeSequenceOnEach() {
    var trace = ""
    val result = sequenceOf(10, 20, 30)
        .onEach { value -> trace += "$value;" }
        .take(2)
        .toList()

    println(result)
    println(trace)
}

private fun caseEdgeSequencePlusElement() {
    val withPlus = sequenceOf(1, 2) + 3
    val result = withPlus
        .plusElement(4)
        .toList()

    println(result)
}

private fun caseEdgeSequenceMinOfOrNull() {
    println(sequenceOf(5, 2, 3).minOfOrNull { it * 10 })
    println(emptySequence<Int>().minOfOrNull { it * 10 } == null)
}

private fun caseEdgeSequenceMaxRuntime() {
    println(sequenceOf(3, 1, 4, 2).max())
    try {
        emptySequence<Int>().max()
        println("unexpected")
    } catch (e: NoSuchElementException) {
        println("NoSuchElementException")
        println("empty")
    }

    // The required extrema use the no-message exception for valid empty sequences.
    val intKey: (Int) -> Int = { error("selector must not run") }
    val floatKey: (Int) -> Float = { error("selector must not run") }
    val doubleKey: (Int) -> Double = { error("selector must not run") }
    val comparator = Comparator<Int> { _, _ -> error("comparator must not run") }
    try { println(emptySequence<Int>().min()) }
    catch (e: NoSuchElementException) { println(e.message) }
    try { println(emptySequence<Float>().min()) }
    catch (e: NoSuchElementException) { println(e.message) }
    try { println(emptySequence<Double>().min()) }
    catch (e: NoSuchElementException) { println(e.message) }
    try { println(emptySequence<Int>().max()) }
    catch (e: NoSuchElementException) { println(e.message) }
    try { println(emptySequence<Float>().max()) }
    catch (e: NoSuchElementException) { println(e.message) }
    try { println(emptySequence<Double>().max()) }
    catch (e: NoSuchElementException) { println(e.message) }
    try { println(emptySequence<Int>().minBy(selector = intKey)) }
    catch (e: NoSuchElementException) { println(e.message) }
    try { println(emptySequence<Int>().maxBy(selector = intKey)) }
    catch (e: NoSuchElementException) { println(e.message) }
    try { println(emptySequence<Int>().minOf(selector = intKey)) }
    catch (e: NoSuchElementException) { println(e.message) }
    try { println(emptySequence<Int>().minOf(selector = floatKey)) }
    catch (e: NoSuchElementException) { println(e.message) }
    try { println(emptySequence<Int>().minOf(selector = doubleKey)) }
    catch (e: NoSuchElementException) { println(e.message) }
    try { println(emptySequence<Int>().maxOf(selector = intKey)) }
    catch (e: NoSuchElementException) { println(e.message) }
    try { println(emptySequence<Int>().maxOf(selector = floatKey)) }
    catch (e: NoSuchElementException) { println(e.message) }
    try { println(emptySequence<Int>().maxOf(selector = doubleKey)) }
    catch (e: NoSuchElementException) { println(e.message) }
    try { println(emptySequence<Int>().minOfWith(comparator = comparator, selector = intKey)) }
    catch (e: NoSuchElementException) { println(e.message) }
    try { println(emptySequence<Int>().maxOfWith(comparator = comparator, selector = intKey)) }
    catch (e: NoSuchElementException) { println(e.message) }
}

private fun caseEdgeSequenceMaxOfOrNull() {
    println(sequenceOf(3, 1, 4, 2).maxOfOrNull { -it })
    println(emptySequence<Int>().maxOfOrNull { it } == null)

    val events = mutableListOf<String>()
    val doubles: (Int) -> Double = {
        events.add("key:$it")
        it.toDouble() * 0.5
    }
    val values = sequenceOf(2, 1, 3).map {
        events.add("read:$it")
        it
    }
    println(values.maxOf(selector = doubles))
    println(events)

    val floatIdentity: (Float) -> Float = { it }
    val doubleIdentity: (Double) -> Double = { it }
    println(sequenceOf(1.0f, Float.NaN, 2.0f).maxOf(selector = floatIdentity).isNaN())
    println(sequenceOf(1.0, Double.NaN, 2.0).maxOfOrNull(selector = doubleIdentity)?.isNaN())
    println(1.0f / sequenceOf(-0.0f, 0.0f).maxOfOrNull(selector = floatIdentity)!!)
    println(1.0 / sequenceOf(-0.0, 0.0).maxOf(selector = doubleIdentity))
    println(emptySequence<Float>().maxOfOrNull(selector = floatIdentity))
    println(emptySequence<Double>().maxOfOrNull(selector = doubleIdentity))
    try {
        val fail: (Int) -> Float = { throw IllegalStateException("selector first") }
        val throwing = sequenceOf(1, 2).map {
            if (it == 2) throw IllegalStateException("iterator later")
            it
        }
        println(throwing.maxOf(selector = fail))
    } catch (error: IllegalStateException) {
        println(error.message)
    }
}

private fun caseEdgeSequenceMinOrNull() {
    println(sequenceOf(5, 2, 3).minOrNull())
    println(emptySequence<Int>().minOrNull() == null)
}

private fun sequenceMaxByNonLocal(): String {
    sequenceOf(1, 2).maxBy { value ->
        if (value == 1) return "maxBy-nonlocal"
        value
    }
    return "unexpected"
}

private fun sequenceMinByNonLocal(): String {
    sequenceOf(1, 2).minBy { value ->
        if (value == 1) return "minBy-nonlocal"
        value
    }
    return "unexpected"
}

private fun sequenceMaxByOrNullNonLocal(): String {
    sequenceOf(1, 2).maxByOrNull { value ->
        if (value == 1) return "maxByOrNull-nonlocal"
        value
    }
    return "unexpected"
}

private fun sequenceMinByOrNullNonLocal(): String {
    sequenceOf(1, 2).minByOrNull { value ->
        if (value == 1) return "minByOrNull-nonlocal"
        value
    }
    return "unexpected"
}

private fun caseEdgeSequenceMaxByOrNullRuntime() {
    println(sequenceMaxByNonLocal())
    println(sequenceMinByNonLocal())
    println(sequenceMaxByOrNullNonLocal())
    println(sequenceMinByOrNullNonLocal())

    println(sequenceOf(3, 1, 4, 2).maxByOrNull { -it })
    println(emptySequence<Int>().maxByOrNull { it } == null)

    val calls = mutableListOf<String>()
    val key: (Int) -> Int = { value ->
        calls.add("key:$value")
        value % 10
    }
    println(sequenceOf(42).maxBy(selector = key))
    println(sequenceOf(42).minBy(selector = key))
    println(sequenceOf(42).maxByOrNull(selector = key))
    println(sequenceOf(42).minByOrNull(selector = key))
    println(calls)
    val values = sequenceOf(12, 19, 29, 32).map {
        calls.add("read:$it")
        it
    }
    println(values.maxByOrNull(selector = key))
    println(calls)

    val fail: (Int) -> Int = { throw IllegalStateException("selector first") }
    try {
        val throwing = sequenceOf(1, 2, 3).map {
            if (it == 3) throw IllegalStateException("iterator later")
            it
        }
        println(throwing.minBy(selector = fail))
    } catch (error: IllegalStateException) {
        println(error.message)
    }
}

private fun caseEdgeSequenceMinWithOrNull() {
    println(sequenceOf(5, 2, 3).minWithOrNull(reverseOrder<Int>()))
    println(emptySequence<Int>().minWithOrNull(reverseOrder<Int>()) == null)

    val trace = mutableListOf<String>()
    val key = Comparator<Int> { left, right ->
        trace.add("compare:$left:$right")
        (left % 10).compareTo(right % 10)
    }
    val values = sequenceOf(12, 19, 29, 32).map {
        trace.add("read:$it")
        it
    }
    println(values.maxWith(comparator = key))
    println(trace)
    println(sequenceOf(12, 19, 29, 32).minWith(comparator = key))
    println(sequenceOf(12, 19, 29, 32).maxWithOrNull(comparator = key))
    println(sequenceOf(12, 19, 29, 32).minWithOrNull(comparator = key))
    println(emptySequence<Int>().maxWithOrNull(comparator = key))

    val fail = Comparator<Int> { _, _ -> throw IllegalStateException("comparator first") }
    try {
        val throwing = sequenceOf(1, 2, 3).map {
            if (it == 3) throw IllegalStateException("iterator later")
            it
        }
        println(throwing.minWithOrNull(comparator = fail))
    } catch (error: IllegalStateException) {
        println(error.message)
    }
}

private fun caseEdgeSequenceMinWith() {
    println(sequenceOf(5, 2, 3).minWith(reverseOrder<Int>()))
    try {
        emptySequence<Int>().minWith(reverseOrder<Int>())
    } catch (e: NoSuchElementException) {
        println("NoSuchElementException")
        println("empty")
    }
}

private class SequenceExtremaKey(
    val key: Int,
    val label: String,
    val trace: MutableList<String>
) : Comparable<SequenceExtremaKey> {
    override fun compareTo(other: SequenceExtremaKey): Int {
        trace.add("compare:$label:${other.label}")
        return key.compareTo(other.key)
    }
}

private fun caseEdgeSequenceMaxOrNull() {
    println(sequenceOf(3, 1, 4, 2).maxOrNull())
    println(emptySequence<Int>().maxOrNull() == null)

    val trace = mutableListOf<String>()
    val first = SequenceExtremaKey(2, "first", trace)
    val second = SequenceExtremaKey(1, "second", trace)
    val tied = SequenceExtremaKey(2, "tied", trace)
    val values = sequenceOf(first, second, tied).map {
        trace.add("read:${it.label}")
        it
    }
    println(values.maxOrNull()?.label)
    println(trace)
    trace.clear()
    println(values.minOrNull()?.label)
    println(trace)
    println(emptySequence<SequenceExtremaKey>().maxOrNull() == null)
    println(emptySequence<SequenceExtremaKey>().minOrNull() == null)
}

private fun caseEdgeSequenceMinByOrNull() {
    println(sequenceOf(5, 2, 3).minByOrNull { it % 3 })
    println(emptySequence<Int>().minByOrNull { it } == null)
}

private fun caseEdgeSequenceFlatMapRegression() {
    println(sequenceOf(1, 2).flatMap { listOf(it, it * 10) }.toList())
    println(sequenceOf(1, 2).flatMapIndexed { index, value -> listOf(index, value * 10) }.toList())
    println(emptySequence<Int>().flatMapIndexed { index, value -> listOf(index, value) }.toList())
}

private fun caseEdgeSequenceReduce() {
    val reduced = sequenceOf(1, 2, 3, 4).reduce { acc, value -> acc + value }
    println(reduced)

    try {
        emptySequence<Int>().reduce { acc, value -> acc + value }
        println("missing")
    } catch (e: Throwable) {
        println("${e::class.simpleName}")
        println("empty")
    }
}

private fun caseEdgeSequenceReduceIndexed() {
    val reduced = sequenceOf(1, 2, 3, 4)
        .reduceIndexed { index, acc, value -> acc + index * value }
    val single = sequenceOf(42)
        .reduceIndexed { index, acc, value -> acc + index * value }

    println(reduced)
    println(single)

    try {
        emptySequence<Int>().reduceIndexed { index, acc, value -> acc + index * value }
        println("missing")
    } catch (e: Throwable) {
        println("${e::class.simpleName}")
        println("empty")
    }
}

private fun caseEdgeSequenceRequireNoNullsThrows() {
    try {
        println(sequenceOf(1, null, 3).requireNoNulls().toList())
        println("unexpected")
    } catch (t: Throwable) {
        println("${t::class.simpleName}")
        println("null")
    }
}

private fun caseEdgeSequenceMinOf() {
    println(sequenceOf(5, 2, 3).minOf { it * 10 })
    try {
        emptySequence<Int>().minOf { it * 10 }
        println("missing")
    } catch (t: Throwable) {
        println("${t::class.simpleName}")
        println("caught")
    }

    val events = mutableListOf<String>()
    val doubles: (Int) -> Double = {
        events.add("key:$it")
        it.toDouble() * 0.5
    }
    val values = sequenceOf(2, 1, 3).map {
        events.add("read:$it")
        it
    }
    println(values.minOf(selector = doubles))
    println(events)

    val floatIdentity: (Float) -> Float = { it }
    val doubleIdentity: (Double) -> Double = { it }
    println(sequenceOf(1.0f, Float.NaN, 2.0f).minOf(selector = floatIdentity).isNaN())
    println(sequenceOf(1.0, Double.NaN, 2.0).minOfOrNull(selector = doubleIdentity)?.isNaN())
    println(1.0f / sequenceOf(0.0f, -0.0f).minOfOrNull(selector = floatIdentity)!!)
    println(1.0 / sequenceOf(0.0, -0.0).minOf(selector = doubleIdentity))
    println(emptySequence<Float>().minOfOrNull(selector = floatIdentity))
    println(emptySequence<Double>().minOfOrNull(selector = doubleIdentity))
    try {
        val fail: (Int) -> Float = { throw IllegalStateException("selector first") }
        val throwing = sequenceOf(1, 2).map {
            if (it == 2) throw IllegalStateException("iterator later")
            it
        }
        println(throwing.minOf(selector = fail))
    } catch (error: IllegalStateException) {
        println(error.message)
    }
}

private fun caseEdgeSequenceMin() {
    println(sequenceOf(3, 1, 4, 2).min())
    try {
        emptySequence<Int>().min()
        println("missing")
    } catch (t: Throwable) {
        println("${t::class.simpleName}")
        println("caught")
    }
}

private fun caseEdgeSequenceMaxOfRuntime() {
    println(sequenceOf(3, 1, 4, 2).maxOf { -it })
    try {
        emptySequence<Int>().maxOf { it }
        println("unexpected")
    } catch (e: Throwable) {
        println("${e::class.simpleName}")
        println("empty")
    }

    val trace = mutableListOf<String>()
    val key: (Int) -> String = {
        trace.add("key:$it")
        it.toString()
    }
    val values = sequenceOf(2, 19, 29, 3).map {
        trace.add("read:$it")
        it
    }
    println(values.maxOf(selector = key))
    println(trace)
    println(sequenceOf(2, 19, 29, 3).minOf(selector = key))
    println(sequenceOf(2, 19, 29, 3).maxOfOrNull(selector = key))
    println(sequenceOf(2, 19, 29, 3).minOfOrNull(selector = key))
    println(emptySequence<Int>().maxOfOrNull(selector = key))
    try {
        val fail: (Int) -> String = { throw IllegalStateException("selector first") }
        val throwing = sequenceOf(1, 2).map {
            if (it == 2) throw IllegalStateException("iterator later")
            it
        }
        println(throwing.minOf(selector = fail))
    } catch (error: IllegalStateException) {
        println(error.message)
    }
}

private fun caseEdgeSequenceMinBy() {
    println(sequenceOf(5, 2, 3).minBy { it % 3 })
    try {
        emptySequence<Int>().minBy { it }
        println("missing")
    } catch (t: Throwable) {
        println("${t::class.simpleName}")
        println("caught")
    }
}

private fun caseEdgeSequenceMaxWith() {
    println(sequenceOf(3, 1, 4, 2).maxWith { left, right -> left - right })
    try {
        emptySequence<Int>().maxWith { left, right -> left - right }
        println("missing")
    } catch (t: Throwable) {
        println("${t::class.simpleName}")
        println("caught")
    }

    val trace = mutableListOf<String>()
    val compare = Comparator<String> { left, right ->
        trace.add("cmp:$left:$right")
        left.length.compareTo(right.length)
    }
    val convert: (Int) -> String = { value ->
        trace.add("key:$value")
        value.toString()
    }
    val values = sequenceOf(2, 19, 29, 3).map {
        trace.add("read:$it")
        it
    }
    println(values.maxOfWith(comparator = compare, selector = convert))
    println(trace)
    println(sequenceOf(2, 19, 29, 3).minOfWith(comparator = compare, selector = convert))
    println(sequenceOf(2, 19, 29, 3).maxOfWithOrNull(comparator = compare, selector = convert))
    println(sequenceOf(2, 19, 29, 3).minOfWithOrNull(comparator = compare, selector = convert))
    println(emptySequence<Int>().maxOfWithOrNull(comparator = compare, selector = convert))

    val fail: (Int) -> String = { throw IllegalStateException("selector first") }
    try {
        val throwing = sequenceOf(1, 2).map {
            if (it == 2) throw IllegalStateException("iterator later")
            it
        }
        println(throwing.minOfWith(comparator = compare, selector = fail))
    } catch (error: IllegalStateException) {
        println(error.message)
    }
}

private fun caseEdgeSequenceMaxByRuntime() {
    println(sequenceOf(3, 1, 4, 2).maxBy { -it })
    try {
        emptySequence<Int>().maxBy { it }
        println("unexpected")
    } catch (e: Throwable) {
        println("${e::class.simpleName}")
        println("empty")
    }
}

interface EdgeSequenceObjectExpressionForInMySeq<out T> {
    operator fun iterator(): Iterator<T>
}

private fun caseEdgeSequenceObjectExpressionForIn() {
    val it = object : Iterator<Int> {
        var i = 1
        override fun hasNext(): Boolean = i <= 3
        override fun next(): Int {
            val current = i
            i = i + 1
            return current
        }
    }
    val seq = object : EdgeSequenceObjectExpressionForInMySeq<Int> {
        override fun iterator(): Iterator<Int> = it
    }
    for (x in seq) println(x)
}

private fun caseEdgeSequenceWindowedTransformEdgeCases() {
    val sums = sequenceOf(1, 2, 3, 4, 5).windowed(3, 2, true) { window ->
        window[0] + window.size
    }
    println(sums.toList())

    val labels = sequenceOf("ab", "cd", "ef", "gh").windowed(2, 3, true) { window ->
        window.joinToString("|")
    }
    println(labels.toList())

    for (step in listOf(1, 3, 5)) {
        for (partial in listOf(false, true)) {
            val source = sequenceOf(1, 2, 3, 4, 5)
            println(source.windowed(3, step, partial).toList())
            println(source.windowed(3, step, partial) { it.joinToString(":") }.toList())
        }
    }
    val empty = emptySequence<Int>()
    println(empty.windowed(2, 1, true).toList())
    println(empty.windowed(2, 1, true) { it.size }.toList())
    val replay = sequenceOf(1, 2, 3).windowed(2, 1, true)
    println(replay.toList())
    println(replay.toList())
    val cursor = sequenceOf(1).windowed(2, 1, true) { it.size }.iterator()
    println(cursor.hasNext())
    println(cursor.hasNext())
    println(cursor.next())
    println(cursor.hasNext())
    try { cursor.next(); println("next: accepted") }
    catch (e: NoSuchElementException) { println("next: exhausted") }
}

private fun caseEdgeSequenceChunkedEdgeCases() {
    println(sequenceOf(1, 2, 3, 4, 5).chunked(2).toList())
    println(emptySequence<Int>().chunked(3).toList())
}

private fun caseEdgeSequenceChunkedTransformEdgeCases() {
    val sums = sequenceOf(1, 2, 3, 4, 5).chunked(2) { chunk ->
        chunk[0] + chunk.size
    }
    println(sums.toList())

    val labels = sequenceOf("ab", "cd", "ef").chunked(2) { chunk ->
        chunk.joinToString("|")
    }
    println(labels.toList())
}

private fun caseArtifactSequenceChunkedTransformCaptures() {
    val s = sequenceOf(1, 2, 3, 4, 5)
    println(s.chunked(2) { it.sum() }.toList())
    println(s.chunked(2).toList())
    println(listOf(1, 2, 3, 4, 5).chunked(2) { it.sum() })

    val bonus = 100
    println(s.chunked(2) { it.sum() + bonus }.toList())
    val prefix = "chunk:"
    println(s.chunked(2) { prefix + it.joinToString("+") }.toList())
    println(s.chunked(2) { it.toList() }.toList())
    println(emptySequence<Int>().chunked(2) { it.sum() }.toList())

    // The callback escapes into both the sequence and its iterator.
    var calls = 0
    val chunks = s.chunked(2) {
        calls = calls + 1
        it.sum()
    }
    println(calls)
    println(chunks.take(1).toList())
    println(calls)
    println(chunks.toList())
    println(calls)

    try {
        s.chunked(2) { throw IllegalStateException("transform") }.toList()
    } catch (e: IllegalStateException) {
        println(e.message)
    }
    try {
        s.chunked(0) { it.sum() }
    } catch (e: IllegalArgumentException) {
        println(e.message)
    }
}

private fun caseEdgeSequenceOrEmptyEdgeCases() {
    val missing: Sequence<Int>? = null
    val present: Sequence<Int>? = sequenceOf(1, 2, 3)

    println(missing.orEmpty().toList())
    println(present.orEmpty().toList())
}

private fun caseSeededRandomSharedShuffleAndRangeState() {
    val r1 = Random(7)
    val r2 = Random(7)

    val list1 = listOf(1, 2, 3, 4, 5).shuffled(r1)
    val list2 = listOf(1, 2, 3, 4, 5).shuffled(r2)
    println(list1 == list2)

    val seq1 = sequenceOf(1, 2, 3, 4, 5).shuffled(r1).toList()
    val seq2 = sequenceOf(1, 2, 3, 4, 5).shuffled(r2).toList()
    println(seq1 == seq2)

    val range1 = (1..100).random(r1)
    val range2 = (1..100).random(r2)
    println(range1 == range2)
}

private fun caseEdgeSequenceShuffledEdgeCases() {
    println(sequenceOf(3, 1, 2).shuffled().toList().sorted())
    println(sequenceOf(6, 4, 5).shuffled(Random(42)).toList().sorted())
}

private class ShuffleCountingRandom : Random() {
    var calls = 0
    override fun nextBits(bitCount: Int): Int = 0
    override fun nextInt(until: Int): Int {
        calls++
        return 0
    }
}

private fun caseShuffledSeededTraversal() {
    var pulled = 0
    val source = sequenceOf(1, 2, 3, 4).map { pulled++; it }
    val result = source.shuffled(Random(17))
    println("seeded-create:$pulled")
    val iterator = result.iterator()
    println("seeded-iterator:$pulled")
    println("seeded-hasNext:${iterator.hasNext()}:$pulled")
    println("seeded-first:${iterator.next()}:$pulled")
    println("seeded-repeat:${result.toList()}:$pulled")
}

private fun caseShuffledDefaultTraversal() {
    var pulled = 0
    val result = sequenceOf<String?>("a", null, "b").map { pulled++; it }.shuffled()
    println("default-create:$pulled")
    println("default-iterator:${result.iterator().hasNext()}:$pulled")
    println("default-all:${result.toList().map { it ?: "null" }.sorted()}:$pulled")
}

private fun caseShuffledRandomConsumption() {
    val random = ShuffleCountingRandom()
    val result = sequenceOf(1, 2, 3).shuffled(random)
    val i = result.iterator()
    println("random-start:${random.calls}")
    println("random-first:${i.next()}:${random.calls}")
    println("random-second:${i.next()}:${random.calls}")
    println("random-third:${i.next()}:${random.calls}")
    println("random-empty:${i.hasNext()}:${random.calls}")
    println("random-replay:${result.toList()}:${random.calls}")
    val empty = emptySequence<Int>().shuffled(random)
    println("random-empty-sequence:${empty.toList()}:${random.calls}")
}

private class ShuffleThrowingRandom : Random() {
    override fun nextBits(bitCount: Int): Int = 0
    override fun nextInt(until: Int): Int = throw IllegalArgumentException("random")
}

private fun caseShuffledDeferredFailure() {
    var reads = 0
    val seq = sequenceOf(1, 2).map {
        reads++
        if (it == 2) throw IllegalStateException("source")
        it
    }.shuffled(Random(1))
    println("created:$reads")
    val iterator = seq.iterator()
    println("iterator:$reads")
    try {
        println(iterator.hasNext())
    } catch (failure: IllegalStateException) {
        println("caught:${failure.message}:$reads")
    }
    try {
        println(iterator.hasNext())
    } catch (failure: IllegalStateException) {
        println("failed:${failure.message}:$reads")
    }
    val other = sequenceOf(1, 2).shuffled(ShuffleThrowingRandom())
    println("random-created")
    val otherIterator = other.iterator()
    try {
        println(otherIterator.next())
    } catch (failure: IllegalArgumentException) {
        println("caught:${failure.message}")
    }
    try {
        println(otherIterator.hasNext())
    } catch (failure: IllegalStateException) {
        println("failed:${failure.message}")
    }
}

private fun caseShuffledLocalExtension() {
    fun Sequence<Int>.shuffled(): String = "local"
    println(sequenceOf(1, 2, 3).shuffled())
}

private fun caseEdgeSequenceRequireNoNullsEdgeCases() {
    val values = sequenceOf(1, 2, 3)
        .requireNoNulls()
        .toList()

    println(values)
}

private fun caseEdgeSequenceReversedEdgeCases() {
    println(sequenceOf(1, 2, 3, 4).toList().reversed())
    println(emptySequence<Int>().toList().reversed())
}

private fun caseSeededSequenceRunningFoldsAreLazy() {
    var read = 0
    var calls = 0
    val source = sequenceOf(1, 2, 3).map { read++; it }
    val scan = source.scan(operation = { acc: Int, item: Int -> calls++; acc + item }, initial = 10)
    val iterator = scan.iterator()
    println("$read:$calls")
    println(iterator.hasNext())
    println(iterator.next())
    println("$read:$calls")
    println(iterator.hasNext())
    println(iterator.hasNext())
    println(iterator.next())
    println("$read:$calls")
    println(scan.iterator().next())
    println("$read:$calls")
    println(source.runningFoldIndexed(initial = 7) { i, acc, item -> i + acc + item }.take(3).toList())
    println(emptySequence<Int>().scanIndexed(initial = 9) { i, acc, item -> i + acc + item }.toList())
    println(sequenceOf(2, 3).runningFold(initial = null as Int?) { acc, item -> (acc ?: 0) + item }.toList())
}

private fun caseEdgeSequenceRunningFoldEdgeCases() {
    val values = sequenceOf(1, 2, 3)
        .runningFold(10) { acc, value -> acc + value }
        .toList()
    val empty = emptySequence<Int>()
        .runningFold(7) { acc, value -> acc + value }
        .toList()

    println(values)
    println(empty)
}

private fun caseEdgeSequenceFirstNotNullOfOrNullEdgeCases() {
    val result: String? = sequenceOf(1, 2, 3)
        .firstNotNullOfOrNull { if (it > 1) "hit" else null }
    println(result)

    val missing: String? = sequenceOf(1, 3, 5)
        .firstNotNullOfOrNull { if (it % 2 == 0) "even" else null }
    println(missing)
}

private fun caseEdgeSequenceFirstNotNullOf() {
    val result: String = sequenceOf(1, 2, 3)
        .firstNotNullOf { if (it > 1) "hit" else null }
    println(result)

    try {
        sequenceOf(1, 3, 5)
            .firstNotNullOf { if (it % 2 == 0) "even" else null }
        println("unexpected")
    } catch (e: NoSuchElementException) {
        println("NoSuchElementException")
        println("missing")
    }
}

private fun caseEdgeSequenceAssociateUniqueKeys() {
    val result = sequenceOf(1, 2, 3).associate { it to it * 10 }
    println(result)
}

private fun caseEdgeSequenceAssociateEmptySeq() {
    val result = emptySequence<Int>().associate { it to it * 10 }
    println(result)
    println(result.size)
}

private fun caseEdgeSequenceAssociateStringKeys() {
    val result = sequenceOf("a", "bb", "ccc").associate { it to it.length }
    println(result["a"])
    println(result["bb"])
    println(result["ccc"])
}

private fun caseEdgeSequenceAssociateKeyLookup() {
    val result = sequenceOf(1, 2, 3).associate { it to it * it }
    println(result[1])
    println(result[2])
    println(result[3])
}

private fun caseEdgeSequenceAssociateWithRuntime() {
    val result = sequenceOf(1, 2, 3).associateWith { value ->
        value * value
    }
    println(result[1])
    println(result[2])
    println(result[3])
}

private fun caseEdgeSequenceAssociateRuntime() {
    val result = sequenceOf(1, 2, 3).associate { (it % 2) to (it * 10) }
    println(result)
}

private fun caseEdgeSequenceAssociateByRuntime() {
    val result = sequenceOf(1, 2, 3).associateBy { it % 2 }
    println(result)
}

private fun caseEdgeSequenceAssociateToRuntime() {
    val src = sequenceOf("a", "bb", "ccc")
    val dest = mutableMapOf<String, Int>()
    src.associateTo(dest) { it to it.length }
    println(dest["a"])
    println(dest["bb"])
    println(dest["ccc"])
}

private fun caseEdgeSequenceAssociateByToRuntime() {
    val src = sequenceOf("apple", "banana", "pear")
    val dest = mutableMapOf<Int, String>()
    src.associateByTo(dest) { it.length }
    println(dest[5])
    println(dest[6])
    println(dest[4])
}

private class SequenceKeyGroupByToPutProbe(
    private val fail: Boolean,
    private val backing: MutableMap<Int, MutableList<Int>> = mutableMapOf()
) : MutableMap<Int, MutableList<Int>> by backing {
    val snapshots = mutableListOf<List<Int>>()
    var captured: MutableList<Int>? = null

    override fun put(key: Int, value: MutableList<Int>): MutableList<Int>? {
        snapshots.add(value.toList())
        captured = value
        if (fail) throw IllegalStateException("put-stop")
        value.add(99)
        return backing.put(key, value)
    }
}

private fun caseEdgeSequenceAssociateWithToRuntime() {
    val src = sequenceOf(1, 2, 3)
    val dest = mutableMapOf<Int, Int>()
    src.associateWithTo(dest) { it * it }
    println(dest[1])
    println(dest[2])
    println(dest[3])
}

private fun escapeSequenceValueGroupDestination(destination: MutableMap<Int, MutableList<String>>): Int {
    sequenceOf(1, 2).groupByTo(destination, { it }, { return it })
    return -1
}

private fun caseEdgeSequenceGroupByToRuntime() {
    val putProbe = SequenceKeyGroupByToPutProbe(false)
    val putResult = sequenceOf(1, 3).groupByTo(putProbe) { it % 2 }
    println("sequence key put=${putProbe.snapshots}:${putProbe[1]}:${putResult === putProbe}")
    val failingPutProbe = SequenceKeyGroupByToPutProbe(true)
    try {
        sequenceOf(1, 3).groupByTo(failingPutProbe) { it % 2 }
    } catch (error: IllegalStateException) {
        println("${error.message}:${failingPutProbe.snapshots}:${failingPutProbe.captured}")
    }
    val src = sequenceOf(1, 2, 3, 4, 5)
    val dest = mutableMapOf<String, MutableList<Int>>()
    src.groupByTo(dest) { if (it % 2 == 0) "even" else "odd" }
    println(dest["even"])
    println(dest["odd"])
    val transformedDestination = mutableMapOf<Int, MutableList<String>>(0 to mutableListOf("seed"))
    val transformTrace = mutableListOf<String>()
    val transformedResult = sequenceOf(1, 2, 3).groupByTo(transformedDestination, { it % 2 }, { value ->
        transformTrace.add("$value:${transformedDestination[value % 2]}")
        "v$value"
    })
    println("sequence groupByTo=$transformedDestination:${transformedResult === transformedDestination}:$transformTrace")
    val failedDestination = mutableMapOf<Int, MutableList<String>>()
    try {
        sequenceOf(1, 2).groupByTo(failedDestination, { it }, { throw IllegalStateException("value-stop") })
    } catch (error: IllegalStateException) {
        println("${error.message}:$failedDestination")
    }
    val escapedDestination = mutableMapOf<Int, MutableList<String>>()
    val escapedValue = escapeSequenceValueGroupDestination(escapedDestination)
    println("sequence escape=$escapedValue:$escapedDestination")
}

private fun caseEdgeSequenceMapToStringDestination() {
    val src = sequenceOf(1, 2, 3)
    val dest = mutableListOf("seed")
    val result = src.mapTo(dest) { it.toString() }
    println(result)
    println(dest)
}

private fun caseEdgeSequenceMapNotNullToStringDestination() {
    val src = sequenceOf(1, 2, 3, 4)
    val dest = mutableListOf("seed")
    val result = src.mapNotNullTo(dest) {
        if (it % 2 == 0) it.toString() else null
    }
    println(result)
    println(dest)
}

private fun caseEdgeSequenceMapIndexedToStringDestination() {
    val src = sequenceOf(10, 20, 30)
    val dest = mutableListOf("seed")
    val result = src.mapIndexedTo(dest) { index, value ->
        index.toString() + ":" + value.toString()
    }
    println(result)
    println(dest)
}

private fun caseEdgeSequenceFlatMapToRuntime() {
    val src = sequenceOf("a", "bc")
    val dest = mutableListOf("seed")
    val result = src.flatMapTo(dest) { value ->
        listOf(value, value + value)
    }
    println(result)
}

private fun caseEdgeSequenceMapIndexedNotNullToSameDestination() {
    val src = sequenceOf(10, 20, 30, 40)
    val dest = mutableListOf("seed")
    val result = src.mapIndexedNotNullTo(dest) { index, value ->
        if (index % 2 == 0) index.toString() + ":" + value.toString() else null
    }
    println(result === dest)
    println(result)
}

private fun caseEdgeSequenceFlatMapIndexedToRuntime() {
    val src = sequenceOf("a", "bc")
    val dest = mutableListOf("seed")
    val result = src.flatMapIndexedTo(dest) { index, value ->
        listOf(index.toString() + ":" + value, value + value)
    }
    println(result)
}

private fun case_sequence_destination_to() {
    val filterDestination = mutableListOf(99)
    println(sequenceOf(-2, -1, 0, 1, 2).filterTo(filterDestination) { it > 0 })

    val filterNotDestination = mutableListOf(99)
    println(sequenceOf(-2, -1, 0, 1, 2).filterNotTo(filterNotDestination) { it > 0 })

    val mapDestination = mutableListOf(99)
    println(sequenceOf(1, 2, 3).mapTo(mapDestination) { it * 10 })

    val mapNotNullDestination = mutableListOf(99)
    println(sequenceOf(1, 2, 3, 4).mapNotNullTo(mapNotNullDestination) { if (it % 2 == 0) it * 10 else null })

    val mapIndexedDestination = mutableListOf(99)
    println(sequenceOf(10, 20, 30).mapIndexedTo(mapIndexedDestination) { index, value -> index + value })

    val flatMapDestination = mutableListOf(99)
    println(sequenceOf(1, 2).flatMapTo(flatMapDestination) { listOf(it, it * 10) })

    val filterIndexedDestination = mutableListOf(99)
    println(sequenceOf(10, 20, 30, 40).filterIndexedTo(filterIndexedDestination) { index, value -> index % 2 == 0 || value == 40 })

    val mapIndexedNotNullDestination = mutableListOf(99)
    println(sequenceOf(1, 2, 3, 4).mapIndexedNotNullTo(mapIndexedNotNullDestination) { index, value -> if (index % 2 == 0) index + value else null })

    val flatMapIndexedDestination = mutableListOf(99)
    println(sequenceOf(1, 2).flatMapIndexedTo(flatMapIndexedDestination) { index, value -> listOf(index, value * 10) })

    val filterNotNullDestination = mutableListOf(99)
    val nonNull = sequenceOf<Int?>(1, null, 2, null).filterNotNullTo(filterNotNullDestination)
    println(nonNull)
    println(nonNull === filterNotNullDestination)

    val mixed: Sequence<Any?> = sequenceOf(1, "two", 3, null)
    val filterIsInstanceDestination = mutableListOf(0)
    val instances = mixed.filterIsInstanceTo<Int, MutableList<Int>>(filterIsInstanceDestination)
    println(instances)
    println(instances === filterIsInstanceDestination)
}

// KUU-1221: Explicit builder type arguments must survive a direct terminal chain.
private fun case_sequence_explicit_type_no_yield_associate_to() {
    val destination = mutableMapOf<Int, Int>()
    try {
        sequence<Int> { throw IllegalArgumentException("before yield") }
            .associateTo(destination) { it to it }
    } catch (error: IllegalArgumentException) {
        println(error.message)
    }
    println(destination)

    val emptyDestination = mutableMapOf<Int, Int>()
    println(sequence<Int> { }.associateTo(emptyDestination) { it to it })
    println(iterator<Int> { }.hasNext())
    try {
        val result: Int = iterator<Int> {
            throw IllegalArgumentException("before iterator yield")
        }.next()
        println(result)
    } catch (error: IllegalArgumentException) {
        println(error.message)
    }
}

private fun case_sequence_firstnotnullof() {
    val values = sequenceOf(1, 2, 3)

    println(values.firstNotNullOf { value ->
        if (value == 3) "three" else null
    })
    try {
        println(values.firstNotNullOf { value ->
            if (value == 9) "nine" else null
        })
    } catch (e: NoSuchElementException) {
        println("missing")
    }
}

private fun case_sequence_firstnotnullofornull() {
    val values = sequenceOf(1, 2, 3)

    println(values.firstNotNullOfOrNull { value ->
        if (value == 3) "three" else null
    } ?: "missing")
    println(values.firstNotNullOfOrNull { value ->
        if (value == 9) "nine" else null
    } ?: "missing")
}

var nonEdgeSequenceMapRuntimeCounter = 0

private fun caseSequenceMapRuntime() {
    val mapped = sequenceOf(1, 2, 3, 4)
        .map { nonEdgeSequenceMapRuntimeCounter++; it * 3 }

    println(mapped.take(2).toList())
    println(nonEdgeSequenceMapRuntimeCounter)
    println(mapped.toList())
}

var nonEdgeSequenceMapIndexedRuntimeCounter = 0

private fun caseSequenceMapIndexedRuntime() {
    val mapped = sequenceOf(10, 20, 30, 40)
        .mapIndexed { index, value -> nonEdgeSequenceMapIndexedRuntimeCounter++; index + value }

    println(mapped.take(2).toList())
    println(nonEdgeSequenceMapIndexedRuntimeCounter)
    println(mapped.toList())
}

private fun caseSequenceMapNotNullRuntime() {
    val mapped = sequenceOf(1, 2, 3, 4).mapNotNull {
        if (it % 2 == 0) it * 10 else null
    }
    println(mapped.toList())
}

var nonEdgeSequenceMapIndexedNotNullRuntimeCounter = 0

private fun caseSequenceMapIndexedNotNullRuntime() {
    val mapped = sequenceOf(10, 20, 30, 40)
        .mapIndexedNotNull { index, value ->
            nonEdgeSequenceMapIndexedNotNullRuntimeCounter++
            if (index % 2 == 0) index + value else null
        }

    println(mapped.take(1).toList())
    println(nonEdgeSequenceMapIndexedNotNullRuntimeCounter)
    println(mapped.toList())
}

private fun case_sequence_flatmap_indexed() {
    val iterableResult = sequenceOf(1, 2)
        .flatMapIndexed { index, value -> listOf(index, value * 10) }
        .toList()
    println(iterableResult)

    val sequenceResult = sequenceOf(1, 2)
        .flatMapIndexed { index, value -> sequenceOf(index + value, value * 100) }
        .toList()
    println(sequenceResult)

    val taken = sequenceOf(1, 2, 3)
        .flatMapIndexed { index, value -> sequenceOf(index, value) }
        .take(3)
        .toList()
    println(taken)

    println(emptySequence<Int>().flatMapIndexed { index, value -> listOf(index, value) }.toList())
}

private fun case_sequence_fold_reduce_indexed() {
    // foldIndexed: accumulate with index
    val foldResult = listOf(10, 20, 30)
        .asSequence()
        .foldIndexed(0) { index, acc, element -> acc + index * element }
    println(foldResult)  // 0*10 + 1*20 + 2*30 = 0 + 20 + 60 = 80

    // reduceIndexed: reduce with index
    val reduceResult = listOf(1, 2, 3, 4)
        .asSequence()
        .reduceIndexed { index, acc, element -> acc + index * element }
    println(reduceResult)  // 1 + 1*2 + 2*3 + 3*4 = 1 + 2 + 6 + 12 = 21

    // foldIndexed with string accumulation
    val words = listOf("a", "b", "c")
        .asSequence()
        .foldIndexed("") { index, acc, element -> acc + "$index:$element " }
    println(words)  // "0:a 1:b 2:c "
}

private fun case_sequence_indexed_zip() {
    val seq = sequenceOf(10, 20, 30, 40)

    seq.forEachIndexed { i, v -> println("$i:$v") }
    // 0:10
    // 1:20
    // 2:30
    // 3:40

    val pairs = sequenceOf(1, 2, 3, 4).zipWithNext().toList()
    println(pairs)  // [(1, 2), (2, 3), (3, 4)]

    val diffs = sequenceOf(1, 3, 6, 10).zipWithNext { a, b -> b - a }
    println(diffs.toList())  // [2, 3, 4]
}

class MyBuffer : Appendable {
    private val inner = StringBuilder()
    override fun append(value: Char): Appendable {
        inner.append(value)
        return this
    }
    override fun append(value: CharSequence?): Appendable {
        inner.append(value?.toString() ?: "null")
        return this
    }
    override fun append(value: CharSequence?, startIndex: Int, endIndex: Int): Appendable {
        inner.append(value?.toString()?.substring(startIndex, endIndex) ?: "null")
        return this
    }
    override fun toString(): String = inner.toString()
}

private fun caseMigratedSequenceJoinToDispatchesToUserAppendable() {
    val buffer = MyBuffer()
    val returned = sequenceOf(1, 2, 3).joinTo(buffer, "|", "<", ">")
    println(returned.toString())
    println(returned === buffer)
    val target: Appendable = buffer
    target.append('!')
    target.append("xyz", 1, 2)
    println(buffer.toString())
    val prefix = object : CharSequence {
        override val length: Int get() = 1
        override fun get(index: Int): Char {
            println("prefix")
            return '<'
        }
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence =
            "<".subSequence(startIndex, endIndex)
    }
    val observed = object : Sequence<Int> {
        override fun iterator(): Iterator<Int> {
            println("iterator")
            return sequenceOf(1, 2).iterator()
        }
    }
    println(observed.joinToString("|", prefix, ">"))
    println(observed.joinToString("|", prefix, ">") { "t:$it" })
    println(observed.joinTo(buffer, "|", prefix, ">") === buffer)
}

private fun case_sequence_join_to_ksp621() {
    val seq = sequenceOf(1, 2, 3, 4, 5)

    // joinTo (buffer) standalone: no prior diff case exercised Sequence.joinTo
    // directly, only joinToString.
    val plain = StringBuilder()
    seq.joinTo(plain, "|", "<", ">")
    println(plain)

    val defaulted = StringBuilder()
    sequenceOf("a", "b", "c").joinTo(defaulted)
    println(defaulted)

    val transformed = StringBuilder()
    seq.joinTo(transformed, "|", "<", ">", -1, "...") { (it * 10).toString() }
    println(transformed)

    // limit/truncated: Sequence previously had no such overloads at all.
    println(seq.joinToString("|", "<", ">", 3, "..."))
    println(seq.joinToString("|", "<", ">", 3, "...") { (it * 10).toString() })

    val limitedBuffer = StringBuilder()
    seq.joinTo(limitedBuffer, "|", "<", ">", 3, "...")
    println(limitedBuffer)

    val limitedTransformedBuffer = StringBuilder()
    seq.joinTo(limitedTransformedBuffer, "|", "<", ">", 3, "...") { (it * 10).toString() }
    println(limitedTransformedBuffer)

    // limit greater than the element count must not append the truncated marker.
    println(seq.joinToString("|", "<", ">", 10, "..."))

    // limit = 0 truncates immediately.
    println(seq.joinToString("|", "<", ">", 0, "..."))

    // Laziness: joinToString(limit=...) on an infinite sequence must short-circuit
    // instead of materializing the whole sequence first.
    val infinite = generateSequence(1) { it + 1 }
    println(infinite.joinToString(", ", "", "", 5, "..."))
}

private fun case_sequence_lazy() {
    // sequenceOf examples: filter/map chain, take, drop
    println(sequenceOf(1, 2, 3, 4, 5).filter { it > 2 }.map { it * 10 }.toList())
    println(sequenceOf(1, 2, 3, 4, 5).take(3).toList())
    println(sequenceOf(1, 2, 3, 4, 5).drop(2).toList())
    // asSequence from Iterable/List
    val result = listOf(1, 2, 3, 4, 5)
        .asSequence()
        .map { it * 2 }
        .filter { it > 4 }
        .toList()
    println(result)
    // generateSequence
    println(generateSequence(1) { if (it < 10) it * 2 else null }.toList())

    // STDLIB-HOF-022: Additional higher-order functions
    // filterNot
    println(sequenceOf(1, 2, 3, 4, 5).filterNot { it % 2 == 0 }.toList())
    // find and asIterable are KSP-442/443 and remain runtime-backed for now.

    // New lazy higher-order functions
    // mapNotNull
    println(sequenceOf(1, null, 3, null, 5).mapNotNull { it?.times(2) }.toList())
    // filterNotNull
    println(sequenceOf(1, null, 3, null, 5).filterNotNull().toList())
    // mapIndexed
    println(sequenceOf(10, 20, 30).mapIndexed { index, value -> index + value }.toList())
    // withIndex
    println(sequenceOf(10, 20, 30).withIndex().toList())
    // flatMap
    println(sequenceOf(1, 2).flatMap { listOf(it, it * 10) }.toList())

    // Test laziness with take
    println(sequenceOf(1, 2, 3, 4, 5).mapNotNull { it * 2 }.take(2).toList())
    println(sequenceOf(1, null, 3, null, 5).filterNotNull().take(1).toList())
    println(sequenceOf(10, 20, 30).mapIndexed { index, value -> index + value }.take(1).toList())
    println(sequenceOf(10, 20, 30).withIndex().take(1).toList())
    println(sequenceOf(1, 2).flatMap { listOf(it, it * 10) }.take(3).toList())
}

private fun case_sequence_minuselement() {
    val values = sequenceOf(1, 2, 3, 2)

    println(values.minusElement(2).toList())
    println(values.minusElement(9).toList())
    println(emptySequence<Int>().minusElement(1).toList())
}

private fun case_sequence_plus_minus_collection_inputs() {
    val values = sequenceOf(1, 2, 2)
    println(values.plus(sequenceOf(3)).toList())
    println(values.plus(listOf(3, 4)).toList())
    println(values.plus(arrayOf(3, 4)).toList())
    println(values.plus(3).toList())
    println(values.plusElement(3).toList())
    println(values.plus(setOf(3, 4)).toList())
    val namedArray: Sequence<Int> = values.plus(elements = arrayOf(3, 4))
    val iterable: Iterable<Int> = listOf(5, 6)
    val namedIterable: Sequence<Int> = values.plus(elements = iterable)
    val namedSequence: Sequence<Int> = values.plus(elements = sequenceOf(7, 8))
    println(namedArray.toList())
    println(namedIterable.toList())
    println(namedSequence.toList())
    println(values.plus(element = 9).toList())

    println(sequenceOf(1, 2, 2, 3).minus(2).toList())
    println(sequenceOf(1, 2, 2, 3).minusElement(2).toList())
    println(sequenceOf(1, 2, 2, 3).minus(elements = listOf(2)).toList())
    println(sequenceOf(1, 2, 2, 2, 3, 3).minus(listOf(2, 2, 3)).toList())
    println(sequenceOf(1, 2, 2, 3).minus(emptyList<Int>()).toList())
    println(sequenceOf(1, 2, 2, 3).minus(elements = arrayOf(2)).toList())
    println(sequenceOf(1, 2, 2, 3).minus(sequenceOf(2)).toList())
    println(sequenceOf(1, 2, 2, 3).minus(setOf(2)).toList())

    class One(private val value: Int) : AbstractList<Int>() {
        override val size: Int get() = 1
        override fun get(index: Int): Int = value
    }
    val custom: List<Int> = One(2)
    println((sequenceOf(1, 2, 3) - custom).toList())
    println((sequenceOf(1, 2, 3) + custom).toList())

    val sequenceRemovalTrace = mutableListOf<String>()
    var removedValue = 2
    val removalSource = Sequence {
        sequenceRemovalTrace.add("source-iterator")
        listOf(1, 2, 3).iterator()
    }
    val removalValues = Sequence {
        sequenceRemovalTrace.add("rhs-iterator:$removedValue")
        listOf(removedValue).iterator()
    }.onEach { sequenceRemovalTrace.add("rhs-next:$it") }
    val sequenceRemoval = removalSource.minus(elements = removalValues)
    println(sequenceRemovalTrace)
    println(sequenceRemoval.toList())
    removedValue = 3
    println(sequenceRemoval.toList())
    println(sequenceRemovalTrace)

    val consumedRemoval = removalSource.minus(elements = sequenceOf(2).constrainOnce())
    println(consumedRemoval.toList())
    try {
        consumedRemoval.iterator()
        println("unexpected")
    } catch (_: IllegalStateException) {
        println("rhs-consumed")
    }
    sequenceRemovalTrace.clear()
    val failingRemoval = removalSource.minus(elements = sequence<Int> {
        sequenceRemovalTrace.add("rhs-start")
        yield(2)
        sequenceRemovalTrace.add("rhs-failure")
        throw IllegalStateException("rhs")
    })
    try {
        failingRemoval.iterator()
        println("unexpected")
    } catch (error: IllegalStateException) {
        println(error.message)
    }
    println(sequenceRemovalTrace)
    sequenceRemovalTrace.clear()
    val failingSource = Sequence<Int> {
        sequenceRemovalTrace.add("source-failure")
        throw IllegalStateException("source")
    }.minus(elements = sequenceOf(2).onEach { sequenceRemovalTrace.add("rhs-next:$it") })
    try {
        failingSource.iterator()
        println("unexpected")
    } catch (error: IllegalStateException) {
        println(error.message)
    }
    println(sequenceRemovalTrace)

    println(sequenceOf<Int?>(null, 1, null, 2, 1).minus(elements = sequenceOf<Int?>(null, 1, 1)).toList())
    val emptyRemovalSource = sequenceOf(1).constrainOnce()
    val emptySequenceRemoval = emptyRemovalSource.minus(elements = emptySequence<Int>())
    println(emptySequenceRemoval === emptyRemovalSource)
    println(emptySequenceRemoval.toList())

    val sequenceEqualityTrace = mutableListOf<String>()
    class SequenceRemovalValue(val label: String, val accepts: Boolean) {
        override fun equals(other: Any?): Boolean {
            if (other !is SequenceRemovalValue) return false
            sequenceEqualityTrace.add("$label:${other.label}")
            return accepts
        }
        override fun hashCode(): Int = 0
    }
    val removalStored = SequenceRemovalValue("stored", false)
    val removalMatching = SequenceRemovalValue("matching", true)
    val removalNonmatching = SequenceRemovalValue("nonmatching", false)
    val asymmetricRemoval = sequenceOf(removalMatching, removalNonmatching)
        .minus(elements = sequenceOf(removalStored))
    println(asymmetricRemoval.map { it.label }.toList())
    println(sequenceEqualityTrace)

    // The selected element overload must not flatten collection-valued T.
    val nestedList: Sequence<List<Int>> = sequenceOf(listOf(1))
    println(nestedList.plus<List<Int>>(element = listOf(2, 3)).toList())
    val nestedArray: Sequence<Array<Int>> = sequenceOf(arrayOf(1))
    println(nestedArray.plus<Array<Int>>(element = arrayOf(2, 3)).map { it.toList() }.toList())
    val nestedSequence: Sequence<Sequence<Int>> = sequenceOf(sequenceOf(1))
    println(nestedSequence.plus<Sequence<Int>>(element = sequenceOf(2, 3)).map { it.toList() }.toList())
    val mapping = mapOf("key" to 1)
    println(sequenceOf(mapping).plus(mapping).toList())
    println(sequenceOf(mapping, mapping).minus(mapping).toList())
}

private fun case_sequence_reduce_indexed_or_null() {
    println(
        sequenceOf(1, 2, 3, 4)
            .reduceIndexedOrNull { index, acc, value -> acc + index * value }
    )

    println(
        emptySequence<Int>()
            .reduceIndexedOrNull { index, acc, value -> acc + index * value }
    )

    println(
        sequenceOf(42)
            .reduceIndexedOrNull { index, acc, value -> acc + index * value }
    )
}

private class IterableSequenceIteratorTracker : Iterable<Int> {
    var opens = 0
    var value = 1

    override fun iterator(): Iterator<Int> {
        opens += 1
        return listOf(value).iterator()
    }
}

private fun wrapTrackedIterableAsSequence(values: Iterable<Int>): Sequence<Int> = values.asSequence()

private fun caseIterableAsSequenceDefersIteratorOpening() {
    val tracker = IterableSequenceIteratorTracker()
    val sequence = wrapTrackedIterableAsSequence(tracker)
    println(tracker.opens)
    tracker.value = 2
    println(sequence.first())
    tracker.value = 3
    println(sequence.first())
    println(tracker.opens)

    val firstFailure = IllegalStateException("first open")
    val reusedFailure = IllegalStateException("already consumed")
    val once: Iterable<Int?> = object : Iterable<Int?> {
        private var attempts = 0
        override fun iterator(): Iterator<Int?> {
            attempts++
            if (attempts == 1) throw firstFailure
            if (attempts > 2) throw reusedFailure
            return listOf<Int?>(3, null, 1).iterator()
        }
    }
    val view: Sequence<Int?> = once.asSequence()
    try { view.iterator() } catch (e: IllegalStateException) { println(e === firstFailure) }
    println(view.toList())
    try { view.iterator() } catch (e: IllegalStateException) { println(e === reusedFailure) }
}

private fun caseSequenceAsSequenceLowering() {
    println(intArrayOf(1, 2, 3).asSequence().map { it * 2 }.toList())
    println(listOf(4, 5).asSequence().map { it * 2 }.toList())
    println(SourceIterable(listOf(6, 7)).asSequence().toList())
    println(SourceSequence(listOf(8, 9)).asSequence().toList())
    println(CustomAsSequence(listOf(10, 11)).asSequence())
}

class SourceIterable(private val values: List<Int>) : Iterable<Int> {
    override fun iterator(): Iterator<Int> = values.iterator()
}

class SourceSequence(private val values: List<Int>) : Sequence<Int> {
    override fun iterator(): Iterator<Int> = values.iterator()
}

class CustomAsSequence(private val values: List<Int>) {
    fun asSequence(): List<Int> = values.map { it + 100 }
}

private fun caseSequenceTakeDropRuntimePlan() {
    var pulls = 0
    val firstTwo = generateSequence(1) { value ->
        pulls += 1
        value + 1
    }.take(2)
    println("take-before:" + pulls)
    println(firstTwo.toList())
    println("take-after:" + pulls)

    println(generateSequence(1) { it + 1 }.drop(2).take(2).toList())

    val takeLimit = 4
    var takePredicateCalls = 0
    val takenWhile = generateSequence(1) { it + 1 }.takeWhile {
        takePredicateCalls += 1
        it < takeLimit
    }
    println("takeWhile-before:" + takePredicateCalls)
    println(takenWhile.toList())
    println("takeWhile-after:" + takePredicateCalls)

    val dropLimit = 4
    var dropPredicateCalls = 0
    val droppedWhile = generateSequence(1) { it + 1 }.dropWhile {
        dropPredicateCalls += 1
        it < dropLimit
    }.take(2)
    println("dropWhile-before:" + dropPredicateCalls)
    println(droppedWhile.toList())
    println("dropWhile-after:" + dropPredicateCalls)

    try {
        generateSequence(1) { it + 1 }.take(-1).toList()
    } catch (error: IllegalArgumentException) {
        println("take-negative:" + error.message)
    }
    try {
        generateSequence(1) { it + 1 }.drop(-1).toList()
    } catch (error: IllegalArgumentException) {
        println("drop-negative:" + error.message)
    }

    val takeFailure = IllegalStateException("take predicate")
    try {
        generateSequence(1) { it + 1 }.takeWhile {
            if (it == 2) throw takeFailure
            true
        }.toList()
    } catch (error: IllegalStateException) {
        println("takeWhile-exception:" + error.message)
    }

    val dropFailure = IllegalStateException("drop predicate")
    try {
        generateSequence(1) { it + 1 }.dropWhile {
            if (it == 2) throw dropFailure
            true
        }.toList()
    } catch (error: IllegalStateException) {
        println("dropWhile-exception:" + error.message)
    }
}

var sequenceTerminalPulls = 0
var sequenceTerminalVisits = 0

fun sequenceTerminalMeasured(): Sequence<Int> = sequence {
    sequenceTerminalPulls++
    yield(1)
    sequenceTerminalPulls++
    yield(2)
    sequenceTerminalPulls++
    yield(3)
}

fun sequenceTerminalReport(result: Boolean) {
    println("$result:$sequenceTerminalPulls:$sequenceTerminalVisits")
    sequenceTerminalPulls = 0
    sequenceTerminalVisits = 0
}

private fun caseSequenceNone(populated: Boolean) {
    var iterators = 0
    var checks = 0
    var pulls = 0
    val values: Sequence<Int> = object : Sequence<Int> {
        override fun iterator(): Iterator<Int> {
            iterators++
            return object : Iterator<Int> {
                private var available = populated
                override fun hasNext(): Boolean {
                    checks++
                    return available
                }
                override fun next(): Int {
                    pulls++
                    if (!available) throw NoSuchElementException()
                    available = false
                    return 7
                }
            }
        }
    }
    println(values.none())
    println(iterators)
    println(checks)
    println(pulls)
}

private fun caseSequenceLazyPredicates() {
    sequenceTerminalReport(sequenceTerminalMeasured().any())
    sequenceTerminalReport(sequenceTerminalMeasured().none())
    sequenceTerminalReport(sequenceTerminalMeasured().any { sequenceTerminalVisits++; it == 2 })
    sequenceTerminalReport(sequenceTerminalMeasured().all { sequenceTerminalVisits++; it == 1 })
    sequenceTerminalReport(sequenceTerminalMeasured().none { sequenceTerminalVisits++; it == 2 })
    sequenceTerminalReport(sequenceTerminalMeasured().none { sequenceTerminalVisits++; it == 5 })
    sequenceTerminalReport(emptySequence<Int>().any())
    sequenceTerminalReport(emptySequence<Int>().none())
    sequenceTerminalReport(emptySequence<Int>().all { sequenceTerminalVisits++; false })
    sequenceTerminalReport(emptySequence<Int>().any { sequenceTerminalVisits++; true })
    sequenceTerminalReport(emptySequence<Int>().none { sequenceTerminalVisits++; true })

    val effects = mutableListOf<String>()
    val measured = sequenceOf(1, 2, 3).map { effects.add("pull:$it"); it }
    println(measured.count { effects.add("test:$it"); it > 1 })
    println(effects)
    effects.clear()
    try {
        measured.count {
            effects.add("test:$it")
            if (it == 2) throw IllegalStateException("count predicate")
            true
        }
    } catch (failure: IllegalStateException) {
        println(failure.message)
    }
    println(effects)
}

private fun caseSequenceTerminalPlanner() {
    val empty = emptySequence<Int>()
    println(empty.firstOrNull() ?: -1)
    println(empty.lastOrNull() ?: -1)
    println(empty.singleOrNull() ?: -1)
    try { empty.first() } catch (e: NoSuchElementException) { println("empty-first") }
    try { empty.last() } catch (e: NoSuchElementException) { println("empty-last") }
    try { empty.single() } catch (e: NoSuchElementException) { println("empty-single") }

    val one = sequenceOf(4)
    println(one.single())
    println(one.singleOrNull())

    val multiple = sequenceOf(1, 2, 3)
    println(multiple.first())
    println(multiple.firstOrNull())
    println(multiple.last())
    println(multiple.lastOrNull())
    println(multiple.singleOrNull() ?: -1)
    try { multiple.single() } catch (e: IllegalArgumentException) { println("multiple-single") }

    val source = Sequence { listOf(7, 8).iterator() }
    println(source.first())
    println(source.last())
    println(source.singleOrNull() ?: -1)
}

private fun case_sequence_registration_source_backed() {
    val missing: Sequence<Int>? = null
    val present: Sequence<Int>? = sequenceOf(1, 2)
    println(missing.orEmpty().toList())
    println(present.orEmpty().toList())

    val iterator = sequenceOf(3, 4).iterator()
    println(iterator.next())
}

class StringBackedIntSequence(private val source: String) : Sequence<Int> {
    override fun iterator(): Iterator<Int> {
        val capturedSource = source
        return object : Iterator<Int> {
            private var index = 0

            override fun hasNext(): Boolean = index < capturedSource.length

            override fun next(): Int {
                val value = index + 1
                index++
                return value
            }
        }
    }
}

private fun caseStringBackedIntSequence() {
    println(StringBackedIntSequence("abc").toList())
}

private fun case_sequence_require_no_nulls() {
    val cleaned = sequenceOf(1, 2, 3).requireNoNulls().toList()
    println(cleaned)

    val nullable = sequenceOf(1, null, 3).requireNoNulls()
    println(nullable.take(1).toList())

    try {
        println(nullable.toList())
    } catch (e: IllegalArgumentException) {
        println("caught")
    }
}

private fun case_sequence_running_fold_indexed() {
    val weighted = sequenceOf(1, 2, 3, 4)
        .runningFoldIndexed(100) { index, acc, value -> acc + index * value }
        .toList()
    println(weighted)

    val scanned = sequenceOf("a", "bb", "ccc")
        .scanIndexed(0) { index, acc, value -> acc + index + value.length }
        .toList()
    println(scanned)

    val empty = emptySequence<Int>()
        .runningFoldIndexed(7) { index, acc, value -> acc + index + value }
        .toList()
    println(empty)
}

private fun case_sequence_scan() {
    val totals = sequenceOf(1, 2, 3)
        .scan(10) { acc, value -> acc + value }
        .toList()
    println(totals)

    val lengths = sequenceOf("a", "bb", "ccc")
        .scan(0) { acc, value -> acc + value.length }
        .toList()
    println(lengths)

    val empty = emptySequence<Int>()
        .scan(7) { acc, value -> acc + value }
        .toList()
    println(empty)
}

// KUU-1073: infer T = Int from a callback returning Int? with T : Any.
private fun case_migrated_nullable_generate_sequence_lambda_inference() {
    val b = generateSequence { if (true) 1 else null }
    println(b.take(3).toList())
    var i = 0
    val c = generateSequence { i = i + 1; if (i <= 3) i else null }
    println(c.toList())
    println(generateSequence { 1 as Int? }.take(2).toList())
}

// KUU-1325: seeded callbacks receive the previous value and null ends traversal.
fun sequenceLazy2_nextValue(value: Int): Int? = if (value < 8) value * 2 else null

private fun case_migrated_seeded_generate_sequence_callback_values() {
    println(generateSequence(0) { it + 1 }.take(3).toList())
    val iterator = generateSequence(1) { it + 1 }.iterator()
    println(iterator.next())
    println(iterator.next())
    println(generateSequence(5) { null }.firstOrNull())
    println(generateSequence(5) { null }.toList())
    println(generateSequence(1) { if (it < 8) it * 2 else null }.toList())
    println(generateSequence(1, ::sequenceLazy2_nextValue).toList())
    val step = 2
    val limit = 7
    val captured = generateSequence(1) { if (it < limit) it + step else null }
    println(captured.toList())
    println(captured.toList())
    println(generateSequence { 42 }.take(2).toList())
}

var sequenceLazy3_counter = 0

private fun case_migrated_sequence_filter_take_needed_elements() {
    val result = sequenceOf(1, 2, 3, 4, 5, 6)
        .filter { sequenceLazy3_counter++; it % 2 == 0 }
        .take(2)
        .toList()
    println(result)
    // filter checks 1,2,3,4 to find two even numbers; sequenceLazy3_counter must be <= 4
    println(sequenceLazy3_counter <= 4)
}

private fun case_migrated_sequence_filter_is_instance_matching_types() {
    val values: Sequence<Any> = sequenceOf(1, "two", 3)
    println(values.filterIsInstance<Int>().toList())
}

private fun case_migrated_sequence_as_sequence_keeps_surface() {
    val seq = sequenceOf(1, 2, 3).asSequence()
    println(seq.map { it + 1 }.toList())
}

private fun case_migrated_sequence_filter_not_null_elements() {
    val values = sequenceOf(1, null, 3)
    println(values.filterNotNull().toList())
}

private fun case_migrated_sequence_of_boxes_primitive_elements() {
    val mixed: Sequence<Any> = sequenceOf(1.5, "x", 2.5, 7L, true)
    println(mixed.filterIsInstance<Double>().toList())
    println(mixed.filterIsInstance<Long>().toList())
    println(mixed.filterIsInstance<Boolean>().toList())
    println(mixed.filterIsInstance<String>().toList())
}

private fun caseNonOverlappingTransformedWindowCursor() {
    for (size in listOf(1, 2, 3)) {
        for (step in listOf(size, size + 1, size + 3)) {
            for (partial in listOf(false, true)) {
                for (mode in listOf("normal", "empty", "alternate", "acquire", "initial-probe", "gap-probe", "gap-pull", "transform")) {
                    val trace = mutableListOf<String>()
                    val source = object : Sequence<Int?> {
                        override fun iterator(): Iterator<Int?> {
                            trace.add("source")
                            if (mode == "acquire") throw IllegalStateException("acquire")
                            return object : Iterator<Int?> {
                                var position = 0
                                var probes = 0
                                override fun hasNext(): Boolean {
                                    probes++
                                    trace.add("has:" + position + ":" + probes)
                                    if (mode == "initial-probe" && probes == 1 ||
                                        mode == "gap-probe" && probes == size + 2) {
                                        throw IllegalStateException("probe")
                                    }
                                    if (mode == "empty") return false
                                    if (mode == "alternate") return position < 5 && probes % 2 != 0
                                    return position < 5
                                }
                                override fun next(): Int? {
                                    val current = position++
                                    trace.add("next:" + current)
                                    if (mode == "gap-pull" && current == size) throw IllegalStateException("pull")
                                    if (current >= 5) throw NoSuchElementException()
                                    return if (current % 2 == 0) null else current
                                }
                            }
                        }
                    }
                    var callbacks = 0
                    val selected = source.windowed(size, step, partial) { window ->
                        callbacks++
                        trace.add("transform:" + callbacks + ":" + window.joinToString())
                        if (mode == "transform" && callbacks == 1) throw IllegalStateException("transform")
                        if (callbacks % 2 == 0) null else window.size
                    }
                    trace.add("selected")
                    try {
                        val cursor = selected.iterator()
                        trace.add("created")
                        for (op in "hhnhnnhhhnhnnh") {
                            try {
                                if (op == 'h') trace.add("has-result:" + cursor.hasNext())
                                else trace.add("next-result:" + cursor.next())
                            } catch (e: IllegalStateException) {
                                trace.add("failure:" + e.message)
                            } catch (e: NoSuchElementException) {
                                trace.add("end")
                            }
                        }
                    } catch (e: IllegalStateException) {
                        trace.add("creation:" + e.message)
                    }
                    println(trace.joinToString())
                }
            }
        }
    }
}

private fun caseSequenceFilterNotRuntime() {
    val values = sequenceOf(1, 2, 3, 4, 5)
    println(values.filterNot { value -> value % 2 == 0 }.toList())
}

private fun caseZipSharedCursorContract() {
    for (transformed in listOf(false, true)) {
        val trace = mutableListOf<String>()
        val left = ZipDirectProbe("L", 2, trace)
        val right = ZipDirectProbe("R", 2, trace)
        val selected = if (transformed) {
            left.zip(right) { a, b -> trace.add("T"); Pair(a, b) }
        } else left.zip(right)
        println(trace.joinToString())
        val first = selected.iterator()
        val second = selected.iterator()
        println(first.next())
        println(first.hasNext())
        println(second.next())
        println(first.next())
        println(second.next())
        println(first.hasNext())
        println(second.hasNext())
        println(trace.joinToString())
    }

    val nullableLeft = sequenceOf<Int?>(null, 4)
    val nullableRight = sequenceOf<Pair<Int, Int>?>(Pair(1, 2), null)
    val nested = nullableLeft.zip(nullableRight).iterator()
    println(nested.next())
    println(nested.next())
    val mapped = nullableLeft.zip(nullableRight) { a, b ->
        if (a == null) null else Pair(a, b)
    }.iterator()
    println(mapped.next())
    println(mapped.next())

    for (transformed in listOf(false, true)) {
        for (leftFails in listOf(false, true)) {
            val trace = mutableListOf<String>()
            val left = object : Sequence<Int> {
                override fun iterator(): Iterator<Int> {
                    trace.add("LI")
                    if (leftFails) throw IllegalStateException("left acquire")
                    return listOf(1).iterator()
                }
            }
            val right = object : Sequence<Int> {
                override fun iterator(): Iterator<Int> {
                    trace.add("RI")
                    throw IllegalStateException("right acquire")
                }
            }
            val selected = if (transformed) left.zip(right) { a, b -> Pair(a, b) } else left.zip(right)
            println(trace.joinToString())
            try { selected.iterator() }
            catch (e: IllegalStateException) { println(e.message) }
            println(trace.joinToString())
        }
    }
}

private fun caseSequenceFilterIsInstanceToRuntime() {
    val values: Sequence<Any> = sequenceOf(1, "two", 3)
    val destination = mutableListOf<Int>(0)
    val result = values.filterIsInstanceTo(destination)
    println(result)
    println(destination)
}

private fun caseDistinctSharedCursorContract() {
    val integers = sequenceOf(1, 2, 1, 3, 2)
    println(integers.distinct().toList())
    println(integers.distinctBy { it }.toList())
    val characters = sequenceOf('a', 'b', 'a', 'c', 'b')
    println(characters.distinct().toList())
    println(characters.distinctBy { it }.toList())

    for (selected in listOf(false, true)) {
        val trace = mutableListOf<String>()
        val source = object : Sequence<Int?> {
            override fun iterator(): Iterator<Int?> {
                trace.add("source")
                return object : Iterator<Int?> {
                    var index = 0
                    override fun hasNext(): Boolean {
                        trace.add("has:" + index)
                        return index < 4
                    }
                    override fun next(): Int? {
                        val current = index++
                        trace.add("next:" + current)
                        if (current >= 4) throw NoSuchElementException()
                        return if (current % 2 == 0) null else 7
                    }
                }
            }
        }
        val sequence = if (selected) source.distinctBy { item ->
            trace.add("selector:" + item)
            item
        } else source.distinct()
        println(trace.joinToString())
        val first = sequence.iterator()
        val second = sequence.iterator()
        println(first.hasNext())
        println(first.hasNext())
        println(second.next())
        println(first.next())
        println(second.next())
        println(first.next())
        println(first.hasNext())
        println(second.hasNext())
        println(trace.joinToString())
    }

    val trace = mutableListOf<String>()
    val projected = sequenceOf("alpha", "apple", "beta", "bravo", "cat").distinctBy { value ->
        trace.add(value)
        value[0]
    }.iterator()
    println(projected.hasNext())
    println(projected.hasNext())
    println(projected.next())
    println(projected.next())
    println(projected.next())
    println(projected.hasNext())
    println(trace.joinToString())
}

private fun caseSequenceFilterToRuntime() {
    val values = sequenceOf(1, 2, 3, 4, 5)
    val destination = mutableListOf<Int>(99)
    val result = values.filterTo(destination) { value -> value % 2 == 0 }
    println(result)
    println(destination)
}

private fun caseSequenceGroupByDelegationContract() {
    val trace = mutableListOf<String>()
    val source = sequenceOf<Int?>(1, null, 3, 2, null, 4).map { item ->
        trace.add("source:" + item)
        item
    }
    val grouped = source.groupBy { item ->
        trace.add("key:" + item)
        if (item == null) null else item % 2
    }
    println(grouped)
    println(trace.joinToString())
    trace.clear()
    val mapped = source.groupBy(
        keySelector = { item ->
            trace.add("key:" + item)
            if (item == null) null else item % 2
        },
        valueTransform = { item ->
            trace.add("value:" + item)
            if (item == null) null else item * 10
        }
    )
    println(mapped)
    println(trace.joinToString())
    trace.clear()
    try {
        source.groupBy(
            keySelector = { item ->
                trace.add("key:" + item)
                if (item == 3) throw IllegalStateException("key")
                item
            },
            valueTransform = { item ->
                trace.add("value:" + item)
                item
            }
        )
    } catch (e: IllegalStateException) { println(e.message) }
    println(trace.joinToString())
    trace.clear()
    try {
        source.groupBy(
            keySelector = { item ->
                trace.add("key:" + item)
                item
            },
            valueTransform = { item ->
                trace.add("value:" + item)
                if (item == null) throw IllegalStateException("value")
                item
            }
        )
    } catch (e: IllegalStateException) { println(e.message) }
    println(trace.joinToString())
    println(emptySequence<Int>().groupBy { it })
    println(emptySequence<Int>().groupBy({ it }, { it * 2 }))
}

private fun caseSequenceFilterNotToRuntime() {
    val values = sequenceOf(1, 2, 3, 4, 5)
    val destination = mutableListOf<Int>(99)
    val result = values.filterNotTo(destination) { value -> value % 2 == 0 }
    println(result)
    println(destination)
}

private fun caseSequenceOnEachSharedTransform() {
    for (mode in listOf("normal", "empty", "acquire", "probe", "pull", "action")) {
        val trace = mutableListOf<String>()
        var actions = 0
        val source = object : Sequence<Int?> {
            override fun iterator(): Iterator<Int?> {
                trace.add("source")
                if (mode == "acquire") throw IllegalStateException("acquire")
                return object : Iterator<Int?> {
                    var index = 0
                    var probes = 0
                    override fun hasNext(): Boolean {
                        probes++
                        trace.add("has:" + index + ":" + probes)
                        if (mode == "probe" && probes == 2) throw IllegalStateException("probe")
                        if (mode == "empty") return false
                        return index < 3
                    }
                    override fun next(): Int? {
                        val current = index++
                        trace.add("next:" + current)
                        if (mode == "pull" && current == 1) throw IllegalStateException("pull")
                        if (current >= 3 || mode == "empty") throw NoSuchElementException()
                        return if (current % 2 == 0) null else current
                    }
                }
            }
        }
        val selected = source.onEach { item ->
            actions++
            trace.add("action:" + item + ":" + actions)
            if (mode == "action" && actions == 1) throw IllegalStateException("action")
        }
        trace.add("selected")
        try {
            val cursor = selected.iterator()
            trace.add("created")
            for (op in "hhnhnnhhhnhnnh") {
                try {
                    if (op == 'h') trace.add("has-result:" + cursor.hasNext())
                    else trace.add("next-result:" + cursor.next())
                } catch (e: IllegalStateException) {
                    trace.add("failure:" + e.message)
                } catch (e: NoSuchElementException) {
                    trace.add("end")
                }
            }
        } catch (e: IllegalStateException) {
            trace.add("creation:" + e.message)
        }
        println(trace.joinToString())
    }
    val firstItem = Pair(3, 4)
    val secondItem = Pair(5, 6)
    val observed = mutableListOf<Pair<Int, Int>?>()
    val selected = sequenceOf<Pair<Int, Int>?>(firstItem, null, secondItem).onEach { item -> observed.add(item) }
    val first = selected.iterator()
    val second = selected.iterator()
    println(first.next() === firstItem)
    println(second.next() === firstItem)
    println(first.next() == null)
    println(first.next() === secondItem)
    println(observed[0] === firstItem)
    println(observed[2] == null)
    println(observed[3] === secondItem)
}

private fun case_sequence_scan_indexed() {
    val weighted = sequenceOf(1, 2, 3, 4)
        .scanIndexed(100) { index, acc, value -> acc + index * value }
        .toList()
    println(weighted)

    val lengths = sequenceOf("a", "bb", "ccc")
        .scanIndexed(0) { index, acc, value -> acc + index + value.length }
        .toList()
    println(lengths)

    val empty = emptySequence<Int>()
        .scanIndexed(7) { index, acc, value -> acc + index + value }
        .toList()
    println(empty)
}

private fun case_sequence_sumbydouble() {
    val values = sequenceOf(1, 2, 3)
    println(values.sumByDouble { value ->
        if (value == 2) 1.5 else 0.25
    })
    println(emptySequence<Int>().sumByDouble { 5.0 })
}

private fun caseFilterSharedCursorContract() {
    for (sendWhen in listOf(true, false)) {
        for (mode in listOf("normal", "empty", "acquire", "probe", "pull", "predicate")) {
            val trace = mutableListOf<String>()
            var predicateCalls = 0
            val source = object : Sequence<Int?> {
                override fun iterator(): Iterator<Int?> {
                    trace.add("source")
                    if (mode == "acquire") throw IllegalStateException("acquire")
                    return object : Iterator<Int?> {
                        var index = 0
                        var probes = 0
                        override fun hasNext(): Boolean {
                            probes++
                            trace.add("has:" + index + ":" + probes)
                            if (mode == "probe" && probes == 2) throw IllegalStateException("probe")
                            if (mode == "empty") return false
                            return index < 4
                        }
                        override fun next(): Int? {
                            val current = index++
                            trace.add("next:" + current)
                            if (mode == "pull" && current == 1) throw IllegalStateException("pull")
                            if (current >= 4) throw NoSuchElementException()
                            return if (current % 2 == 0) null else current
                        }
                    }
                }
            }
            val predicate: (Int?) -> Boolean = { item ->
                predicateCalls++
                trace.add("predicate:" + item + ":" + predicateCalls)
                if (mode == "predicate" && predicateCalls == 2) throw IllegalStateException("predicate")
                item == null
            }
            val selected = if (sendWhen) source.filter(predicate) else source.filterNot(predicate)
            trace.add("selected")
            try {
                val cursor = selected.iterator()
                trace.add("created")
                for (op in "hhnhnnhhhnhnnh") {
                    try {
                        if (op == 'h') trace.add("has-result:" + cursor.hasNext())
                        else trace.add("next-result:" + cursor.next())
                    } catch (e: IllegalStateException) {
                        trace.add("failure:" + e.message)
                    } catch (e: NoSuchElementException) {
                        trace.add("end")
                    }
                }
            } catch (e: IllegalStateException) {
                trace.add("creation:" + e.message)
            }
            println(trace.joinToString())
        }
    }
    var calls = 0
    val reusable = sequenceOf<Int?>(null, 1, null, 2).filterNot { item -> calls++; item == null }
    println(calls)
    val first = reusable.iterator()
    val second = reusable.iterator()
    println(first.next())
    println(second.next())
    println(first.next())
    println(second.next())
    println(calls)
}

private fun caseSequenceFilter() {
    val result = sequenceOf(1, 2, 3, 4, 5)
        .filter { value -> value % 2 == 0 }
        .toList()
    println(result)
}

private fun caseSequenceAverageDelegationContract() {
    println(sequenceOf(Byte.MIN_VALUE, Byte.MAX_VALUE).average())
    println(sequenceOf(Short.MIN_VALUE, Short.MAX_VALUE).average())
    println(sequenceOf(Int.MIN_VALUE, Int.MAX_VALUE).average())
    println(sequenceOf(Long.MIN_VALUE, Long.MAX_VALUE).average())
    println(sequenceOf(16777216.0f, 1.0f, -16777216.0f).average())
    println(sequenceOf(9007199254740992.0, 1.0, -9007199254740992.0).average())
    println(emptySequence<Byte>().average().isNaN())
    println(emptySequence<Short>().average().isNaN())
    println(emptySequence<Int>().average().isNaN())
    println(emptySequence<Long>().average().isNaN())
    println(emptySequence<Float>().average().isNaN())
    println(emptySequence<Double>().average().isNaN())
    println(sequenceOf(Float.NaN, 1.0f).average().isNaN())
    println(sequenceOf(Double.POSITIVE_INFINITY, Double.NEGATIVE_INFINITY).average().isNaN())
    println(sequenceOf(Float.POSITIVE_INFINITY).average())
    println(1.0 / sequenceOf(-0.0f).average())
    println(1.0 / sequenceOf(-0.0).average())

    for (mode in listOf("normal", "acquire", "probe", "pull")) {
        val trace = mutableListOf<String>()
        val source = object : Sequence<Int> {
            override fun iterator(): Iterator<Int> {
                trace.add("source")
                if (mode == "acquire") throw IllegalStateException("acquire")
                return object : Iterator<Int> {
                    var index = 0
                    override fun hasNext(): Boolean {
                        trace.add("has:" + index)
                        if (mode == "probe" && index == 1) throw IllegalStateException("probe")
                        return index < 3
                    }
                    override fun next(): Int {
                        val current = index++
                        trace.add("next:" + current)
                        if (mode == "pull" && current == 1) throw IllegalStateException("pull")
                        if (current >= 3) throw NoSuchElementException()
                        return current + 1
                    }
                }
            }
        }.constrainOnce()
        try { println(source.average()) }
        catch (e: IllegalStateException) { println(e.message) }
        try { println(source.average()) }
        catch (e: IllegalStateException) { println("once") }
        println(trace.joinToString())
    }
}

private fun caseSequenceFilterIndexed() {
    val result = sequenceOf(10, 20, 30, 40)
        .filterIndexed { index, value -> index % 2 == 0 || value > 30 }
        .toList()
    println(result)
}


private class PlusSequenceObserved(
    val label: String, val values: List<Int?>, val record: (String) -> Unit
) : Sequence<Int?> {
    override fun iterator(): Iterator<Int?> {
        record(label + ":iterator")
        return object : Iterator<Int?> {
            var index = 0
            override fun hasNext(): Boolean {
                record(label + ":has:" + index)
                return index < values.size
            }

            override fun next(): Int? {
                val current = index++
                record(label + ":next:" + current)
                if (current >= values.size) throw NoSuchElementException()
                return values[current]
            }
        }
    }
}

private fun casePlusSequenceDeferredCursor() {
    for (failAt in listOf("none", "L:iterator", "L:has:0", "L:next:0", "R:iterator", "R:has:0", "R:next:0")) {
        val trace = mutableListOf<String>()
        var failed = false
        val record: (String) -> Unit = { event ->
            trace.add(event)
            if (!failed && event == failAt) {
                failed = true
                throw IllegalStateException(event)
            }
        }
        val left: Sequence<Int?> = PlusSequenceObserved("L", listOf<Int?>(null, 1), record)
        val right: Sequence<Int?> = PlusSequenceObserved("R", listOf<Int?>(2, null), record)
        val combined: Sequence<Int?> = left.plus(right)
        trace.add("selected")
        try {
            val unused = combined.iterator()
            val cursor = combined.iterator()
            trace.add("created")
            for (op in "hhnhnnhhhnhnnh") {
                try {
                    if (op == 'h') trace.add("has-result:" + cursor.hasNext())
                    else trace.add("next-result:" + cursor.next())
                } catch (e: IllegalStateException) {
                    trace.add("failure:" + e.message)
                } catch (e: NoSuchElementException) {
                    trace.add("end")
                }
            }
            trace.add("other:" + unused.next())
        } catch (e: IllegalStateException) {
            trace.add("creation-or-other:" + e.message)
        }
        println(trace.joinToString())
    }
    val trace = mutableListOf<String>()
    val once: Sequence<Int?> = PlusSequenceObserved("once", listOf<Int?>(1)) { trace.add(it) }.constrainOnce()
    val repeated: Sequence<Int?> = once.plus(PlusSequenceObserved("right", listOf<Int?>(2)) { trace.add(it) })
    val unused = repeated.iterator()
    val cursor = repeated.iterator()
    println(trace.joinToString())
    println(cursor.next())
    try { println(unused.hasNext()) }
    catch (e: IllegalStateException) { println(e.message) }
    println(cursor.next())
    println(trace.joinToString())
}

private fun caseSequenceFilterIndexedTo() {
    val destination = mutableListOf(1)
    val result = sequenceOf(10, 20, 30, 40)
        .filterIndexedTo(destination) { index, value -> index % 2 == 0 || value > 30 }
    println(result)
    println(destination)
}

private fun case_sequence_sumof() {
    println(sequenceOf(1, 2, 3).sumOf { value -> if (value == 2) 10 else value })
    println(emptySequence<Int>().sumOf { value -> value * 10 })
    println(sequenceOf(-3, 5, -2).sumOf { value -> value * value })
}


private class PlusIterableProbe(
    val label: String, val values: List<Int?>, val record: (String) -> Unit
) : Iterable<Int?> {
    override fun iterator(): Iterator<Int?> {
        record(label + ":iterator")
        return object : Iterator<Int?> {
            var index = 0
            override fun hasNext(): Boolean {
                record(label + ":has:" + index)
                return index < values.size
            }

            override fun next(): Int? {
                val current = index++
                record(label + ":next:" + current)
                if (current >= values.size) throw NoSuchElementException()
                return values[current]
            }
        }
    }
}

private fun casePlusIterableDeferredCursor() {
    for (leftEmpty in listOf(false, true)) {
        for (failAt in listOf("none", "L:iterator", "L:has:0", "R:iterator", "R:has:0", "R:next:0")) {
            val trace = mutableListOf<String>()
            var failed = false
            val record: (String) -> Unit = { event ->
                trace.add(event)
                if (!failed && event == failAt) {
                    failed = true
                    throw IllegalStateException(event)
                }
            }
            val leftValues = if (leftEmpty) emptyList<Int?>() else listOf<Int?>(null, 1)
            val left = object : Sequence<Int?> {
                override fun iterator(): Iterator<Int?> = PlusIterableProbe("L", leftValues, record).iterator()
            }
            val right: Iterable<Int?> = PlusIterableProbe("R", listOf<Int?>(null, 3), record)
            val combined: Sequence<Int?> = left.plus(right)
            trace.add("selected")
            try {
                val unused = combined.iterator()
                val cursor = combined.iterator()
                trace.add("created")
                for (op in "hhnhnnhhhnhnnh") {
                    try {
                        if (op == 'h') trace.add("has-result:" + cursor.hasNext())
                        else trace.add("next-result:" + cursor.next())
                    } catch (e: IllegalStateException) {
                        trace.add("failure:" + e.message)
                    } catch (e: NoSuchElementException) {
                        trace.add("end")
                    }
                }
                trace.add("other:" + unused.next())
            } catch (e: IllegalStateException) {
                trace.add("creation-or-other:" + e.message)
            }
            println(trace.joinToString())
        }
    }
    val trace = mutableListOf<String>()
    var acquired = false
    val right = object : Iterable<Int?> {
        override fun iterator(): Iterator<Int?> {
            if (acquired) throw IllegalStateException("right already acquired")
            acquired = true
            return PlusIterableProbe("once", listOf<Int?>(2)) { trace.add(it) }.iterator()
        }
    }
    val combined: Sequence<Int?> = sequenceOf<Int?>(1).plus(right)
    val unused = combined.iterator()
    val cursor = combined.iterator()
    println(trace.joinToString())
    println(cursor.next())
    println(cursor.next())
    println(unused.next())
    try { println(unused.next()) }
    catch (e: IllegalStateException) { println(e.message) }
    println(trace.joinToString())
}

private fun case_sequence_tocollection() {
    val listDestination = mutableListOf(0)
    val listResult = sequenceOf(1, 2, 3).toCollection(listDestination)
    listResult.add(4)
    println(listDestination)

    val setDestination = mutableSetOf(10, 2)
    val setResult = sequenceOf(1, 2, 2, 3).toCollection(setDestination)
    setResult.add(4)
    println(setDestination)
}


private class PlusElementProbe(
    val trace: MutableList<String>, val failAt: String
) : Sequence<Int?> {
    var failed = false
    private fun record(event: String) {
        trace.add(event)
        if (!failed && event == failAt) {
            failed = true
            throw IllegalStateException(event)
        }
    }

    override fun iterator(): Iterator<Int?> {
        record("source")
        return object : Iterator<Int?> {
            var index = 0
            override fun hasNext(): Boolean {
                record("has:" + index)
                return index < 2
            }
            override fun next(): Int? {
                val current = index++
                record("next:" + current)
                if (current >= 2) throw NoSuchElementException()
                return if (current == 0) null else current
            }
        }
    }
}

private fun casePlusElementDeferredCursor() {
    for (failAt in listOf("none", "source", "has:0", "next:0", "has:2")) {
        val trace = mutableListOf<String>()
        val combined: Sequence<Int?> = PlusElementProbe(trace, failAt).plus<Int?>(element = null)
        trace.add("selected")
        try {
            val unused = combined.iterator()
            val cursor = combined.iterator()
            trace.add("created")
            for (op in "hhnhnnhhhnhn") {
                try {
                    if (op == 'h') trace.add("has-result:" + cursor.hasNext())
                    else trace.add("next-result:" + cursor.next())
                } catch (e: IllegalStateException) {
                    trace.add("failure:" + e.message)
                } catch (e: NoSuchElementException) {
                    trace.add("end")
                }
            }
            trace.add("other:" + unused.next())
        } catch (e: IllegalStateException) {
            trace.add("creation-or-other:" + e.message)
        }
        println(trace.joinToString())
    }
    val trace = mutableListOf<String>()
    val once: Sequence<Int?> = PlusElementProbe(trace, "none").constrainOnce()
    val combined: Sequence<Int?> = once.plus<Int?>(element = 7)
    val unused = combined.iterator()
    val cursor = combined.iterator()
    println(trace.joinToString())
    println(cursor.next())
    try { println(unused.hasNext()) }
    catch (e: IllegalStateException) { println(e.message) }
    println(cursor.next())
    println(cursor.next())
    println(cursor.hasNext())
    println(trace.joinToString())

    val nestedTrace = mutableListOf<String>()
    val nested: Sequence<Int?> = PlusElementProbe(nestedTrace, "none")
    val initial: Sequence<Sequence<Int?>> = sequenceOf(emptySequence<Int?>())
    val nestedCombined: Sequence<Sequence<Int?>> = initial.plus<Sequence<Int?>>(element = nested)
    val nestedCursor = nestedCombined.iterator()
    println(nestedCursor.next() === nested)
    println(nestedCursor.next() === nested)
    println(nestedCursor.hasNext())
    println(nestedTrace.joinToString())
}

private fun caseSequenceSharedHashSet() {
    val trace = mutableListOf<String>()
    val data = arrayOf<Int?>(3, 1, null, 3, 2)
    val source = object : Sequence<Int?> {
        override fun iterator(): Iterator<Int?> {
            trace.add("iterator")
            return object : Iterator<Int?> {
                var index = 0
                override fun hasNext(): Boolean {
                    trace.add("has:$index")
                    return index < data.size
                }
                override fun next(): Int? {
                    trace.add("pull:$index")
                    return data[index++]
                }
            }
        }
    }
    val values: HashSet<Int?> = source.toHashSet()
    println("${values.size}:${values.contains(null)}:${values.containsAll(listOf(1, 2, 3))}:$trace")
    println("${values.add(7)}:${values.add(3)}:${values.size}:${values.contains(7)}")
    val empty: HashSet<Int> = emptySequence<Int>().toHashSet()
    println("${empty.isEmpty()}:${empty.add(8)}:${empty.size}")
}


private fun casePlusArrayLiveCursor() {
    for (failAt in listOf("none", "L:iterator", "L:has:0", "L:next:0")) {
        val trace = mutableListOf<String>()
        var failed = false
        val record: (String) -> Unit = { event ->
            trace.add(event)
            if (!failed && event == failAt) {
                failed = true
                throw IllegalStateException(event)
            }
        }
        val left = object : Sequence<Int?> {
            override fun iterator(): Iterator<Int?> =
                PlusIterableProbe("L", listOf<Int?>(null, 1), record).iterator()
        }
        val array = arrayOf<Int?>(2, 3)
        val combined: Sequence<Int?> = left.plus<Int?>(elements = array)
        array[0] = 4
        trace.add("selected")
        try {
            val unused = combined.iterator()
            val cursor = combined.iterator()
            trace.add("created")
            var tick = 0
            for (op in "hhnhnnhhhnhnnh") {
                array[0] = if (tick % 2 == 0) null else tick
                array[1] = tick + 20
                tick++
                try {
                    if (op == 'h') trace.add("has-result:" + cursor.hasNext())
                    else trace.add("next-result:" + cursor.next())
                } catch (e: IllegalStateException) {
                    trace.add("failure:" + e.message)
                } catch (e: NoSuchElementException) {
                    trace.add("end")
                }
            }
            trace.add("other:" + unused.next())
            trace.add("other:" + unused.next())
            array[0] = 99
            trace.add("other-h:" + unused.hasNext())
            array[0] = 100
            trace.add("other:" + unused.next())
        } catch (e: IllegalStateException) {
            trace.add("creation-or-other:" + e.message)
        }
        println(trace.joinToString())
    }

    val nestedTrace = mutableListOf<String>()
    val first = object : Sequence<Int> {
        override fun iterator(): Iterator<Int> {
            nestedTrace.add("first")
            return listOf(1).iterator()
        }
    }
    val second = object : Sequence<Int> {
        override fun iterator(): Iterator<Int> {
            nestedTrace.add("second")
            return listOf(2).iterator()
        }
    }
    val array = arrayOf<Sequence<Int>>(first)
    val nested: Sequence<Sequence<Int>> = emptySequence<Sequence<Int>>().plus<Sequence<Int>>(elements = array)
    val cursor = nested.iterator()
    println(cursor.hasNext())
    array[0] = second
    println(cursor.next() === second)
    println(cursor.hasNext())
    println(nestedTrace.joinToString())
}

private fun case_sequence_tohashset() {
    val hashSet = sequenceOf(3, 1, 2, 1, 3).toHashSet()
    println(hashSet.size)
    println(hashSet.contains(3))
    println(hashSet.contains(99))
    hashSet.add(77)
    println(hashSet.contains(77))
}


private class SequenceToSetKey(val group: Int, val label: String) {
    override fun equals(other: Any?): Boolean =
        other is SequenceToSetKey && other.group == group
    override fun hashCode(): Int = group
}

private fun caseSequenceToSetCardinality() {
    val first = SequenceToSetKey(1, "first")
    val duplicate = SequenceToSetKey(1, "duplicate")
    val second = SequenceToSetKey(2, "second")
    for (values in listOf(
        emptyList<SequenceToSetKey?>(),
        listOf<SequenceToSetKey?>(null),
        listOf<SequenceToSetKey?>(null, null),
        listOf<SequenceToSetKey?>(first),
        listOf<SequenceToSetKey?>(first, duplicate),
        listOf<SequenceToSetKey?>(first, duplicate, second, null)
    )) {
        val trace = mutableListOf<String>()
        val source = object : Sequence<SequenceToSetKey?> {
            override fun iterator(): Iterator<SequenceToSetKey?> {
                trace.add("iterator")
                val upstream = values.iterator()
                return object : Iterator<SequenceToSetKey?> {
                    var index = 0
                    override fun hasNext(): Boolean {
                        trace.add("has:" + index)
                        return upstream.hasNext()
                    }
                    override fun next(): SequenceToSetKey? {
                        trace.add("next:" + index)
                        index++
                        return upstream.next()
                    }
                }
            }
        }
        val result = source.toSet()
        println(trace.joinToString())
        println(result.map { it?.label })
        println(result === emptySet<SequenceToSetKey?>())
        if (values.isNotEmpty()) println(result.first() === values[0])
        try {
            val cursor = result.iterator() as MutableIterator<SequenceToSetKey?>
            if (cursor.hasNext()) {
                cursor.next()
                cursor.remove()
                println("removed")
            } else {
                println("mutable empty iterator")
            }
        } catch (e: ClassCastException) {
            println("ClassCastException")
        } catch (e: UnsupportedOperationException) {
            println("UnsupportedOperationException")
        }
        println(result.map { it?.label })
        println(values.map { it?.label })
    }
}

private fun case_sequence_tosortedset() {
    val sortedSet = sequenceOf(3, 1, 2, 1, 3).toSortedSet()
    println(sortedSet)
    println(sortedSet.contains(1))
    println(sortedSet.contains(99))

    val empty = emptySequence<Int>().toSortedSet()
    println(empty)
}

private fun case_sequence_withindex() {
    val indexed = sequenceOf(10, 20, 30).withIndex().toList()
    println(indexed)

    val first = sequenceOf(10, 20, 30).withIndex().take(1).toList()
    println(first)

    val empty = emptySequence<Int>().withIndex().toList()
    println(empty)
}


private fun caseDistinctFailedHasNext() {
    for (selected in listOf(false, true)) {
        for (failAt in listOf("none", "source-h:0", "source-n:0", "source-h:2", "source-n:2", "selector:1")) {
            val trace = mutableListOf<String>()
            var failed = false
            val record: (String) -> Unit = { event ->
                trace.add(event)
                if (!failed && event == failAt) {
                    failed = true
                    throw IllegalStateException(event)
                }
            }
            val source = object : Sequence<Int?> {
                override fun iterator(): Iterator<Int?> {
                    record("source")
                    return object : Iterator<Int?> {
                        var index = 0
                        override fun hasNext(): Boolean {
                            record("source-h:" + index)
                            return index < 5
                        }

                        override fun next(): Int? {
                            val current = index++
                            record("source-n:" + current)
                            if (current >= 5) throw NoSuchElementException()
                            return if (current % 2 == 0) null else current % 2
                        }
                    }
                }
            }
            val sequence = if (selected) source.distinctBy { item ->
                record("selector:" + item)
                item
            } else source.distinct()
            val cursor = sequence.iterator()
            for (op in "hhnhhnnhnnh") {
                try {
                    if (op == 'h') trace.add("result-h:" + cursor.hasNext())
                    else trace.add("result-n:" + cursor.next())
                } catch (e: IllegalArgumentException) {
                    trace.add("failed-h:" + e.message)
                } catch (e: IllegalStateException) {
                    trace.add("first:" + e.message)
                } catch (e: NoSuchElementException) {
                    trace.add("end")
                }
            }
            println(trace.joinToString())
        }
    }
}

private fun caseSequenceTakeLastRuntime() {
    println(sequenceOf(1, 2, 3, 4).toList().takeLast(2))
    println(sequenceOf(1, 2).toList().takeLast(5))
    println(sequenceOf(1, 2).toList().takeLast(0))
    try {
        println(sequenceOf(1, 2).toList().takeLast(-1))
        println("missing-negative")
    } catch (e: IllegalArgumentException) {
        println("negative-takeLast")
    }
}

private fun caseNonOverlappingWindowCursor() {
    for (size in listOf(1, 2, 3)) {
        for (step in listOf(size, size + 1, size + 3)) {
            for (partial in listOf(false, true)) {
                for (mode in listOf("normal", "empty", "alternate", "acquire", "initial-probe", "gap-probe", "gap-pull")) {
                    val trace = mutableListOf<String>()
                    val source = object : Sequence<Int?> {
                        override fun iterator(): Iterator<Int?> {
                            trace.add("source")
                            if (mode == "acquire") throw IllegalStateException("acquire")
                            return object : Iterator<Int?> {
                                var position = 0
                                var probes = 0
                                override fun hasNext(): Boolean {
                                    probes++
                                    trace.add("has:" + position + ":" + probes)
                                    if (mode == "initial-probe" && probes == 1 ||
                                        mode == "gap-probe" && probes == size + 2) {
                                        throw IllegalStateException("probe")
                                    }
                                    if (mode == "empty") return false
                                    if (mode == "alternate") return position < 5 && probes % 2 != 0
                                    return position < 5
                                }

                                override fun next(): Int? {
                                    val current = position++
                                    trace.add("next:" + current)
                                    if (mode == "gap-pull" && current == size) throw IllegalStateException("pull")
                                    if (current >= 5) throw NoSuchElementException()
                                    return if (current % 2 == 0) null else current
                                }
                            }
                        }
                    }
                    val selected = source.windowed(size, step, partial)
                    trace.add("selected")
                    try {
                        val cursor = selected.iterator()
                        trace.add("created")
                        val retained = mutableListOf<List<Int?>>()
                        for (op in "hhnhnnhhhnhnnh") {
                            try {
                                if (op == 'h') trace.add("has-result:" + cursor.hasNext())
                                else {
                                    val window = cursor.next()
                                    retained.add(window)
                                    trace.add("next-result:" + window)
                                }
                            } catch (e: IllegalStateException) {
                                trace.add("failure:" + e.message)
                            } catch (e: NoSuchElementException) {
                                trace.add("end")
                            }
                        }
                        trace.add("retained:" + retained)
                    } catch (e: IllegalStateException) {
                        trace.add("creation:" + e.message)
                    }
                    println(trace.joinToString())
                }
            }
        }
    }
}

private fun caseSequenceTakeLastWhileRuntime() {
    println(sequenceOf(1, 3, 4, 2, 5, 6).toList().takeLastWhile { value -> value > 2 })
    println(sequenceOf(1, 2, 3).toList().takeLastWhile { value -> value > 10 })
    println(sequenceOf(4, 5, 6).toList().takeLastWhile { value -> value > 2 })
}

// KUU-1307: transforms escape into the window iterator's anonymous object.
fun nonEdgeCapturedSequenceWindows(bonus: Int): Sequence<Int> =
    sequenceOf(1, 2, 3).windowed(2, 1, false) { it.size + bonus }


private fun caseChunkedPlainObservedCursor() {
    for (size in listOf(1, 2, 4)) {
        for (mode in listOf("normal", "empty", "alternate", "acquire", "initial-probe", "later-probe", "pull")) {
            val trace = mutableListOf<String>()
            val source = object : Sequence<Int?> {
                override fun iterator(): Iterator<Int?> {
                    trace.add("source")
                    if (mode == "acquire") throw IllegalStateException("acquire")
                    return object : Iterator<Int?> {
                        var position = 0
                        var probes = 0
                        override fun hasNext(): Boolean {
                            probes++
                            trace.add("has:" + position + ":" + probes)
                            if (mode == "initial-probe" && probes == 1 ||
                                mode == "later-probe" && probes == 3) {
                                throw IllegalStateException("probe")
                            }
                            if (mode == "empty") return false
                            if (mode == "alternate") return position < 4 && probes % 2 != 0
                            return position < 4
                        }
                        override fun next(): Int? {
                            val current = position++
                            trace.add("next:" + current)
                            if (mode == "pull" && current == 1) throw IllegalStateException("pull")
                            if (current >= 4) throw NoSuchElementException()
                            return if (current % 2 == 0) null else current
                        }
                    }
                }
            }
            val selected = source.chunked(size)
            trace.add("selected")
            try {
                val cursor = selected.iterator()
                trace.add("created")
                val retained = mutableListOf<List<Int?>>()
                for (op in "hhnhnnhhhnhnnh") {
                    try {
                        if (op == 'h') trace.add("has-result:" + cursor.hasNext())
                        else {
                            val chunk = cursor.next()
                            retained.add(chunk)
                            trace.add("next-result:" + chunk)
                        }
                    } catch (e: IllegalStateException) {
                        trace.add("failure:" + e.message)
                    } catch (e: NoSuchElementException) {
                        trace.add("end")
                    }
                }
                trace.add("retained:" + retained)
            } catch (e: IllegalStateException) {
                trace.add("creation:" + e.message)
            }
            println(trace.joinToString())
        }
    }
}

private fun caseSequenceWindowedTransformCapture() {
    println(sequenceOf(1, 2, 3).windowed(2, 1, false) { it.size }.toList())
    println(sequenceOf(1, 2, 3).windowed(2) { it.size }.toList())
    println(sequenceOf(1, 2, 3).windowed(2, 1, true) { it.size }.toList())
    println(sequenceOf(1, 2, 3, 4, 5).windowed(2, 3, true) { it.sum() }.toList())
    println(nonEdgeCapturedSequenceWindows(10).toList())
    val label = "window"
    println(sequenceOf(1, 2, 3).windowed(2) { "$label:${it.size}" }.toList())
    println(emptySequence<Int>().windowed(2) { it.size }.toList())
    println(sequenceOf(1, 2, 3).windowed(2, 1, false).toList())
}


private class DropDirectProbe(
    val trace: MutableList<String>, val mode: String
) : Sequence<Int?> {
    override fun iterator(): Iterator<Int?> {
        trace.add("source")
        if (mode == "acquire") throw IllegalStateException("acquire")
        return object : Iterator<Int?> {
            var position = 0
            var probes = 0
            override fun hasNext(): Boolean {
                probes++
                trace.add("has:" + position + ":" + probes)
                if (mode == "probe" && probes == 1) throw IllegalStateException("probe")
                return when (mode) {
                    "false" -> false
                    "alternate" -> probes % 2 == 0 && position < 4
                    else -> position < 4
                }
            }
            override fun next(): Int? {
                val current = position++
                trace.add("next:" + current)
                if (mode == "pull" && current == 0) throw IllegalStateException("pull")
                if (current >= 4) throw NoSuchElementException()
                return if (current % 2 == 0) null else current
            }
        }
    }
}

private fun caseSequenceDropDirectCursor() {
    for (skip in listOf(-1, 0, 1, 2, 5)) {
        for (mode in listOf("normal", "acquire", "probe", "false", "alternate", "pull")) {
            val trace = mutableListOf<String>()
            try {
                val source = DropDirectProbe(trace, mode)
                val dropped = source.drop(skip)
                trace.add("same:" + (source === dropped))
                val iterator = dropped.iterator()
                trace.add("created")
                for (op in "hhnnhnhnnn") {
                    try {
                        if (op == 'h') trace.add("result-h:" + iterator.hasNext())
                        else trace.add("result-n:" + iterator.next())
                    } catch (e: IllegalStateException) {
                        trace.add("failure:" + e.message)
                    } catch (e: NoSuchElementException) {
                        trace.add("end")
                    }
                }
            } catch (e: IllegalArgumentException) {
                trace.add(e.message ?: "invalid")
            } catch (e: IllegalStateException) {
                trace.add("creation:" + e.message)
            }
            println(trace.joinToString())
        }
    }
}

private fun case_sequence_yieldall_range() {
    println(sequence { yieldAll(1..3) }.toList())
    println(sequence { yield(0); yieldAll(1..3) }.toList())
    println(sequence { yieldAll((1..3) as Iterable<Int>) }.toList())
    println(sequence { val range: IntRange = 1..3; yieldAll(range) }.toList())
    println(sequence { this.yieldAll(1..3) }.toList())
    println(sequence { yieldAll(1 until 4) }.toList())
    println(sequence { yieldAll(3 downTo 1) }.toList())
    println(sequence { yieldAll((1..5) step 2) }.toList())
    println(sequence { yieldAll(1L..3L) }.toList())
    println(sequence { yieldAll('a'..'c') }.toList())
    println(sequence { yieldAll(setOf(1, 2, 3)) }.toList())
}

private fun case_codegen_sequence_foreach_order() {
    sequenceOf(1, 2, 3).forEach { value -> println(value) }
}

private fun case_codegen_sequence_foreach_empty() {
    emptySequence<Int>().forEach { value -> println(value) }
    println("done")
}

private fun case_codegen_sequence_foreach_after_filter() {
    sequenceOf(1, 2, 3, 4, 5)
        .filter { value -> value % 2 == 0 }
        .forEach { value -> println(value) }
}

private fun caseMapNotNullSharedCursorContract() {
    for (mode in listOf("normal", "empty", "acquire", "probe", "pull", "transform", "all-null")) {
        val trace = mutableListOf<String>()
        var transforms = 0
        val source = object : Sequence<Int?> {
            override fun iterator(): Iterator<Int?> {
                trace.add("source")
                if (mode == "acquire") throw IllegalStateException("acquire")
                return object : Iterator<Int?> {
                    var index = 0
                    var probes = 0
                    override fun hasNext(): Boolean {
                        probes++
                        trace.add("has:" + index + ":" + probes)
                        if (mode == "probe" && probes == 2) throw IllegalStateException("probe")
                        if (mode == "empty") return false
                        return index < 5
                    }
                    override fun next(): Int? {
                        val current = index++
                        trace.add("next:" + current)
                        if (mode == "pull" && current == 1) throw IllegalStateException("pull")
                        if (current >= 5) throw NoSuchElementException()
                        return if (current % 2 == 0) null else current
                    }
                }
            }
        }
        val selected: Sequence<Int> = source.mapNotNull { item ->
            transforms++
            trace.add("transform:" + item + ":" + transforms)
            if (mode == "transform" && transforms == 2) throw IllegalStateException("transform")
            if (mode == "all-null" || item == null) null else item * 10
        }
        trace.add("selected")
        try {
            val cursor = selected.iterator()
            trace.add("created")
            for (op in "hhnhnnhhhnhnnh") {
                try {
                    if (op == 'h') trace.add("has-result:" + cursor.hasNext())
                    else trace.add("next-result:" + cursor.next())
                } catch (e: IllegalStateException) {
                    trace.add("failure:" + e.message)
                } catch (e: NoSuchElementException) {
                    trace.add("end")
                }
            }
        } catch (e: IllegalStateException) {
            trace.add("creation:" + e.message)
        }
        println(trace.joinToString())
    }
    println(sequenceOf(1, 2, 3).mapNotNull { value -> if (value == 2) null else if (value == 1) 'a' else 'c' }.toList())
    val item = Pair(7, 9)
    val other = Pair(1, 2)
    val mapped: Sequence<Pair<Int, Int>> = sequenceOf(0, 1, 2, 3).mapNotNull { value ->
        if (value == 1) item else if (value == 3) other else null
    }
    val first = mapped.iterator()
    val second = mapped.iterator()
    println(first.next() === item)
    println(second.next() === item)
    println(first.next() === other)
    println(first.hasNext())
    println(second.next() === other)
}

private fun caseArtifactArrayAsSequenceFilterIsInstanceSharedPath() {
    val values: Array<Any> = arrayOf(1, "two", 3)
    println(values.asSequence().filterIsInstance<Int>().toList())
    println(values.asSequence().filterIsInstance<String>().toList())

    val captured = values.asSequence()
    val first = captured.iterator()
    val second = captured.iterator()
    println(first.next())
    values[0] = "changed"
    println(second.next())
    println(first.next())
    values[1] = "updated"
    println(second.next())
}

private fun caseArtifactSequenceReduceSharedPath() {
    val seq = generateSequence(1) { if (it < 5) it + 1 else null }
    println(seq.reduce { acc, v -> acc + v })
    println(sequenceOf(1, 2, 3).reduce { acc, v -> acc + v })

    val words = sequenceOf("", "a", "b")
    println(words.reduce<Any, String> { acc, item -> if (item == "") acc else 42 }.toString())
    println(words.reduceOrNull<Any, String> { acc, item -> if (item == "") acc else 42 }.toString())
    println(words.reduceIndexed<Any, String> { i, acc, item -> if (item == "") acc else i }.toString())
    println(words.reduceIndexedOrNull<Any, String> { i, acc, item -> if (item == "") acc else i }.toString())
    println(emptySequence<String>().reduceOrNull<Any, String> { acc, item -> if (item == "") acc else 42 } == null)
    println(emptySequence<String>().reduceIndexedOrNull<Any, String> { i, acc, item -> if (item == "") acc else i } == null)

    fun scalarShadowedReduction() {
        val values = sequenceOf(1, 2, 3)
        fun Sequence<Int>.reduce(marker: Int): String = marker.toString()
        println(values.reduce { acc, item -> acc + item })
        println(values.reduce(7))
    }
    scalarShadowedReduction()
}

@JvmInline
value class TaggedValue(val value: Int)

object SameNameOwner {
    fun yield(value: Int): Int = value + 10
}

class InitialProbeFailure : Iterator<Int> {
    override fun hasNext(): Boolean { throw IllegalArgumentException("probe") }
    override fun next(): Int = 0
}

private fun caseMigratedSequenceBuilderRewrite() {
    println(sequence<Int> { yield(2); yield(3) }.toList())
    println(sequence<TaggedValue> { yield(TaggedValue(5)); yield(TaggedValue(6)) }.map { it.value }.toList())
    println(sequence<Int> { yield(SameNameOwner.yield(4)) }.toList())
    println(sequence<Int> {
        try {
            yieldAll(InitialProbeFailure())
        } catch (error: IllegalArgumentException) {
            yield(7)
        }
    }.toList())
}

private fun fixtureSequenceIndexOfFindsTheFirstOccurrence() {
    val values = sequenceOf(10, 20, 10, 30)
    println(values.indexOf(10))
    println(values.indexOf(20))
    println(values.indexOf(99))
}

private fun fixtureSequenceSingleRejectsInvalidCardinality() {
    try {
        sequenceOf(1, 2).single()
        println("missing-multiple")
    } catch (e: IllegalArgumentException) {
        println("multiple: IAE")
    } catch (e: NoSuchElementException) {
        println("multiple: NSE")
    } catch (e: Exception) {
        println("multiple: Exception")
    } catch (e: Throwable) {
        println("multiple: Throwable")
    }

    try {
        emptySequence<Int>().single()
        println("missing-empty")
    } catch (e: IllegalArgumentException) {
        println("empty: IAE")
    } catch (e: NoSuchElementException) {
        println("empty: NSE")
    } catch (e: Exception) {
        println("empty: Exception")
    } catch (e: Throwable) {
        println("empty: Throwable")
    }
}

private fun fixtureSequencePlusMinusChooseCollectionAndElementOverloads() {
    println(sequenceOf(1, 2, 2, 3).plus(sequenceOf(4)).toList())
    println(sequenceOf(1, 2, 2, 3).plus(listOf(4)).toList())
    println(sequenceOf(1, 2, 2, 3).plus(arrayOf(4)).toList())
    println(sequenceOf(1, 2, 2, 3).plus(4).toList())
    println(sequenceOf(1, 2, 2, 3).plusElement(4).toList())
    println(sequenceOf(1, 2, 2, 3).plus(setOf(4)).toList())


}

private fun caseFixtureSequencesTerminalAndCollectionOperations() {
    fixtureSequenceIndexOfFindsTheFirstOccurrence()
    fixtureSequenceSingleRejectsInvalidCardinality()
    fixtureSequencePlusMinusChooseCollectionAndElementOverloads()
}

private fun caseSharedSequenceReifiedFilter() {
    val values: List<Any?> = listOf("a", 1, null, "b", 2L, true)
    println(values.asSequence().filterIsInstance<String>().toList())
    println(values.asSequence().filterIsInstance<Number>().toList())
    println(values.asSequence().filterIsInstance<String?>().toList())
    println(emptySequence<Any>().filterIsInstance<String>().toList())
    val track = mutableListOf<Any?>()
    val filtered = values.asSequence().map { value -> track.add(value); value }.filterIsInstance<String>()
    println(track)
    println(filtered.take(1).toList())
    println(track)
    println(filtered.toList())
    println(track)
}

private open class SequenceNaturalRank(val rank: Int, val label: String) : Comparable<SequenceNaturalRank> {
    override fun compareTo(other: SequenceNaturalRank): Int = rank.compareTo(other.rank)
    override fun toString(): String = label
}

private class SequenceNaturalChild(rank: Int, label: String) : SequenceNaturalRank(rank, label)

private fun caseFilterNotNullSharedCursorContract() {
    for (mode in listOf("normal", "empty", "all-null", "acquire", "probe", "pull")) {
        val trace = mutableListOf<String>()
        val source = object : Sequence<Int?> {
            override fun iterator(): Iterator<Int?> {
                trace.add("source")
                if (mode == "acquire") throw IllegalStateException("acquire")
                return object : Iterator<Int?> {
                    var index = 0
                    var probes = 0
                    override fun hasNext(): Boolean {
                        probes++
                        trace.add("has:" + index + ":" + probes)
                        if (mode == "probe" && probes == 2) throw IllegalStateException("probe")
                        if (mode == "empty") return false
                        return index < 5
                    }
                    override fun next(): Int? {
                        val current = index++
                        trace.add("next:" + current)
                        if (mode == "pull" && current == 1) throw IllegalStateException("pull")
                        if (current >= 5) throw NoSuchElementException()
                        return if (mode == "all-null" || current % 2 == 0) null else current
                    }
                }
            }
        }
        val selected: Sequence<Int> = source.filterNotNull<Int>()
        trace.add("selected")
        try {
            val cursor = selected.iterator()
            trace.add("created")
            for (op in "hhnhnnhhhnhnnh") {
                try {
                    if (op == 'h') trace.add("has-result:" + cursor.hasNext())
                    else trace.add("next-result:" + cursor.next())
                } catch (e: IllegalStateException) {
                    trace.add("failure:" + e.message)
                } catch (e: NoSuchElementException) {
                    trace.add("end")
                }
            }
        } catch (e: IllegalStateException) {
            trace.add("creation:" + e.message)
        }
        println(trace.joinToString())
    }
    println(sequenceOf<Char?>(null, 'x', null, 'y').filterNotNull().toList())
    println(sequenceOf<Int?>(null, null).filterNotNull().toList())
    val item = Pair(7, 9)
    val other = Pair(1, 2)
    val nonNull: Sequence<Pair<Int, Int>> = sequenceOf<Pair<Int, Int>?>(null, item, null, other).filterNotNull()
    val first = nonNull.iterator()
    val second = nonNull.iterator()
    println(first.next() === item)
    println(second.next() === item)
    println(first.next() === other)
    println(first.hasNext())
    println(second.next() === other)
}

private fun caseSequenceSharedNaturalSortedSet() {
    val source = sequenceOf(SequenceNaturalChild(2, "two"), SequenceNaturalChild(1, "one"),
        SequenceNaturalChild(2, "duplicate"), SequenceNaturalChild(3, "three"))
    val values: java.util.SortedSet<SequenceNaturalChild> = source.toSortedSet()
    println(values.map { it.label })
    println("${values.add(SequenceNaturalChild(0, "zero"))}:${values.add(SequenceNaturalChild(2, "other"))}:${values.size}")
    println(values.map { it.label })
    println("${values.first().label}:${values.last().label}:${values.comparator() == null}")
    val empty: java.util.SortedSet<Int> = emptySequence<Int>().toSortedSet()
    println("${empty.isEmpty()}:${empty.add(4)}:${empty.first()}")
}

private class SequenceFailureRank(val rank: Int) : Comparable<SequenceFailureRank> {
    override fun compareTo(other: SequenceFailureRank): Int {
        if (rank == 2 || other.rank == 2) throw IllegalStateException("stop")
        return rank.compareTo(other.rank)
    }
}

private fun caseSequenceNaturalSortedFailure() {
    var pulls = 0
    val source = object : Sequence<SequenceFailureRank> {
        override fun iterator(): Iterator<SequenceFailureRank> = object : Iterator<SequenceFailureRank> {
            override fun hasNext(): Boolean = pulls < 3
            override fun next(): SequenceFailureRank { pulls += 1; return SequenceFailureRank(pulls) }
        }
    }
    try {
        source.toSortedSet()
        println("unexpected")
    } catch (e: IllegalStateException) {
        println("${e.message}:$pulls")
    }
}


fun main() {
    println("[distinct_failed_hasnext]")
    caseDistinctFailedHasNext()
    println("[shared_sequence_reified_filter]")
    caseSharedSequenceReifiedFilter()
    println("[checked_sequence_materializers]")
    caseCheckedSequenceMaterializers()
    println("[sequence_shared_natural_sorted_set]")
    caseSequenceSharedNaturalSortedSet()
    caseSequenceNaturalSortedFailure()
    println("[sequences_terminal_and_collection_operations]")
    caseFixtureSequencesTerminalAndCollectionOperations()
    println("[migrated_sequence_builder_rewrite]")
    caseMigratedSequenceBuilderRewrite()

    println("[sequence_drop_direct_cursor]")
    caseSequenceDropDirectCursor()
    println("[artifact_array_as_sequence_filter]")
    caseArtifactArrayAsSequenceFilterIsInstanceSharedPath()
    println("[zip_direct_next]")
    caseZipDirectNext()
    println("[artifact_sequence_reduce]")
    caseArtifactSequenceReduceSharedPath()
    println("[SequenceConversionsAfterSorting]")
    caseSequenceConversionsAfterSorting()
    println("[sequence_comparator_sort_replay]")
    caseSequenceComparatorSortReplay()
    println("[sequence_selector_sort_replay]")
    caseSequenceSelectorSortReplay()
    println("[sequence_selector_sort_nullable]")
    caseSequenceSelectorSortNullable()
    println("[sequence_selector_sort_contract]")
    caseSequenceSelectorSortContract()
    println("[sequence_selector_sort_shadow]")
    caseSequenceSelectorSortShadow()
    println("[indexed_observation_retries]")
    caseIndexedObservationRetries()
    println("[SequenceIdentityLazyIterator]")
    caseSequenceIdentityLazyIterator()
    println("[indexed_lookahead_retries]")
    caseIndexedLookaheadRetries()
    println("[SequenceAsIterableConsumer]")
    caseSequenceAsIterableConsumer()
    println("[sequence_take_direct_next]")
    caseSequenceTakeDirectNext()
    println("[ConstrainOnce]")
    caseConstrainOnce()
    println("[require_nonnull_description]")
    caseRequireNoNullsDescription()
    println("[SequenceAnyShortCircuit]")
    caseSequenceAnyShortCircuit()
    println("[flatmap_observed_inner_cache]")
    caseFlatMapObservedInnerCache()
    println("[SequenceAllShortCircuit]")
    caseSequenceAllShortCircuit()
    println("[flatten_observed_child_cache]")
    caseFlattenObservedChildCache()
    println("[sequence_plus_source_children]")
    caseSequencePlusSourceChildren()
    println("[SequenceFindShortCircuit]")
    caseSequenceFindShortCircuit()
    println("[SequenceFindLastRuntime]")
    caseSequenceFindLastRuntime()
    println("[generate_sequence_char]")
    caseGenerateSequenceChar()
    println("[SequenceFlatMapLazy]")
    caseSequenceFlatMapLazy()
    println("[flatmap_indexed_coroutine_states]")
    caseFlatMapIndexedCoroutineStates()
    println("[generate_sequence_double]")
    caseGenerateSequenceDouble()
    println("[generate_sequence_int]")
    caseGenerateSequenceInt()
    println("[generate_sequence_zero]")
    caseGenerateSequenceZero()
    println("[generate_sequence_enum]")
    caseGenerateSequenceEnum()
    println("[generate_sequence_no_arg]")
    caseGenerateSequenceNoArg()
    println("[SequenceAsIterableToList]")
    caseSequenceAsIterableToList()
    println("[sequence_builder_primitives]")
    caseSequenceBuilderPrimitives()
    println("[for_in_generic_object_expression_sequence_execution]")
    caseForInGenericObjectExpressionSequenceExecution()
    println("[sequence_to_map_empty_factory]")
    caseSequenceToMapEmptyFactory()
    println("[stdlib_kotlin_collections_Sequence_n]")
    case_stdlib_kotlin_collections_Sequence_n()
    println("[SequenceDistinct]")
    caseSequenceDistinct()
    println("[SequenceDistinctBy]")
    caseSequenceDistinctBy()
    println("[distinct_shared_cursor_contract]")
    caseDistinctSharedCursorContract()
    println("[SequenceZip]")
    caseSequenceZip()
    println("[zip_with_next_deferred_failures]")
    caseZipWithNextDeferredFailures()
    println("[SequenceDrop]")
    caseSequenceDrop()
    println("[SequenceElementAtOrElse]")
    caseSequenceElementAtOrElse()
    println("[SequenceDropWhile]")
    caseSequenceDropWhile()
    println("[SequenceElementAtOrNull]")
    caseSequenceElementAtOrNull()
    println("[SequenceElementAt]")
    caseSequenceElementAt()
    println("[sequence_to_map_one_shot_runtime]")
    caseSequenceToMapOneShotRuntime()
    println("[sequence_to_map_exception_runtime]")
    caseSequenceToMapExceptionRuntime()
    println("[object_literal_iterator_mutates_outer_receiver_properties]")
    caseObjectLiteralIteratorMutatesOuterReceiverProperties()
    println("[sequence_foreach_order]")
    case_codegen_sequence_foreach_order()
    println("[migrated_nullable_generate_sequence_lambda_inference]")
    case_migrated_nullable_generate_sequence_lambda_inference()
    println("[migrated_seeded_generate_sequence_callback_values]")
    case_migrated_seeded_generate_sequence_callback_values()
    println("[migrated_sequence_filter_take_needed_elements]")
    case_migrated_sequence_filter_take_needed_elements()
    println("[migrated_sequence_filter_is_instance_matching_types]")
    case_migrated_sequence_filter_is_instance_matching_types()
    println("[migrated_sequence_as_sequence_keeps_surface]")
    case_migrated_sequence_as_sequence_keeps_surface()
    println("[migrated_sequence_filter_not_null_elements]")
    case_migrated_sequence_filter_not_null_elements()
    println("[migrated_sequence_of_boxes_primitive_elements]")
    case_migrated_sequence_of_boxes_primitive_elements()
    println("[SequenceFilterNotRuntime]")
    caseSequenceFilterNotRuntime()
    println("[SequenceFilterIsInstanceToRuntime]")
    caseSequenceFilterIsInstanceToRuntime()
    println("[zip_shared_cursor_contract]")
    caseZipSharedCursorContract()
    println("[SequenceFilterToRuntime]")
    caseSequenceFilterToRuntime()
    println("[filter_shared_cursor_contract]")
    caseFilterSharedCursorContract()
    println("[SequenceFilterNotToRuntime]")
    caseSequenceFilterNotToRuntime()
    println("[sequence_groupby_delegation_contract]")
    caseSequenceGroupByDelegationContract()
    println("[sequence_foreach_empty]")
    case_codegen_sequence_foreach_empty()
    println("[sequence_foreach_after_filter]")
    case_codegen_sequence_foreach_after_filter()

    println("[sequence_capture_laziness] ${caseSequenceCaptureAndLaziness()}")
    println("[sequence_short_circuit] ${caseSequenceShortCircuit()}")
    println("[sequence_first_predicate] ${caseSequenceFirstPredicate()}")
    println("[migrated_sequence_last_index_of_returns_final_matching_index_or_minus_one]")
    caseMigratedSequenceLastIndexOfReturnsFinalMatchingIndexOrMinusOne()
    println("[migrated_sequence_last_or_null_returns_last_element_or_null]")
    caseMigratedSequenceLastOrNullReturnsLastElementOrNull()
    println("[migrated_sequence_last_returns_final_element]")
    caseMigratedSequenceLastReturnsFinalElement()
    println("[yield_all_laziness] ${caseYieldAllLaziness()}")

    println("[sequence_destination_to]")
    case_sequence_destination_to()
    println("[edge_sequence_partition]")
    caseEdgeSequencePartition()
    println("[edge_sequence_none_overloads]")
    caseEdgeSequenceNoneOverloads()
    println("[edge_sequence_plus]")
    caseEdgeSequencePlus()
    println("[edge_sequence_contains]")
    caseEdgeSequenceContains()
    println("[edge_sequence_reduce_or_null]")
    caseEdgeSequenceReduceOrNull()
    println("[edge_sequence_sum_of_selector_exception]")
    caseEdgeSequenceSumOfSelectorException()
    println("[edge_sequence_minus]")
    caseEdgeSequenceMinus()
    println("[sequence_minus_array_live]")
    caseSequenceMinusArrayLive()
    println("[sequence_minus_implicit_receiver]")
    caseSequenceMinusImplicitReceiver()
    println("[edge_source_seq_terminal_hof]")
    caseEdgeSourceSeqTerminalHof()
    println("[edge_sequence_running_reduce_indexed]")
    caseEdgeSequenceRunningReduceIndexed()
    caseSequenceRunningReduceLaziness()
    println("[edge_sequence_to_collection_edge_cases]")
    caseEdgeSequenceToCollectionEdgeCases()
    println("[sequence_to_collection_interleaved]")
    caseSequenceSharedToCollection()
    println("[native_retain_empty_dispatch]")
    caseNativeRetainEmptyDispatch()
    println("[edge_sequence_flat_map_indexed_edge_cases]")
    caseEdgeSequenceFlatMapIndexedEdgeCases()
    println("[edge_sequence_zip_with_next_transform]")
    caseEdgeSequenceZipWithNextTransform()
    println("[sequence_nullable_transform_ready_slots]")
    caseSequenceNullableTransformReadySlots()
    println("[edge_sequence_on_each_indexed]")
    caseEdgeSequenceOnEachIndexed()
    println("[edge_sequence_on_each]")
    caseEdgeSequenceOnEach()
    println("[edge_sequence_plus_element]")
    caseEdgeSequencePlusElement()
    println("[edge_sequence_min_of_or_null]")
    caseEdgeSequenceMinOfOrNull()
    println("[edge_sequence_max_runtime]")
    caseEdgeSequenceMaxRuntime()
    println("[edge_sequence_max_of_or_null]")
    caseEdgeSequenceMaxOfOrNull()
    println("[edge_sequence_min_or_null]")
    caseEdgeSequenceMinOrNull()
    println("[edge_sequence_max_by_or_null_runtime]")
    caseEdgeSequenceMaxByOrNullRuntime()
    println("[edge_sequence_min_with_or_null]")
    caseEdgeSequenceMinWithOrNull()
    println("[edge_sequence_min_with]")
    caseEdgeSequenceMinWith()
    println("[edge_sequence_max_or_null]")
    caseEdgeSequenceMaxOrNull()
    println("[edge_sequence_min_by_or_null]")
    caseEdgeSequenceMinByOrNull()
    println("[edge_sequence_flat_map_regression]")
    caseEdgeSequenceFlatMapRegression()
    println("[edge_sequence_reduce]")
    caseEdgeSequenceReduce()
    println("[edge_sequence_reduce_indexed]")
    caseEdgeSequenceReduceIndexed()
    println("[edge_sequence_require_no_nulls_throws]")
    caseEdgeSequenceRequireNoNullsThrows()
    println("[edge_sequence_min_of]")
    caseEdgeSequenceMinOf()
    println("[edge_sequence_min]")
    caseEdgeSequenceMin()
    println("[edge_sequence_max_of_runtime]")
    caseEdgeSequenceMaxOfRuntime()
    println("[edge_sequence_min_by]")
    caseEdgeSequenceMinBy()
    println("[edge_sequence_max_with]")
    caseEdgeSequenceMaxWith()
    println("[edge_sequence_max_by_runtime]")
    caseEdgeSequenceMaxByRuntime()
    println("[edge_sequence_object_expression_for_in]")
    caseEdgeSequenceObjectExpressionForIn()
    println("[edge_sequence_windowed_transform_edge_cases]")
    caseEdgeSequenceWindowedTransformEdgeCases()
    println("[edge_sequence_chunked_edge_cases]")
    caseEdgeSequenceChunkedEdgeCases()
    println("[edge_sequence_chunked_transform_edge_cases]")
    caseEdgeSequenceChunkedTransformEdgeCases()
    println("[artifact_sequence_chunked_transform_captures]")
    caseArtifactSequenceChunkedTransformCaptures()
    println("[edge_sequence_or_empty_edge_cases]")
    caseEdgeSequenceOrEmptyEdgeCases()
    println("[edge_sequence_shuffled_edge_cases]")
    caseEdgeSequenceShuffledEdgeCases()
    println("[sequence_shuffled_seeded_traversal]")
    caseShuffledSeededTraversal()
    println("[sequence_shuffled_default_traversal]")
    caseShuffledDefaultTraversal()
    println("[sequence_shuffled_random_consumption]")
    caseShuffledRandomConsumption()
    println("[sequence_shuffled_deferred_failure]")
    caseShuffledDeferredFailure()
    println("[sequence_shuffled_local_extension]")
    caseShuffledLocalExtension()
    println("[seeded_random_shared_shuffle_and_range_state]")
    caseSeededRandomSharedShuffleAndRangeState()
    println("[edge_sequence_require_no_nulls_edge_cases]")
    caseEdgeSequenceRequireNoNullsEdgeCases()
    println("[edge_sequence_reversed_edge_cases]")
    caseEdgeSequenceReversedEdgeCases()
    println("[edge_sequence_running_fold_edge_cases]")
    caseEdgeSequenceRunningFoldEdgeCases()
    caseSeededSequenceRunningFoldsAreLazy()
    println("[edge_sequence_first_not_null_of_or_null_edge_cases]")
    caseEdgeSequenceFirstNotNullOfOrNullEdgeCases()
    println("[edge_sequence_first_not_null_of]")
    caseEdgeSequenceFirstNotNullOf()

    println("[edge_sequence_associate_unique_keys]")
    caseEdgeSequenceAssociateUniqueKeys()
    println("[edge_sequence_associate_empty_seq]")
    caseEdgeSequenceAssociateEmptySeq()
    println("[edge_sequence_associate_string_keys]")
    caseEdgeSequenceAssociateStringKeys()
    println("[edge_sequence_associate_key_lookup]")
    caseEdgeSequenceAssociateKeyLookup()
    println("[edge_sequence_associate_with_runtime]")
    caseEdgeSequenceAssociateWithRuntime()
    println("[edge_sequence_associate_runtime]")
    caseEdgeSequenceAssociateRuntime()
    println("[edge_sequence_associate_by_runtime]")
    caseEdgeSequenceAssociateByRuntime()
    println("[edge_sequence_associate_to_runtime]")
    caseEdgeSequenceAssociateToRuntime()
    println("[edge_sequence_associate_by_to_runtime]")
    caseEdgeSequenceAssociateByToRuntime()
    println("[edge_sequence_associate_with_to_runtime]")
    caseEdgeSequenceAssociateWithToRuntime()
    println("[edge_sequence_group_by_to_runtime]")
    caseEdgeSequenceGroupByToRuntime()
    println("[edge_sequence_map_to_string_destination]")
    caseEdgeSequenceMapToStringDestination()
    println("[edge_sequence_map_not_null_to_string_destination]")
    caseEdgeSequenceMapNotNullToStringDestination()
    println("[edge_sequence_map_indexed_to_string_destination]")
    caseEdgeSequenceMapIndexedToStringDestination()
    println("[edge_sequence_flat_map_to_runtime]")
    caseEdgeSequenceFlatMapToRuntime()
    println("[edge_sequence_map_indexed_not_null_to_same_destination]")
    caseEdgeSequenceMapIndexedNotNullToSameDestination()
    println("[edge_sequence_flat_map_indexed_to_runtime]")
    caseEdgeSequenceFlatMapIndexedToRuntime()

    println("[sequence_explicit_type_no_yield_associate_to]")
    case_sequence_explicit_type_no_yield_associate_to()
    println("[sequence_firstnotnullof]")
    case_sequence_firstnotnullof()
    println("[sequence_firstnotnullofornull]")
    case_sequence_firstnotnullofornull()
    println("[SequenceMapRuntime]")
    caseSequenceMapRuntime()
    println("[SequenceMapIndexedRuntime]")
    caseSequenceMapIndexedRuntime()
    println("[SequenceMapNotNullRuntime]")
    caseSequenceMapNotNullRuntime()
    println("[mapnotnull_shared_cursor_contract]")
    caseMapNotNullSharedCursorContract()
    println("[SequenceMapIndexedNotNullRuntime]")
    caseSequenceMapIndexedNotNullRuntime()
    println("[sequence_flatmap_indexed]")
    case_sequence_flatmap_indexed()
    println("[sequence_fold_reduce_indexed]")
    case_sequence_fold_reduce_indexed()
    println("[sequence_indexed_zip]")
    case_sequence_indexed_zip()
    println("[sequence_join_to_ksp621]")
    case_sequence_join_to_ksp621()
    println("[InfiniteGenerateSequenceTake]")
    caseInfiniteGenerateSequenceTake()
    println("[GenerateSequenceUnboundedForwardedCallbacks]")
    caseGenerateSequenceUnboundedForwardedCallbacks()
    println("[GenerateSequenceIteratorPullsLazily]")
    caseGenerateSequenceIteratorPullsLazily()
    println("[GenerateSequenceNullTermination]")
    caseGenerateSequenceNullTermination()
    println("[GenerateSequenceNoArgElementsBoxed]")
    caseGenerateSequenceNoArgElementsBoxed()
    println("[generate_sequence_seeded_finite_elements_boxed]")
    caseGenerateSequenceSeededFiniteElementsBoxed()
    println("[generate_sequence_seeded_unbounded_elements_boxed]")
    caseGenerateSequenceSeededUnboundedElementsBoxed()
    println("[GenerateSequenceNoArgCapturedState]")
    caseGenerateSequenceNoArgCapturedState()
    println("[GenerateSequenceFilterIsInstance]")
    caseGenerateSequenceFilterIsInstance()
    println("[SequenceBuilderYieldAllLazy]")
    caseSequenceBuilderYieldAllLazy()
    println("[sequence_builder_yield_and_iterable_yield_all]")
    caseSequenceBuilderYieldAndIterableYieldAll()
    println("[sequence_lazy]")
    case_sequence_lazy()
    println("[migrated_sequence_join_to_dispatches_to_user_appendable]")
    caseMigratedSequenceJoinToDispatchesToUserAppendable()
    println("[sequence_minuselement]")
    case_sequence_minuselement()
    println("[sequence_plus_minus_collection_inputs]")
    case_sequence_plus_minus_collection_inputs()
    println("[sequence_reduce_indexed_or_null]")
    case_sequence_reduce_indexed_or_null()
    println("[sequence_as_sequence_lowering]")
    caseSequenceAsSequenceLowering()
    println("[iterable_as_sequence_defers_iterator_opening]")
    caseIterableAsSequenceDefersIteratorOpening()
    println("[sequence_take_drop_runtime_plan]")
    caseSequenceTakeDropRuntimePlan()
    println("[lazy_predicate_pull_counts]")
    caseSequenceNone(false)
    caseSequenceNone(true)
    caseSequenceLazyPredicates()
    println("[terminal_empty_and_multiple]")
    caseSequenceTerminalPlanner()
    println("[sequence_registration_source_backed]")
    case_sequence_registration_source_backed()
    println("[StringBackedIntSequence]")
    caseStringBackedIntSequence()
    println("[sequence_require_no_nulls]")
    case_sequence_require_no_nulls()
    println("[sequence_running_fold_indexed]")
    case_sequence_running_fold_indexed()
    println("[sequence_scan]")
    case_sequence_scan()
    println("[sequence_scan_indexed]")
    case_sequence_scan_indexed()
    println("[sequence_oneach_shared_transform]")
    caseSequenceOnEachSharedTransform()
    println("[EmptySequenceTerminals]")
    caseEmptySequenceTerminals()
    println("[SequenceFirstRuntime]")
    caseSequenceFirstRuntime()
    println("[SequenceFirstOnEmpty]")
    caseSequenceFirstOnEmpty()
    println("[SequenceFirstOrNullRuntime]")
    caseSequenceFirstOrNullRuntime()
    println("[SequenceFirstOrNull]")
    caseSequenceFirstOrNull()
    println("[AsSequenceFromList]")
    caseAsSequenceFromList()
    println("[sequence_sumbydouble]")
    case_sequence_sumbydouble()
    println("[sequence_sumof]")
    case_sequence_sumof()
    println("[SequenceFilter]")
    caseSequenceFilter()
    println("[plus_iterable_deferred_cursor]")
    casePlusIterableDeferredCursor()
    println("[SequenceFilterIndexed]")
    caseSequenceFilterIndexed()
    println("[plus_sequence_deferred_cursor]")
    casePlusSequenceDeferredCursor()
    println("[SequenceFilterIndexedTo]")
    caseSequenceFilterIndexedTo()
    println("[filter_notnull_shared_cursor_contract]")
    caseFilterNotNullSharedCursorContract()
    println("[sequence_tocollection]")
    case_sequence_tocollection()
    println("[plus_array_live_cursor]")
    casePlusArrayLiveCursor()
    println("[sequence_tohashset]")
    case_sequence_tohashset()
    println("[plus_element_deferred_cursor]")
    casePlusElementDeferredCursor()
    println("[sequence_shared_hash_set]")
    caseSequenceSharedHashSet()
    println("[sequence_to_set_cardinality]")
    caseSequenceToSetCardinality()
    println("[sequence_tosortedset]")
    case_sequence_tosortedset()
    println("[sequence_withindex]")
    case_sequence_withindex()
    println("[SequenceTakeLastRuntime]")
    caseSequenceTakeLastRuntime()
    println("[SequenceTakeLastWhileRuntime]")
    caseSequenceTakeLastWhileRuntime()
    println("[windowed_nonoverlap_cursor]")
    caseNonOverlappingWindowCursor()
    println("[chunked_plain_observed_cursor]")
    caseChunkedPlainObservedCursor()
    println("[SequenceWindowedTransformCapture]")
    caseSequenceWindowedTransformCapture()
    println("[windowed_nonoverlap_transform_cursor]")
    caseNonOverlappingTransformedWindowCursor()
    println("[sequence_yieldall_range]")
    case_sequence_yieldall_range()
    println("[sequence_flatmap_callbacks]")
    case_sequence_flatmap_callbacks()
    println("[sequence_predicate_index_traversal]")
    caseSequencePredicateIndexTraversal()
    println("[sequence_natural_sort_traversal]")
    caseSequenceNaturalSortTraversal()
    println("[sequence_natural_sort_failures]")
    caseSequenceNaturalSortFailures()
    println("[sequence_natural_sort_local_extensions]")
    caseSequenceNaturalSortLocalExtensions()
    println("[edge_sequence_terminal_ops]")
    caseEdgeSequenceTerminalOps()
    println("[sequence_average_delegation_contract]")
    caseSequenceAverageDelegationContract()
    println("[edge_sequence_first_variants_unbounded]")
    caseEdgeSequenceFirstVariantsUnbounded()
    println("[chunked_transform_observed_cursor]")
    caseChunkedTransformObservedCursor()
    println("[SequenceMapTakeLazy]")
    caseSequenceMapTakeLazy()
}


private fun observedFlatMapInner(outer: Int, trace: MutableList<String>): Iterator<String?> {
    trace.add("inner-init:" + outer)
    return object : Iterator<String?> {
        var probes = 0
        var pulls = 0
        override fun hasNext(): Boolean {
            probes++
            trace.add("inner-h:" + outer)
            if (outer == 0 && probes == 1) throw IllegalStateException("first inner probe")
            return outer != 2 && pulls < 2
        }

        override fun next(): String? {
            pulls++
            trace.add("inner-n:" + outer)
            if (outer == 1 && pulls == 1) throw IllegalStateException("inner next")
            if (pulls > 2) throw NoSuchElementException()
            return null
        }
    }
}

private fun caseFlatMapObservedInnerCache() {
    for (sequenceResult in listOf(false, true)) {
        val trace = mutableListOf<String>()
        val source = object : Sequence<Int> {
            override fun iterator(): Iterator<Int> {
                trace.add("outer-init")
                return object : Iterator<Int> {
                    var index = 0
                    override fun hasNext(): Boolean {
                        trace.add("outer-h:" + index)
                        return index < 3
                    }

                    override fun next(): Int {
                        trace.add("outer-n:" + index)
                        return index++
                    }
                }
            }
        }
        val asSequence: (Int) -> Sequence<String?> = { outer ->
            trace.add("transform:" + outer)
            object : Sequence<String?> {
                override fun iterator(): Iterator<String?> = observedFlatMapInner(outer, trace)
            }
        }
        val asIterable: (Int) -> Iterable<String?> = { outer ->
            trace.add("transform:" + outer)
            object : Iterable<String?> {
                override fun iterator(): Iterator<String?> = observedFlatMapInner(outer, trace)
            }
        }
        val iterator = (if (sequenceResult) source.flatMap(asSequence) else source.flatMap(asIterable)).iterator()
        try { println(iterator.hasNext()) }
        catch (e: IllegalStateException) { println(e.message) }
        println(iterator.hasNext())
        println(iterator.hasNext())
        try { println(iterator.next()) }
        catch (e: IllegalStateException) { println(e.message) }
        println(iterator.hasNext())
        println(iterator.next())
        println(iterator.hasNext())
        println(iterator.hasNext())
        try { println(iterator.next()) }
        catch (e: NoSuchElementException) { println("end") }
        println(trace.joinToString())
    }
}

private fun case_sequence_flatmap_callbacks() {
    println(sequenceOf(1, 2).flatMap { listOf(it, it + 1) }.toList())
    val multiplier = 3
    val offset = 5
    println(sequenceOf(1, 2).flatMap { listOf(it * multiplier + offset) }.toList())
    println(sequenceOf(2, 4).flatMapIndexed { index, value -> listOf(index + value) }.toList())
    fun collect(transform: (Int) -> Iterable<Int>): List<Int> =
        sequenceOf(1, 2).flatMap(transform).toList()
    println(collect { listOf(it * 2) })
}

private data class NaturalSequenceRank(val key: Int, val name: String) : Comparable<NaturalSequenceRank> {
    override fun compareTo(other: NaturalSequenceRank): Int = key.compareTo(other.key)
}


private class RequireNoNullsSource(
    val trace: MutableList<String>, val failDescribe: Boolean
) : Sequence<Int?> {
    override fun iterator(): Iterator<Int?> {
        trace.add("iterator")
        val upstream = listOf<Int?>(1, null, 3, null).iterator()
        return object : Iterator<Int?> {
            override fun hasNext(): Boolean {
                trace.add("hasNext")
                return upstream.hasNext()
            }

            override fun next(): Int? {
                val value = upstream.next()
                trace.add("pull:" + value)
                return value
            }
        }
    }

    override fun toString(): String {
        trace.add("describe")
        if (failDescribe) throw IllegalStateException("describe")
        return "described-source"
    }
}

private fun caseRequireNoNullsDescription() {
    for (failDescribe in listOf(false, true)) {
        val trace = mutableListOf<String>()
        val checked = RequireNoNullsSource(trace, failDescribe).requireNoNulls()
        println(trace.joinToString())
        val iterator = checked.iterator()
        repeat(4) {
            println(iterator.hasNext())
            try { println(iterator.next()) }
            catch (e: IllegalArgumentException) { println(e.message) }
            catch (e: IllegalStateException) { println(e.message) }
            println(trace.joinToString())
        }
        println(iterator.hasNext())
    }

    val trace = mutableListOf<String>()
    val item = Pair(7, 9)
    val source = object : Sequence<Pair<Int, Int>?> {
        override fun iterator(): Iterator<Pair<Int, Int>?> {
            trace.add("source")
            return object : Iterator<Pair<Int, Int>?> {
                var index = 0
                override fun hasNext(): Boolean {
                    trace.add("probe")
                    throw IllegalStateException("probe")
                }
                override fun next(): Pair<Int, Int>? {
                    val current = index++
                    trace.add("pull:" + current)
                    if (current >= 3) throw NoSuchElementException()
                    return if (current == 1) null else item
                }
            }
        }
        override fun toString(): String {
            trace.add("describe")
            return "direct-source"
        }
    }
    val checked = source.requireNoNulls()
    println(trace.joinToString())
    val first = checked.iterator()
    val second = checked.iterator()
    println(first.next() === item)
    println(second.next() === item)
    try { first.hasNext() }
    catch (e: IllegalStateException) { println(e.message) }
    try { first.next() }
    catch (e: IllegalArgumentException) { println(e.message) }
    println(first.next() === item)
    try { first.next() }
    catch (e: NoSuchElementException) { println("end") }
    println(trace.joinToString())

    val failingSource = object : Sequence<Int?> {
        override fun iterator(): Iterator<Int?> {
            throw IllegalStateException("acquire")
        }
    }
    val failing = failingSource.requireNoNulls()
    try { failing.iterator() }
    catch (e: IllegalStateException) { println(e.message) }
}

private fun caseSequenceNaturalSortTraversal() {
    val input = mutableListOf(
        NaturalSequenceRank(2, "a"),
        NaturalSequenceRank(1, "b"),
        NaturalSequenceRank(2, "c")
    )
    var reads = 0
    val source = input.asSequence().map { reads++; it }
    val asc = source.sorted()
    val desc = source.sortedDescending()
    println("created:$reads")
    val first = asc.iterator()
    println("iterator:$reads:${first.next().name}")
    println("asc:${asc.toList().map { it.name }}:$reads")
    println("desc:${desc.toList().map { it.name }}:$reads")
    input.add(NaturalSequenceRank(0, "d"))
    println("changed:${asc.toList().map { it.name }}:$reads")
    println("empty:${emptySequence<Int>().sorted().toList()}:${emptySequence<Int>().sortedDescending().toList()}")
}


private fun flattenProbeCursor(id: Int, trace: MutableList<String>): Iterator<String?> {
    trace.add("child-init:" + id)
    if (id == 1) throw IllegalStateException("child init")
    return object : Iterator<String?> {
        var probes = 0
        var pulls = 0
        override fun hasNext(): Boolean {
            probes++
            trace.add("child-h:" + id)
            if (id == 0 && probes == 1) throw IllegalStateException("child probe")
            return id != 3 && pulls < 2
        }

        override fun next(): String? {
            pulls++
            trace.add("child-n:" + id)
            if (id == 2 && pulls == 1) throw IllegalStateException("child next")
            if (pulls > 2) throw NoSuchElementException()
            return null
        }
    }
}

private fun caseSequencePlusSourceChildren() {
    val a = Sequence { listOf("a").iterator() }
    val b = sequenceOf("b")
    println((a + b).toList())
    println((a + "z").toList())
    println((a + listOf("z")).toList())
    println((a + arrayOf("z")).toList())
    println((b.filter { true } + b).toList())
    println((b.map { it + "!" } + b).toList())
    println((sequenceOf("b", "b").distinct() + b).toList())
    println(sequenceOf(a, b).flatten().toList())

    var leftReads = 0
    var rightReads = 0
    val left = a.map { leftReads++; it }
    val right = b.map { rightReads++; it }
    val combined = left + right
    println("created:$leftReads:$rightReads")
    println(combined.take(1).toList())
    println("first:$leftReads:$rightReads")
    println(combined.toList())
    println("full:$leftReads:$rightReads")
}

private fun caseFlattenObservedChildCache() {
    for (sequenceChild in listOf(false, true)) {
        val trace = mutableListOf<String>()
        val outer = object : Sequence<Int> {
            override fun iterator(): Iterator<Int> {
                trace.add("outer-init")
                return object : Iterator<Int> {
                    var index = 0
                    override fun hasNext(): Boolean {
                        trace.add("outer-h:" + index)
                        return index < 4
                    }

                    override fun next(): Int {
                        trace.add("outer-n:" + index)
                        return index++
                    }
                }
            }
        }
        val flattened = if (sequenceChild) {
            val children: Sequence<Sequence<String?>> = outer.map { id ->
                trace.add("child:" + id)
                object : Sequence<String?> {
                    override fun iterator(): Iterator<String?> = flattenProbeCursor(id, trace)
                }
            }
            children.flatten()
        } else {
            val children: Sequence<Iterable<String?>> = outer.map { id ->
                trace.add("child:" + id)
                object : Iterable<String?> {
                    override fun iterator(): Iterator<String?> = flattenProbeCursor(id, trace)
                }
            }
            children.flatten()
        }
        println(trace.joinToString())
        val iterator = flattened.iterator()
        repeat(2) {
            try { println(iterator.hasNext()) }
            catch (e: IllegalStateException) { println(e.message) }
        }
        println(iterator.hasNext())
        println(iterator.hasNext())
        try { println(iterator.next()) }
        catch (e: IllegalStateException) { println(e.message) }
        println(iterator.hasNext())
        println(iterator.next())
        println(iterator.hasNext())
        println(iterator.hasNext())
        try { println(iterator.next()) }
        catch (e: NoSuchElementException) { println("end") }
        println(trace.joinToString())
    }
}

private fun caseSequenceNaturalSortFailures() {
    for (descending in listOf(false, true)) {
        var reads = 0
        val source = sequenceOf(1, 2).map {
            reads++
            if (it == 2) throw IllegalStateException("source")
            it
        }
        val sorted = if (descending) source.sortedDescending() else source.sorted()
        println("deferred:$reads")
        try {
            sorted.iterator()
            println("unexpected")
        } catch (failure: IllegalStateException) {
            println("caught:${failure.message}:$reads")
        }
    }
    val once = sequenceOf(2, 1).constrainOnce().sorted()
    println("once:${once.toList()}")
    try {
        println(once.toList())
    } catch (_: IllegalStateException) {
        println("once-caught")
    }
}


private fun caseZipWithNextDeferredFailures() {
    for (transformed in listOf(false, true)) {
        for (failAt in listOf("none", "source", "has:0", "next:0", "has:2", "next:2", "transform")) {
            val trace = mutableListOf<String>()
            var failed = false
            val record: (String) -> Unit = { event ->
                trace.add(event)
                if (!failed && event == failAt) {
                    failed = true
                    throw IllegalStateException(event)
                }
            }
            val source = object : Sequence<Int?> {
                override fun iterator(): Iterator<Int?> {
                    record("source")
                    return object : Iterator<Int?> {
                        var index = 0
                        override fun hasNext(): Boolean {
                            record("has:" + index)
                            return index < 3
                        }
                        override fun next(): Int? {
                            val current = index++
                            record("next:" + current)
                            return if (current == 0) null else current
                        }
                    }
                }
            }
            val selected: Sequence<Any?> = if (transformed) source.zipWithNext { a, b ->
                record("transform")
                Pair(a, b)
            } else source.zipWithNext()
            println(trace.joinToString())
            try {
                val unused = selected.iterator()
                val cursor = selected.iterator()
                trace.add("created")
                for (op in "hhnhnnh") {
                    try {
                        if (op == 'h') trace.add("has-result:" + cursor.hasNext())
                        else trace.add("next-result:" + cursor.next())
                    } catch (e: IllegalStateException) {
                        trace.add("failure:" + e.message)
                    } catch (e: NoSuchElementException) {
                        trace.add("exhausted")
                    }
                }
                trace.add("other:" + unused.next())
                trace.add("other:" + unused.next())
                trace.add("other-done:" + unused.hasNext())
            } catch (e: IllegalStateException) {
                trace.add("creation-or-other:" + e.message)
            }
            println(trace.joinToString())
        }
    }
}

private fun caseSequenceNaturalSortLocalExtensions() {
    fun Sequence<Int>.sorted(): String = "local-sort"
    fun Sequence<Int>.sortedDescending(): String = "local-desc"
    println(sequenceOf(1, 2, 3).sorted())
    println(sequenceOf(1, 2, 3).sortedDescending())
}


private fun flatMapIndexedProbeInner(
    value: Int, record: (String) -> Unit
): Iterator<String?> {
    record("inner-init:" + value)
    return object : Iterator<String?> {
        var position = 0
        override fun hasNext(): Boolean {
            record("inner-h:" + value + ":" + position)
            return position < 2
        }

        override fun next(): String? {
            val current = position++
            record("inner-n:" + value + ":" + current)
            return if (current == 0) null else value.toString() + ":" + current
        }
    }
}

private fun caseFlatMapIndexedCoroutineStates() {
    for (sequenceResult in listOf(false, true)) {
        for (failAt in listOf("none", "outer-init", "transform:0:0", "inner-init:0",
            "inner-h:0:0", "inner-n:0:0", "inner-h:0:1")) {
            val trace = mutableListOf<String>()
            var failed = false
            val record: (String) -> Unit = { event ->
                trace.add(event)
                if (!failed && event == failAt) {
                    failed = true
                    throw IllegalStateException(event)
                }
            }
            val source = object : Sequence<Int> {
                override fun iterator(): Iterator<Int> {
                    record("outer-init")
                    return object : Iterator<Int> {
                        var index = 0
                        override fun hasNext(): Boolean {
                            record("outer-h:" + index)
                            return index < 2
                        }
                        override fun next(): Int {
                            val current = index++
                            record("outer-n:" + current)
                            return current
                        }
                    }
                }
            }
            val toSequence: (Int, Int) -> Sequence<String?> = { index, value ->
                record("transform:" + index + ":" + value)
                object : Sequence<String?> {
                    override fun iterator(): Iterator<String?> = flatMapIndexedProbeInner(value, record)
                }
            }
            val toIterable: (Int, Int) -> Iterable<String?> = { index, value ->
                record("transform:" + index + ":" + value)
                object : Iterable<String?> {
                    override fun iterator(): Iterator<String?> = flatMapIndexedProbeInner(value, record)
                }
            }
            try {
                val selected = if (sequenceResult) source.flatMapIndexed(toSequence) else source.flatMapIndexed(toIterable)
                val cursor = selected.iterator()
                trace.add("created")
                for (op in "hhnhnnhhhnhnnhnh") {
                    try {
                        if (op == 'h') trace.add("has:" + cursor.hasNext())
                        else trace.add("next:" + cursor.next())
                    } catch (e: IllegalStateException) {
                        trace.add("failure:" + e.message)
                    } catch (e: NoSuchElementException) {
                        trace.add("end")
                    }
                }
            } catch (e: IllegalStateException) {
                trace.add("creation failure:" + e.message)
            }
            println(trace.joinToString())
        }
    }
}

private fun caseSequencePredicateIndexTraversal() {
    val events = mutableListOf<String>()
    val source = sequenceOf(1, 2, 3, 4).map {
        events.add("read:$it")
        it
    }
    println(source.indexOfFirst(predicate = {
        events.add("test:$it")
        it == 2
    }))
    println(events)
    events.clear()
    println(source.indexOfLast(predicate = {
        events.add("test:$it")
        it % 2 == 0
    }))
    println(events)

    val laterFailure = sequenceOf(1, 2).map {
        if (it == 2) throw IllegalArgumentException("later iterator failure")
        it
    }
    try {
        println(laterFailure.indexOfFirst { it == 1 })
    } catch (failure: IllegalArgumentException) {
        println(failure.message)
    }
    try {
        println(laterFailure.indexOfLast { throw IllegalStateException("first predicate failure") })
    } catch (failure: IllegalStateException) {
        println(failure.message)
    } catch (failure: IllegalArgumentException) {
        println(failure.message)
    }
    println(sequenceOf<Int?>(1, null, null).indexOfFirst { it == null })
    println(sequenceOf<Int?>(1, null, null).indexOfLast { it == null })
    println(emptySequence<Int>().indexOfFirst { true })
    println(emptySequence<Int>().indexOfLast { true })
}


private class TakeDirectProbe(
    val trace: MutableList<String>, val mode: String
) : Sequence<Int> {
    override fun iterator(): Iterator<Int> {
        trace.add("source")
        if (mode == "acquire") throw IllegalStateException("acquire")
        return object : Iterator<Int> {
            var position = 0
            override fun hasNext(): Boolean {
                trace.add("has:" + position)
                if (mode == "probe") throw IllegalStateException("probe")
                return mode != "false" && position < 3
            }
            override fun next(): Int {
                val current = position++
                trace.add("next:" + current)
                if (mode == "pull" && current == 0) throw IllegalStateException("pull")
                if (current >= 3) throw NoSuchElementException()
                return current
            }
        }
    }
}

private fun caseSequenceTakeDirectNext() {
    for (limit in listOf(-1, 0, 1, 2, 4)) {
        for (mode in listOf("normal", "acquire", "probe", "false", "pull")) {
            val trace = mutableListOf<String>()
            try {
                val selected = TakeDirectProbe(trace, mode).take(limit)
                trace.add("selected")
                val cursor = selected.iterator()
                trace.add("created")
                for (op in "hnhnnhnn") {
                    try {
                        if (op == 'h') trace.add("result-h:" + cursor.hasNext())
                        else trace.add("result-n:" + cursor.next())
                    } catch (e: IllegalStateException) {
                        trace.add("failure:" + e.message)
                    } catch (e: NoSuchElementException) {
                        trace.add("end")
                    }
                }
            } catch (e: IllegalArgumentException) {
                trace.add(e.message ?: "invalid")
            } catch (e: IllegalStateException) {
                trace.add("creation:" + e.message)
            }
            println(trace.joinToString())
        }
    }
}

private fun caseSequenceDeclaredCount(size: Int) {
    var opens = 0
    var checks = 0
    var reads = 0
    val source: Sequence<Int?> = object : Sequence<Int?> {
        override fun iterator(): Iterator<Int?> {
            opens++
            return object : Iterator<Int?> {
                private var index = 0
                override fun hasNext(): Boolean {
                    checks++
                    return index < size
                }
                override fun next(): Int? {
                    reads++
                    index++
                    return if (index == 2) 7 else null
                }
            }
        }
    }
    println(opens)
    println(source.count())
    println(opens)
    println(checks)
    println(reads)
    println(source.count { it == null })
}

private fun caseEdgeSequenceTerminalOps() {
    caseSequenceDeclaredCount(0)
    caseSequenceDeclaredCount(3)
    println("[sequence_signed_aggregate_boundaries]")
    println(sequenceOf(1, 2, 3, 4).sum())
    println(emptySequence<Int>().sum())
    println(sequenceOf(Int.MAX_VALUE, 1).sum())
    println(sequenceOf<Byte>(1, 2).sum())
    println(sequenceOf<Short>(1, 2).sum())
    println(sequenceOf(4294967297L, 4294967299L).sum())
    println(sequenceOf(1.0f, 2.5f).sum())
    println(sequenceOf(1.0, 2.5).sum())
    println(sequenceOf<UByte>(1u, 2u).sum().toString())
    println(sequenceOf<UShort>(1u, 2u).sum().toString())
    println(sequenceOf(4294967295u, 2u).sum().toString())
    println(sequenceOf(18446744073709551615uL, 2uL).sum().toString())
    println(sequenceOf(Int.MAX_VALUE, Int.MAX_VALUE).average())
    println(emptySequence<Int>().average().isNaN())

    val seq = sequenceOf(1, 2, 3, 4, 5)

    println(seq.count())
    println(seq.sequenceIndexOf(element = 3))
    println(seq.indexOf(99))
    var pulls = 0
    val nullable = sequenceOf<Int?>(null, 2, null).map { pulls++; it }
    println(nullable.sequenceIndexOf(element = 2))
    println(pulls)
    println(nullable.sequenceIndexOf(element = null))
    println(pulls)
    println(seq.indexOfFirst { it % 2 == 0 })
    println(seq.indexOfFirst { it > 10 })
    println(seq.indexOfLast { it % 2 == 0 })
    println(seq.indexOfLast { it > 10 })

    var sum = 0
    seq.forEach { sum += it }
    println(sum)

    val folded = seq.fold(0) { acc, x -> acc + x }
    println(folded)

    val foldedIndexed = seq.foldIndexed(0) { index, acc, x -> acc + index * x }
    println(foldedIndexed)
    val grouped = seq.groupBy { if (it % 2 == 0) "even" else "odd" }
    println(grouped["odd"])
    println(grouped["even"])
}


private class IndexedLookaheadProbe(val trace: MutableList<String>) : Sequence<Int> {
    override fun iterator(): Iterator<Int> {
        trace.add("iterator")
        return object : Iterator<Int> {
            var pulls = 0
            override fun hasNext(): Boolean {
                trace.add("hasNext")
                return pulls < 6
            }
            override fun next(): Int {
                pulls++
                trace.add("next:" + pulls)
                if (pulls == 1) throw IllegalStateException("source")
                if (pulls > 6) throw NoSuchElementException()
                return pulls
            }
        }
    }
}

private fun caseIndexedLookaheadRetries() {
    for (mapping in listOf(false, true)) {
        val trace = mutableListOf<String>()
        val source = IndexedLookaheadProbe(trace)
        val selected = if (mapping) source.mapIndexedNotNull { index, value ->
            trace.add("transform:" + index + ":" + value)
            if (value == 2) throw IllegalArgumentException("transform")
            if (value % 2 == 0) index else null
        } else source.filterIndexed { index, value ->
            trace.add("predicate:" + index + ":" + value)
            if (value == 2) throw IllegalArgumentException("predicate")
            value % 2 == 0
        }
        println(trace.joinToString())
        repeat(2) {
            val iterator = selected.iterator()
            try { println(iterator.hasNext()) }
            catch (e: IllegalStateException) { println(e.message) }
            try { println(iterator.next()) }
            catch (e: IllegalArgumentException) { println(e.message) }
            println(iterator.hasNext())
            println(iterator.hasNext())
            println(iterator.next())
            println(iterator.next())
            println(iterator.hasNext())
            println(iterator.hasNext())
            try { println(iterator.next()) }
            catch (e: NoSuchElementException) { println("exhausted") }
            println(trace.joinToString())
            trace.clear()
        }
    }
}

private fun observeSequenceFirst(empty: Boolean, head: Int?, optional: Boolean) {
    var opens = 0
    var checks = 0
    var reads = 0
    val source = object : Sequence<Int?> {
        override fun iterator(): Iterator<Int?> {
            opens++
            return object : Iterator<Int?> {
                private var index = 0
                override fun hasNext(): Boolean {
                    checks++
                    return !empty && index < 2
                }
                override fun next(): Int? {
                    reads++
                    if (empty || index >= 2) throw NoSuchElementException()
                    return if (index++ == 0) head else 33
                }
            }
        }
    }
    try {
        val value: Int? = if (optional) source.firstOrNull() else source.first()
        println(value ?: -1)
    } catch (e: NoSuchElementException) {
        println("empty")
    }
    println(opens)
    println(checks)
    println(reads)
}

private fun caseEdgeSequenceFirstVariantsUnbounded() {
    observeSequenceFirst(true, null, false)
    observeSequenceFirst(true, null, true)
    observeSequenceFirst(false, null, false)
    observeSequenceFirst(false, null, true)
    observeSequenceFirst(false, 7, false)
    observeSequenceFirst(false, 7, true)
    var calls = 0
    println(generateSequence(0) { calls++; it + 1 }.first())
    println(calls)
    println(generateSequence(0) { it + 1 }.first { it > 100000 })
    println(generateSequence(0) { calls++; it + 1 }.firstOrNull())
    println(calls)
    println(generateSequence(0) { it + 1 }.firstOrNull { it > 100000 })
    println(emptySequence<Int>().firstOrNull())
    println(sequenceOf(1, 2).firstOrNull { it > 2 })
    try {
        emptySequence<Int>().first()
    } catch (e: NoSuchElementException) {
        println("empty")
    }
}

var edgeSequenceMapTakeLazyCounter = 0


private class IndexedObservationProbe(val trace: MutableList<String>) : Sequence<Int> {
    override fun iterator(): Iterator<Int> {
        trace.add("iterator")
        return object : Iterator<Int> {
            var pulls = 0
            override fun hasNext(): Boolean {
                trace.add("hasNext")
                return pulls < 4
            }
            override fun next(): Int {
                pulls++
                trace.add("next:" + pulls)
                if (pulls == 1) throw IllegalStateException("source")
                if (pulls > 4) throw NoSuchElementException()
                return pulls
            }
        }
    }
}

private fun caseIndexedObservationRetries() {
    val trace = mutableListOf<String>()
    val observed = IndexedObservationProbe(trace).onEachIndexed { index, value ->
        trace.add("action:" + index + ":" + value)
        if (value == 2) throw IllegalArgumentException("action")
    }
    println(trace.joinToString())
    repeat(2) {
        val iterator = observed.iterator()
        println(iterator.hasNext())
        repeat(5) {
            try { println(iterator.next()) }
            catch (e: IllegalStateException) { println(e.message) }
            catch (e: IllegalArgumentException) { println(e.message) }
            catch (e: NoSuchElementException) { println("exhausted") }
        }
        println(iterator.hasNext())
        println(trace.joinToString())
        trace.clear()
    }
}

private fun caseSequenceMapTakeLazy() {
    val result = sequenceOf(1, 2, 3, 4, 5)
        .map { edgeSequenceMapTakeLazyCounter++; it * 2 }
        .take(3)
        .toList()
    println(result)
    println(edgeSequenceMapTakeLazyCounter)
}


private class ZipDirectProbe(
    val label: String, val count: Int, val trace: MutableList<String>,
    val failProbe: Boolean = false
) : Sequence<Int> {
    override fun iterator(): Iterator<Int> {
        trace.add(label + "I")
        return object : Iterator<Int> {
            var index = 0
            override fun hasNext(): Boolean {
                trace.add(label + "H")
                if (failProbe) throw IllegalStateException("probe")
                return index < count
            }
            override fun next(): Int {
                trace.add(label + "N")
                if (index >= count) throw NoSuchElementException()
                index++
                return index
            }
        }
    }
}

private fun caseZipDirectNext() {
    for (transformed in listOf(false, true)) {
        for (lengths in listOf(Pair(2, 1), Pair(0, 2), Pair(2, 0))) {
            val trace = mutableListOf<String>()
            val left = ZipDirectProbe("L", lengths.first, trace)
            val right = ZipDirectProbe("R", lengths.second, trace)
            val iterator = if (transformed) {
                left.zip(right) { a, b -> trace.add("T"); Pair(a, b) }.iterator()
            } else left.zip(right).iterator()
            println(iterator.hasNext())
            println(iterator.hasNext())
            repeat(3) {
                try { println(iterator.next()) }
                catch (e: NoSuchElementException) { println("exhausted") }
            }
            println(trace.joinToString())
        }
        val directTrace = mutableListOf<String>()
        val probeLeft = ZipDirectProbe("L", 1, directTrace, true)
        val probeRight = ZipDirectProbe("R", 1, directTrace, true)
        val direct = if (transformed) {
            probeLeft.zip(probeRight) { a, b -> directTrace.add("T"); Pair(a, b) }.iterator()
        } else probeLeft.zip(probeRight).iterator()
        try { println(direct.next()) }
        catch (e: IllegalStateException) { println(e.message) }
        println(directTrace.joinToString())
    }
    val trace = mutableListOf<String>()
    val throwing = ZipDirectProbe("L", 2, trace).zip(ZipDirectProbe("R", 2, trace)) { a, b ->
        trace.add("T")
        if (a == 1) throw IllegalStateException("transform")
        a + b
    }.iterator()
    try { println(throwing.next()) }
    catch (e: IllegalStateException) { println(e.message) }
    println(throwing.next())
    println(trace.joinToString())
}

private class MaterializationFailureSequence : Sequence<Pair<Int, Int>> {
    var advances = 0
    override fun iterator(): Iterator<Pair<Int, Int>> = object : Iterator<Pair<Int, Int>> {
        override fun hasNext(): Boolean = true
        override fun next(): Pair<Int, Int> {
            advances++
            if (advances > 1) throw IllegalStateException("sequence materialization")
            return Pair(7, 9)
        }
    }
}

private fun caseChunkedTransformObservedCursor() {
    for (size in listOf(1, 2, 4)) {
        for (mode in listOf("normal", "empty", "alternate", "acquire", "initial-probe", "later-probe", "pull", "transform")) {
            val trace = mutableListOf<String>()
            val source = object : Sequence<Int?> {
                override fun iterator(): Iterator<Int?> {
                    trace.add("source")
                    if (mode == "acquire") throw IllegalStateException("acquire")
                    return object : Iterator<Int?> {
                        var position = 0
                        var probes = 0
                        override fun hasNext(): Boolean {
                            probes++
                            trace.add("has:" + position + ":" + probes)
                            if (mode == "initial-probe" && probes == 1 ||
                                mode == "later-probe" && probes == 3) {
                                throw IllegalStateException("probe")
                            }
                            if (mode == "empty") return false
                            if (mode == "alternate") return position < 3 && probes % 2 != 0
                            return position < 3
                        }
                        override fun next(): Int? {
                            val current = position++
                            trace.add("next:" + current)
                            if (mode == "pull" && current == 1) throw IllegalStateException("pull")
                            if (current >= 3) throw NoSuchElementException()
                            return if (current % 2 == 0) null else current
                        }
                    }
                }
            }
            var callbacks = 0
            val selected = source.chunked(size) { chunk ->
                callbacks++
                trace.add("transform:" + callbacks + ":" + chunk.joinToString())
                if (mode == "transform" && callbacks == 1) throw IllegalStateException("transform")
                if (callbacks % 2 == 0) null else chunk.size
            }
            trace.add("selected")
            try {
                val cursor = selected.iterator()
                trace.add("created")
                for (op in "hhnhnnhhhnhnnh") {
                    try {
                        if (op == 'h') trace.add("has-result:" + cursor.hasNext())
                        else trace.add("next-result:" + cursor.next())
                    } catch (e: IllegalStateException) {
                        trace.add("failure:" + e.message)
                    } catch (e: NoSuchElementException) {
                        trace.add("end")
                    }
                }
            } catch (e: IllegalStateException) {
                trace.add("creation:" + e.message)
            }
            println(trace.joinToString())
        }
    }
}

private fun caseCheckedSequenceMaterializers() {
    val list = MaterializationFailureSequence()
    try { println(list.toMutableList()) } catch (e: IllegalStateException) { println(e.message) }
    println(list.advances)
    val unzip = MaterializationFailureSequence()
    try { println(unzip.unzip()) } catch (e: IllegalStateException) { println(e.message) }
    println(unzip.advances)
    val copy = sequenceOf(Pair(7, 9), Pair(8, 10)).toMutableList()
    println(copy.joinToString())
    println(sequenceOf(Pair(7, 9), Pair(8, 10)).unzip())
}
