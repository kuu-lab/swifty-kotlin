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

private fun caseGenerateSequenceChar() {
    println(generateSequence('A') { null }.toList())
    println(generateSequence('A') { if (it == 'A') 'B' else null }.toList())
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

private fun caseForInGenericObjectExpressionSequenceExecution() {
    val mapped = makeSeq(3).mapManual { it * 10 }
    for (i in mapped) {
        println(i)
    }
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
    println(sequenceOf<Int?>(1, null, 2, null).filterNotNullTo(filterNotNullDestination))

    val filterIsInstanceDestination = mutableListOf(0)
    println(sequenceOf<Any?>(1, "two", 3).filterIsInstanceTo<Int, MutableList<Int>>(filterIsInstanceDestination))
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

    println(sequenceOf(1, 2, 2, 3).minus(2).toList())
    println(sequenceOf(1, 2, 2, 3).minusElement(2).toList())
    println(sequenceOf(1, 2, 2, 3).minus(listOf(2)).toList())
    println(sequenceOf(1, 2, 2, 2, 3, 3).minus(listOf(2, 2, 3)).toList())
    println(sequenceOf(1, 2, 2, 3).minus(emptyList<Int>()).toList())
    println(sequenceOf(1, 2, 2, 3).minus(arrayOf(2)).toList())
    println(sequenceOf(1, 2, 2, 3).minus(sequenceOf(2)).toList())
    println(sequenceOf(1, 2, 2, 3).minus(setOf(2)).toList())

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

private fun case_sequence_sumof() {
    println(sequenceOf(1, 2, 3).sumOf { value -> if (value == 2) 10 else value })
    println(emptySequence<Int>().sumOf { value -> value * 10 })
    println(sequenceOf(-3, 5, -2).sumOf { value -> value * value })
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

private fun case_sequence_tohashset() {
    val hashSet = sequenceOf(3, 1, 2, 1, 3).toHashSet()
    println(hashSet.size)
    println(hashSet.contains(3))
    println(hashSet.contains(99))
    hashSet.add(77)
    println(hashSet.contains(77))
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

fun main() {
    println("[generate_sequence_char]")
    caseGenerateSequenceChar()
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
    println("[sequence_builder_primitives]")
    caseSequenceBuilderPrimitives()
    println("[for_in_generic_object_expression_sequence_execution]")
    caseForInGenericObjectExpressionSequenceExecution()
    println("[stdlib_kotlin_collections_Sequence_n]")
    case_stdlib_kotlin_collections_Sequence_n()
    println("[sequence_to_map_one_shot_runtime]")
    caseSequenceToMapOneShotRuntime()
    println("[sequence_to_map_exception_runtime]")
    caseSequenceToMapExceptionRuntime()
    println("[object_literal_iterator_mutates_outer_receiver_properties]")
    caseObjectLiteralIteratorMutatesOuterReceiverProperties()
    println("[sequence_foreach_order]")
    case_codegen_sequence_foreach_order()
    println("[sequence_foreach_empty]")
    case_codegen_sequence_foreach_empty()
    println("[sequence_foreach_after_filter]")
    case_codegen_sequence_foreach_after_filter()

    println("[sequence_capture_laziness] ${caseSequenceCaptureAndLaziness()}")
    println("[sequence_short_circuit] ${caseSequenceShortCircuit()}")
    println("[sequence_first_predicate] ${caseSequenceFirstPredicate()}")
    println("[yield_all_laziness] ${caseYieldAllLaziness()}")

    println("[sequence_destination_to]")
    case_sequence_destination_to()
    println("[sequence_explicit_type_no_yield_associate_to]")
    case_sequence_explicit_type_no_yield_associate_to()
    println("[sequence_firstnotnullof]")
    case_sequence_firstnotnullof()
    println("[sequence_firstnotnullofornull]")
    case_sequence_firstnotnullofornull()
    println("[sequence_flatmap_indexed]")
    case_sequence_flatmap_indexed()
    println("[sequence_fold_reduce_indexed]")
    case_sequence_fold_reduce_indexed()
    println("[sequence_indexed_zip]")
    case_sequence_indexed_zip()
    println("[sequence_join_to_ksp621]")
    case_sequence_join_to_ksp621()
    println("[sequence_lazy]")
    case_sequence_lazy()
    println("[sequence_minuselement]")
    case_sequence_minuselement()
    println("[sequence_plus_minus_collection_inputs]")
    case_sequence_plus_minus_collection_inputs()
    println("[sequence_reduce_indexed_or_null]")
    case_sequence_reduce_indexed_or_null()
    println("[sequence_as_sequence_lowering]")
    caseSequenceAsSequenceLowering()
    println("[sequence_take_drop_runtime_plan]")
    caseSequenceTakeDropRuntimePlan()
    println("[lazy_predicate_pull_counts]")
    caseSequenceLazyPredicates()
    println("[terminal_empty_and_multiple]")
    caseSequenceTerminalPlanner()
    println("[sequence_registration_source_backed]")
    case_sequence_registration_source_backed()
    println("[sequence_require_no_nulls]")
    case_sequence_require_no_nulls()
    println("[sequence_running_fold_indexed]")
    case_sequence_running_fold_indexed()
    println("[sequence_scan]")
    case_sequence_scan()
    println("[sequence_scan_indexed]")
    case_sequence_scan_indexed()
    println("[sequence_sumbydouble]")
    case_sequence_sumbydouble()
    println("[sequence_sumof]")
    case_sequence_sumof()
    println("[sequence_tocollection]")
    case_sequence_tocollection()
    println("[sequence_tohashset]")
    case_sequence_tohashset()
    println("[sequence_tosortedset]")
    case_sequence_tosortedset()
    println("[sequence_withindex]")
    case_sequence_withindex()
    println("[sequence_yieldall_range]")
    case_sequence_yieldall_range()
    println("[sequence_flatmap_callbacks]")
    case_sequence_flatmap_callbacks()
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
