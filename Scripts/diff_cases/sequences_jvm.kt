// DIFF_JVM

// KUU-2047: runtime interface bridges must not compete with concrete super implementations.
open class Base : Iterator<Int> {
    override fun hasNext(): Boolean = false
    override fun next(): Int = 7
}
class Child : Base(), MutableIterator<Int> {
    override fun next(): Int = super.next()
    override fun remove() {}
}
class Qualified : Base(), MutableIterator<Int> {
    override fun next(): Int = super<Base>.next()
    override fun remove() {}
}
interface I { fun next(): Int }
interface M : I { fun remove() }
open class B : I { override fun next(): Int = 9 }
class C : B(), M {
    override fun next(): Int = super.next()
    override fun remove() {}
}
open class ThrowingBase : Iterator<Int> {
    override fun hasNext(): Boolean = false
    override fun next(): Int = throw NoSuchElementException("empty")
}
class ThrowingChild : ThrowingBase(), MutableIterator<Int> {
    override fun next(): Int = super.next()
    override fun remove() {}
}
private fun case_kuu2047_super_iterator_runtime_fallback() {
    println(Child().next())
    println(Qualified().next())
    println(C().next())
    println(Child().hasNext())
    try {
        ThrowingChild().next()
    } catch (e: NoSuchElementException) {
        println(e.message)
    }
}

private class TrackedTraversalIterator(val values: List<Int>, val failingIndex: Int = -1) : Iterator<Int> {
    var index = 0
    var checks = 0
    var reads = 0
    override fun hasNext(): Boolean { checks++; return index < values.size }
    override fun next(): Int {
        reads++
        val current = index++
        if (current == failingIndex) error("next")
        return values[current]
    }
}
private fun iteratorTraversalEscape(source: Iterator<Int>, result: MutableList<Int>): Int {
    source.forEach { if (it == 2) return 42 else result.add(it) }
    return -1
}
private fun caseIteratorTraversalOrdinary() {
    val source = TrackedTraversalIterator(listOf(1, 2, 3))
    println(source.iterator() === source)
    val result = mutableListOf<Int>()
    source.forEach { result.add(it) }
    println(result); println("${source.checks}:${source.reads}")
    val empty = TrackedTraversalIterator(emptyList())
    empty.forEach { error("empty") }; println("${empty.checks}:${empty.reads}")
    val failing = TrackedTraversalIterator(listOf(1, 2, 3), 1)
    val partial = mutableListOf<Int>()
    try { failing.forEach { partial.add(it) } } catch (e: IllegalStateException) { println(e.message) }
    println(partial); println("${failing.checks}:${failing.reads}"); println(failing.next())
    val callback = TrackedTraversalIterator(listOf(1, 2, 3))
    try { callback.forEach { if (it == 2) error("callback") } } catch (e: IllegalStateException) { println(e.message) }
    println("${callback.checks}:${callback.reads}"); println(callback.next())
    val escaped = TrackedTraversalIterator(listOf(1, 2, 3))
    val prefix = mutableListOf<Int>()
    println(iteratorTraversalEscape(escaped, prefix)); println(prefix)
    println("${escaped.checks}:${escaped.reads}"); println(escaped.next())
    val nullable: Iterator<String?> = listOf("a", null).iterator()
    nullable.forEach { println(it) }
}

private class TrackingCharSequence(private val value: String) : CharSequence {
    var characterReads = 0

    override val length: Int get() = value.length

    override operator fun get(index: Int): Char {
        characterReads++
        return value[index]
    }

    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence =
        value.subSequence(startIndex, endIndex)
}

fun lineSequenceForJava(value: String): Sequence<String> = value.lineSequence()

fun caseHistoricalJvmStringLineSequence() {
    println("basic:" + "a\nb".lineSequence().count())
    println("lf:" + "a\nb".lineSequence().toList())
    println("crlf:" + "a\r\nb".lineSequence().toList())
    println("trailing:" + "a\nb\n".lineSequence().toList())
    println("empty-count:" + "".lineSequence().count())
    println("empty-first:<" + "".lineSequence().first() + ">")
    println("cr:" + "a\rb".lineSequence().toList())

    val charSequence: CharSequence = "one\ntwo"
    println("char-sequence:" + charSequence.lineSequence().toList())

    val sequence = "first\nsecond\nthird".lineSequence()
    println("lazy-first:" + sequence.first())
    println("lazy-take:" + sequence.take(2).toList())
    println("lazy-repeat:" + sequence.toList())

    val tracked = TrackingCharSequence("first\nsecond")
    val trackedLines = tracked.lineSequence()
    println("lazy-before:" + tracked.characterReads)
    println("lazy-tracked-first:" + trackedLines.first())
    println("lazy-after-first:" + tracked.characterReads)
}

private fun case_sequence_builder_lexical_scope() {
    println(sequence { for (value in 0 until 3) yield(value) }.count())
    println(sequence<Int> { for (value in 0 until 3) yield(value) }.count())

    val value = "outer"
    println(sequence { for (value in 0..2) yield(value) }.toList())
    println(sequence { val value = 7; yield(value) }.first())
    println(sequence {
        for (value in listOf(1, 2)) yieldAll(listOf(value))
    }.toList())
    println(sequence {
        for (value in 0 until 2) {
            for (value in 2 until 3) yield(value)
        }
    }.toList())
    println(iterator { for (value in 0 until 3) yield(value) }.next())
    println(iterator<Int> { val value = 7; yield(value) }.next())
    println(sequence { for (value in 'a'..'c') yield(value) }.toList())
    println(sequence { val value: Int? = null; yield(value) }.first())
    println(value)
}

private fun case_sequence_lazy_windows() {
    var sourceReads = 0
    var selectors = 0
    val input = sequenceOf(1, 2, 2, 3, 4, 5).onEach { sourceReads++ }
    val selected = input.drop(1).take(4).distinctBy { selectors++; it % 2 }
    println("$sourceReads/$selectors")
    println(selected.toList())
    println("$sourceReads/$selectors")
    println(selected.toList())
    println("$sourceReads/$selectors")
    println(input.takeWhile { it < 3 }.toList())
    println(input.dropWhile { it < 3 }.toList())
    println(input.distinct().toList())
    println(input.chunked(4).toList())
    println(input.chunked(4) { it.sum() }.toList())
    println(input.windowed(size = 3, step = 2, partialWindows = true).toList())
    println(input.windowed(size = 2) { it.joinToString(":") }.take(2).toList())
    println(input.zip(sequenceOf("a", "b")).toList())
    println(input.zip(sequenceOf("a", "b")) { v, s -> "$s$v" }.toList())
    println(input.zipWithNext().take(2).toList())
    println(input.zipWithNext { v, w -> w - v }.take(2).toList())
    try { input.windowed(size = 0); println("unexpected") } catch (_: IllegalArgumentException) { println("invalid-window") }
    try { input.take(-1); println("unexpected") } catch (_: IllegalArgumentException) { println("invalid-count") }
}

private fun case_sequence_chunked_windowed_invalid_size() {
    val seq = sequenceOf(1, 2, 3, 4, 5)

    try {
        seq.chunked(-1).toList()
        println("no exception from chunked(-1)")
    } catch (e: IllegalArgumentException) {
        println("chunked(-1): ${e.message}")
    }

    try {
        seq.chunked(0).toList()
        println("no exception from chunked(0)")
    } catch (e: IllegalArgumentException) {
        println("chunked(0): ${e.message}")
    }

    try {
        seq.windowed(-1).toList()
        println("no exception from windowed(-1)")
    } catch (e: IllegalArgumentException) {
        println("windowed(-1): ${e.message}")
    }

    try {
        seq.windowed(2, -1).toList()
        println("no exception from windowed(2, -1)")
    } catch (e: IllegalArgumentException) {
        println("windowed(2, -1): ${e.message}")
    }

    // Positive-path sanity check alongside the negative-path regression guard.
    println(seq.chunked(2).toList())
    println(seq.windowed(2).toList())
}

private fun case_sequence_chunked_windowed_transform() {
    val seq = sequenceOf(1, 2, 3, 4, 5)

    // Basic transform overloads, all arguments explicit.
    println(seq.chunked(2) { chunk -> chunk.sum() }.toList())
    println(seq.windowed(3, 1, false) { window -> window.sum() }.toList())

    // Trailing lambda with defaulted middle parameters skipped.
    println(seq.windowed(3) { window -> window.sum() }.toList())
    println(seq.windowed(2, 2) { window -> window.sum() }.toList())

    // Captured variable inside the transform lambda, with and without
    // defaulted middle parameters skipped.
    val bonus = 100
    println(seq.chunked(2) { chunk -> chunk.sum() + bonus }.toList())
    println(seq.windowed(3) { window -> window.sum() + bonus }.toList())
    println(seq.windowed(3, 1, false) { window -> window.sum() + bonus }.toList())

    // Empty receiver.
    println(emptySequence<Int>().chunked(2) { it.sum() }.toList())
    println(emptySequence<Int>().windowed(2) { it.sum() }.toList())

    // Validation still throws and is still catchable by the caller's
    // try/catch for the transform-taking overloads.
    try {
        seq.chunked(0) { it.sum() }.toList()
        println("no exception from chunked(0) transform")
    } catch (e: IllegalArgumentException) {
        println("chunked(0) transform: ${e.message}")
    }
    try {
        seq.windowed(0) { it.sum() }.toList()
        println("no exception from windowed(0) transform")
    } catch (e: IllegalArgumentException) {
        println("windowed(0) transform: ${e.message}")
    }
}

private class ScalarExtremeRank(val key: Int, val name: String) : Comparable<ScalarExtremeRank> {
    override fun compareTo(other: ScalarExtremeRank): Int = key.compareTo(other.key)
    override fun toString(): String = name
}
private fun case_sequence_scalar_extrema() {
    val d = sequenceOf(-0.0, 0.0)
    println(d.min())
    println(d.max())
    println(d.minOrNull())
    println(d.maxOrNull())
    val f = sequenceOf(-0.0f, 0.0f)
    println(f.min())
    println(f.max())
    println(f.minOrNull())
    println(f.maxOrNull())
    println(sequenceOf(Double.NaN, 4.0).min().isNaN())
    println(sequenceOf(4.0, Double.NaN).max().isNaN())
    println(sequenceOf(Float.NaN, 4.0f).min().isNaN())
    println(sequenceOf(4.0f, Float.NaN).max().isNaN())
    println(emptySequence<Double>().minOrNull())
    println(emptySequence<Float>().maxOrNull())
    try { emptySequence<Double>().min(); println("unexpected") }
    catch (error: NoSuchElementException) { println("empty-double"); println(error.message) }
    try { emptySequence<Float>().max(); println("unexpected") }
    catch (error: NoSuchElementException) { println("empty-float"); println(error.message) }
    val marks = mutableListOf<String>()
    val ranks = sequenceOf(ScalarExtremeRank(2, "first-max"), ScalarExtremeRank(1, "first-min"), ScalarExtremeRank(2, "second-max"), ScalarExtremeRank(1, "second-min")).onEach { marks.add(it.name) }
    println(ranks.min())
    println(ranks.max())
    println(ranks.minOrNull())
    println(ranks.maxOrNull())
    println(marks)
    try { emptySequence<String>().max(); println("unexpected") }
    catch (error: NoSuchElementException) { println("empty-comparable"); println(error.message) }
    try { emptySequence<Double>().max(); println("unexpected") }
    catch (error: NoSuchElementException) { println("empty-double-max"); println(error.message) }
    try { emptySequence<Float>().min(); println("unexpected") }
    catch (error: NoSuchElementException) { println("empty-float-min"); println(error.message) }
    try { emptySequence<String>().min(); println("unexpected") }
    catch (error: NoSuchElementException) { println("empty-comparable-min"); println(error.message) }
}

private fun <T> sequenceDistinctTrace(values: Array<T>, trace: MutableList<String>): Sequence<T> =
    object : Sequence<T> {
        override fun iterator(): Iterator<T> {
            trace.add("iterator")
            return object : Iterator<T> {
                private var index = 0
                override fun hasNext(): Boolean { trace.add("has:$index"); return index < values.size }
                override fun next(): T { trace.add("pull:$index"); return values[index++] }
            }
        }
    }

@OptIn(ExperimentalStdlibApi::class)
private fun escapeSequenceDistinctBy(values: Sequence<Int>): Int {
    values.allDistinctBy { x -> if (x > 0) return x; x }
    return -1
}

@OptIn(ExperimentalStdlibApi::class)
private fun caseSequenceDistinctQuantifiers() {
    for (values in listOf(
        emptyArray<Any?>(), arrayOf<Any?>(null), arrayOf<Any?>(null, null),
        arrayOf<Any?>("a", null, "b"), arrayOf<Any?>("a", "b", "a", "c"),
        arrayOf<Any?>(Double.NaN, Double.NaN), arrayOf<Any?>(-0.0, 0.0)
    )) {
        val trace = mutableListOf<String>()
        println("${sequenceDistinctTrace(values, trace).allDistinct()}:$trace")
    }
    for (values in listOf(emptyArray<String?>(), arrayOf<String?>(null), arrayOf<String?>("a", null, "bb"), arrayOf<String?>("a", "b", "cc"))) {
        val trace = mutableListOf<String>()
        println("${sequenceDistinctTrace(values, trace).allDistinctBy(selector = { x -> trace.add("select:$x"); x?.length })}:$trace")
    }
    val values = arrayOf("a", "bb", "ccc")
    val trace = mutableListOf<String>()
    println("${sequenceDistinctTrace(values, trace).allDistinctBy { x -> trace.add("select:$x"); if (x == "a") values[1] = "changed"; x.length }}:$trace:${values.toList()}")
    trace.clear()
    try { sequenceDistinctTrace(values, trace).allDistinctBy { x -> trace.add("select:$x"); if (x == "changed") throw IllegalStateException("stop"); x.length } }
    catch (e: IllegalStateException) { println("${e.message}:$trace") }
    println(escapeSequenceDistinctBy(sequenceOf(-1, 4, 8)))
}

private fun case_sequence_distinct_reiterate() {
    val distinct = sequenceOf(1, 2, 1, 3, 2).distinct()
    println(distinct.toList())
    println(distinct.toList())

    val byLength = sequenceOf("a", "bb", "c", "dd", "eee").distinctBy { it.length }
    println(byLength.toList())
    println(byLength.toList())

    val withNull = sequenceOf<String?>(null, "x", null, "x", "y").distinct()
    println(withNull.toList())
    println(withNull.count())

    val outer = distinct.iterator()
    val inner = distinct.iterator()
    println("${outer.next()} ${inner.next()} ${outer.next()} ${inner.next()}")

    var firstRead = true
    val failingSource = Sequence {
        object : Iterator<String?> {
            var index = 0
            override fun hasNext(): Boolean = index < 2
            override fun next(): String? {
                if (firstRead) {
                    firstRead = false
                    throw IllegalStateException("source failure")
                }
                return if (index++ == 0) null else "x"
            }
        }
    }
    val failingDistinct = failingSource.distinct().iterator()
    try { failingDistinct.hasNext(); println("unexpected") } catch (e: IllegalStateException) { println(e.message) }
    try { failingDistinct.hasNext(); println("unexpected") } catch (e: IllegalArgumentException) { println(e.message) }
    println(failingDistinct.next())
    println(failingDistinct.hasNext())
    println(failingDistinct.next())
    println(failingDistinct.hasNext())

    var firstSelect = true
    val failingBy = sequenceOf("a", "b", "b", "c").distinctBy {
        if (firstSelect) {
            firstSelect = false
            throw IllegalStateException("selector failure")
        }
        it
    }.iterator()
    try { failingBy.next(); println("unexpected") } catch (e: IllegalStateException) { println(e.message) }
    try { failingBy.hasNext(); println("unexpected") } catch (e: IllegalArgumentException) { println(e.message) }
    println(failingBy.next())
    println(failingBy.hasNext())
    println(failingBy.next())
    println(failingBy.hasNext())
}

private fun case_sequence_drop_distinct_zip() {
    val d = sequenceOf(1, 2, 3, 4, 5).drop(2).toList()
    println(d)

    val u = sequenceOf(1, 2, 2, 3, 3, 3).distinct().toList()
    println(u)

    val z = sequenceOf("a", "b", "c").zip(sequenceOf(1, 2, 3)).toList()
    println(z)
    val trace = mutableListOf<String>()
    fun observed(label: String, values: List<String?>, failFirst: Boolean): Sequence<String?> = Sequence {
        trace.add("$label:iterator")
        val cursor = values.iterator()
        var failed = false
        object : Iterator<String?> {
            override fun hasNext(): Boolean {
                trace.add("$label:hasNext")
                return cursor.hasNext()
            }
            override fun next(): String? {
                trace.add("$label:next")
                if (failFirst && !failed) {
                    failed = true
                    error("$label:next failed")
                }
                return cursor.next()
            }
        }
    }
    val paired = observed("left", listOf(null, "b"), false).zip(observed("right", listOf("x", "y", "z"), true))
    println(trace)
    val first = paired.iterator()
    println(first.hasNext())
    println(first.hasNext())
    try {
        println(first.next())
    } catch (e: IllegalStateException) {
        println(e.message)
    }
    println(first.next())
    println(first.hasNext())
    val second = paired.iterator()
    println(second.hasNext())
    println(trace)
}

private fun case_sequence_element_access() {
    val trace = mutableListOf<String>()
    val input = sequenceOf("a","b","c").onEach { trace.add(it) }
    println(input.elementAt(index = 1))
    println(trace)
    trace.clear()
    println(input.elementAtOrNull(index = -1))
    println(trace)
    try { input.elementAt(-1); println("unexpected") } catch (_: IndexOutOfBoundsException) { println("negative") }
    println(trace)
    println(input.elementAtOrNull(index = 9))
    println(trace)
    println(sequenceOf<String?>(null).elementAtOrNull(0))
    println(emptySequence<Int>().elementAtOrNull(0))
}

private fun case_sequence_edge_cases() {
    val generated = generateSequence(1) { current -> if (current >= 3) null else current + 1 }
    println(generated.take(2).toList())

    val filtered = sequenceOf(1, 2, 3, 4)
        .map { it * 2 }
        .filter { it % 4 == 0 }

    println(filtered.take(1).toList())
    println(filtered.toList())
}

// KSP-651: source-backed sequence factory overloads and lifecycle semantics.
private fun exitFromFind(values: Sequence<Int>): Int {
    values.find { if (it == 2) return 42; false }
    return -1
}
private fun case_sequence_inline_find() {
    var reads = 0
    val source = sequenceOf(1, 2, 3).map { reads++; it }
    println(source.find { it == 2 })
    println(reads)
    println(source.find { it == 9 })
    println(reads)
    println(emptySequence<Int>().find { true })
    println(sequenceOf<String?>(null, "one").find { it == null })
    println(exitFromFind(sequenceOf(1,2,3)))
}

private fun case_sequence_factories_source_backed() {
    val repeated = generateSequence({
        10
    }) { if (it > 1) it / 2 else null }
    println(repeated.toList())

    val nullSeed: Int? = null
    println(generateSequence(nullSeed) { it + 1 }.toList())
}

private fun case_sequence_flat_transforms() {
    for (failAt in listOf("none", "outer-init", "transform:0:0", "inner-h:0:0", "inner-n:0:0", "inner-h:0:1")) {
        val trace = mutableListOf<String>()
        var failed = false
        val record: (String) -> Unit = { event ->
            trace.add(event)
            if (!failed && event == failAt) {
                failed = true
                throw IllegalStateException(event)
            }
        }
        val source = Sequence {
            record("outer-init")
            object : Iterator<Int> {
                var index = 0
                override fun hasNext(): Boolean {
                    record("outer-h:$index")
                    return index < 2
                }
                override fun next(): Int {
                    val current = index++
                    record("outer-n:$current")
                    return current
                }
            }
        }
        val transform: (Int, Int) -> Sequence<String?> = { index, value ->
            record("transform:$index:$value")
            Sequence {
                record("inner-init:$value")
                object : Iterator<String?> {
                    var position = 0
                    override fun hasNext(): Boolean {
                        record("inner-h:$value:$position")
                        return position < 2
                    }
                    override fun next(): String? {
                        val current = position++
                        record("inner-n:$value:$current")
                        return if (current == 0) null else "$value:$current"
                    }
                }
            }
        }
        try {
            val cursor = source.flatMapIndexed(transform).iterator()
            trace.add("created")
            for (op in "hhnhnnhhhnhnnhnh") {
                try {
                    if (op == 'h') trace.add("has:${cursor.hasNext()}")
                    else trace.add("next:${cursor.next()}")
                } catch (e: IllegalStateException) {
                    trace.add("failure:${e.message}")
                } catch (_: NoSuchElementException) {
                    trace.add("end")
                }
            }
        } catch (e: IllegalStateException) {
            trace.add("creation failure:${e.message}")
        }
        println(trace)
    }

    var visits = 0
    val input = sequenceOf(1, 2, 3)
    val toSequence: (Int) -> Sequence<String> = { n -> visits++; if (n == 1) emptySequence() else sequenceOf("s$n", "e$n") }
    val toList: (Int) -> Iterable<String> = { n -> visits++; if (n == 1) emptyList() else listOf("l$n", "e$n") }
    val seq = input.flatMap(toSequence)
    val list = input.flatMap(toList)
    println(visits)
    println(seq.take(1).toList())
    println(visits)
    println(list.take(2).toList())
    println(visits)
    println(seq.toList())
    println(visits)
    println(sequenceOf(emptySequence<Int>(), sequenceOf(1, 2), sequenceOf(3)).flatten().toList())
    println(sequenceOf(emptyList<Int>(), listOf(1, 2), listOf(3)).flatten().toList())
    println(input.flatMap { sequenceOf(it, -it) }.toList())
    println(input.flatMap { listOf(it, -it) }.toList())

    val trace = mutableListOf<String>()
    val observedSource = Sequence {
        object : Iterator<Int> {
            var index = 0
            override fun hasNext(): Boolean {
                trace.add("outer-h:$index")
                return index < 2
            }
            override fun next(): Int {
                trace.add("outer-n:$index")
                return index++
            }
        }
    }
    val observedTransform: (Int) -> Iterable<String?> = { outer ->
        trace.add("transform:$outer")
        Iterable {
            trace.add("inner-init:$outer")
            object : Iterator<String?> {
                var consumed = false
                var firstProbe = true
                override fun hasNext(): Boolean {
                    trace.add("inner-h:$outer")
                    if (outer == 0 && firstProbe) {
                        firstProbe = false
                        throw IllegalStateException("first inner probe")
                    }
                    return !consumed
                }
                override fun next(): String? {
                    trace.add("inner-n:$outer")
                    consumed = true
                    return null
                }
            }
        }
    }
    val observed = observedSource.flatMap(observedTransform).iterator()
    try { observed.hasNext(); println("unexpected") } catch (e: IllegalStateException) { println(e.message) }
    println(observed.hasNext())
    println(observed.hasNext())
    println(observed.next())
    println(observed.hasNext())
    println(observed.hasNext())
    try { observed.next(); println("unexpected") } catch (_: NoSuchElementException) { println("end") }
    println(trace)
}

private fun case_sequence_forEach_flatMap() {
    sequenceOf(1, 2, 3).forEach { print(it) }
    println()

    val result = sequenceOf(1, 2, 3).flatMap { sequenceOf(it, it * 10) }.toList()
    println(result)

    for (failAt in listOf("none", "outer-h:1", "transform:1", "inner-init:0", "inner-h:0:0", "inner-n:0:0")) {
        val trace = mutableListOf<String>()
        var failed = false
        val record: (String) -> Unit = { event ->
            trace.add(event)
            if (!failed && event == failAt) {
                failed = true
                throw IllegalStateException(event)
            }
        }
        val source = Sequence {
            record("outer-init")
            object : Iterator<Int> {
                var index = 0
                override fun hasNext(): Boolean {
                    record("outer-h:$index")
                    return index < 3
                }
                override fun next(): Int {
                    val current = index++
                    record("outer-n:$current")
                    return current
                }
            }
        }
        val transform: (Int) -> Sequence<String?> = { outer ->
            record("transform:$outer")
            Sequence {
                record("inner-init:$outer")
                object : Iterator<String?> {
                    var index = 0
                    override fun hasNext(): Boolean {
                        record("inner-h:$outer:$index")
                        return index < if (outer == 1) 0 else 2
                    }
                    override fun next(): String? {
                        val current = index++
                        record("inner-n:$outer:$current")
                        return if (current == 0) null else "$outer:$current"
                    }
                }
            }
        }
        val iterator = source.flatMap(transform).iterator()
        for (op in "hhnhnnhhhnhnnhnh") {
            try {
                if (op == 'h') trace.add("has:${iterator.hasNext()}")
                else trace.add("next:${iterator.next()}")
            } catch (e: IllegalStateException) {
                trace.add("failure:${e.message}")
            } catch (_: NoSuchElementException) {
                trace.add("end")
            }
        }
        println(trace)
    }
}

// Deliberately asymmetric equality exposes which operand owns Sequence.contains' comparison.
private class SequenceContainsDirectional(
    val label: String, private val accepts: Boolean, private val equalityCalls: MutableList<String>
) {
    override fun equals(other: Any?): Boolean {
        equalityCalls.add(label)
        return other is SequenceContainsDirectional && accepts
    }

    override fun hashCode(): Int = 0
}

private fun case_sequence_contains() {
    val trace = mutableListOf<String>()
    val input = sequenceOf("a","b","c").onEach { trace.add(it) }
    println("b" in input)
    println(trace)
    trace.clear()
    println(input.contains(element = "absent"))
    println(trace)
    println(null in sequenceOf<String?>("present", null))
    println("no" in emptySequence<String>())

    val equalityCalls = mutableListOf<String>()
    val pulled = mutableListOf<String>()
    val accepts = SequenceContainsDirectional("accepts", true, equalityCalls)
    val rejects = SequenceContainsDirectional("rejects", false, equalityCalls)
    val asymmetric = sequenceOf(rejects, accepts).onEach { pulled.add(it.label) }
    println(asymmetric.contains(element = accepts))
    println(equalityCalls)
    println(pulled)
    equalityCalls.clear()
    println(rejects in sequenceOf(accepts))
    println(equalityCalls)
}

private fun case_sequence_generator_unbounded() {
    for (size in listOf(99999, 100000, 100001, 150000)) {
        println(generateSequence(0) { it + 1 }.take(size).last())
    }

    val finite = generateSequence(0) { if (it < 149999) it + 1 else null }
    println(finite.count())
    println(finite.last())
    val materialized = finite.toList()
    println(materialized.size)
    println(materialized.last())

    var calls = 0
    println(generateSequence(0) { calls++; it + 1 }.take(150000).last())
    println(calls)
    println(generateSequence(0) { it + 1 }.filter { it >= 150000 }.first())
    println(generateSequence(0) { it + 1 }.first { it > 100000 })
    println(generateSequence(0) { it + 1 }.firstOrNull())
    println(generateSequence(0) { it + 1 }.firstOrNull { it > 100000 })
    println(generateSequence(0) { it + 1 }.drop(150000).take(1).last())

    var next = 0
    println(generateSequence {
        val value = next
        next += 1
        value
    }.take(150000).last())
    println(next)
    next = 0
    val nullableList = generateSequence {
        if (next < 150000) {
            val value = next
            next += 1
            value
        } else null
    }.toList()
    println(nullableList.size)
    println(nullableList.last())

    val iterator = generateSequence(0) { if (it < 149999) it + 1 else null }.iterator()
    var seen = 0
    var last = -1
    while (iterator.hasNext()) {
        last = iterator.next()
        seen++
    }
    println(seen)
    println(last)

    next = 0
    val nullableIterator = generateSequence {
        if (next < 150000) {
            val value = next
            next += 1
            value
        } else null
    }.iterator()
    seen = 0
    while (nullableIterator.hasNext()) {
        last = nullableIterator.next()
        seen++
    }
    println(seen)
    println(last)

    println(sequence {
        var value = 0
        while (true) yield(value++)
    }.take(150000).last())
    println(sequence {
        for (value in 0 until 150000) yield(value)
    }.count())

    try {
        generateSequence(0) {
            if (it == 100000) throw IllegalStateException("past former limit")
            it + 1
        }.take(150000).toList()
    } catch (e: IllegalStateException) {
        println(e.message)
    }
}

private class TraceConcatSequence(private val label: String, private val values: List<Int>, private val trace: MutableList<String>) : Sequence<Int> {
    override fun iterator(): Iterator<Int> {
        trace.add("$label:iterator")
        return object : Iterator<Int> {
            var index = 0
            override fun hasNext(): Boolean {
                trace.add("$label:has:$index")
                return index < values.size
            }
            override fun next(): Int {
                trace.add("$label:next:$index")
                if (index >= values.size) throw NoSuchElementException()
                return values[index++]
            }
        }
    }
}

private fun traceConcatCursor(sequence: Sequence<Int>, trace: MutableList<String>) {
    val cursor = sequence.iterator()
    println(trace)
    println("${cursor.hasNext()}:${cursor.hasNext()}:$trace")
    println("${cursor.next()}:$trace")
    println("${cursor.next()}:$trace")
    println("${cursor.hasNext()}:${cursor.hasNext()}:$trace")
    try { cursor.next() } catch (e: NoSuchElementException) { println("exhausted:$trace") }
}

private fun case_sequence_concat_join() {
    val trace = mutableListOf<String>()
    val left = sequenceOf("a", "b").onEach { trace.add("L$it") }
    val right = sequenceOf("r", "s").onEach { trace.add("R$it") }
    val both = left + right
    println(trace)
    println(both.take(1).toList())
    println(trace)
    trace.clear()
    println(both.toList())
    println(trace)
    println((sequenceOf("x") + listOf("y")).toList())
    println((sequenceOf("x") + arrayOf("y")).toList())
    println((sequenceOf("x") + "y").toList())
    println(both.joinToString(separator = "/", prefix = "{", postfix = "}", limit = 2, truncated = "END") { it.uppercase() })
    println(emptySequence<String>().joinToString(prefix = "<", postfix = ">"))
    for (failAt in listOf("none", "transform:0:0", "inner-h:0:0", "inner-h:0:1", "inner-n:0:0")) {
        val indexedTrace = mutableListOf<String>()
        var failed = false
        val record: (String) -> Unit = { event ->
            indexedTrace.add(event)
            if (!failed && event == failAt) {
                failed = true
                throw IllegalStateException(event)
            }
        }
        val indexedSource = TraceConcatSequence("O", listOf(0, 1), indexedTrace)
        val indexedTransform: (Int, Int) -> Iterable<Int?> = { index, value ->
            record("transform:$index:$value")
            Iterable {
                record("inner-init:$value")
                object : Iterator<Int?> {
                    var position = 0
                    override fun hasNext(): Boolean {
                        record("inner-h:$value:$position")
                        return position < 2
                    }
                    override fun next(): Int? {
                        val current = position++
                        record("inner-n:$value:$current")
                        return if (current == 0) null else value
                    }
                }
            }
        }
        val cursor = indexedSource.flatMapIndexed(indexedTransform).iterator()
        indexedTrace.add("created")
        for (op in "hhnhnnhhhnhnnhnh") {
            try {
                if (op == 'h') indexedTrace.add("has:${cursor.hasNext()}")
                else indexedTrace.add("next:${cursor.next()}")
            } catch (e: IllegalStateException) {
                indexedTrace.add("failure:${e.message}")
            } catch (_: NoSuchElementException) {
                indexedTrace.add("end")
            }
        }
        println(indexedTrace)
    }
    val cursorTrace = mutableListOf<String>()
    val observedLeft = TraceConcatSequence("L", listOf(1), cursorTrace)
    val observedRight = TraceConcatSequence("R", listOf(2), cursorTrace)
    traceConcatCursor(observedLeft + observedRight, cursorTrace)
    cursorTrace.clear()
    val emptyChild = TraceConcatSequence("E", emptyList(), cursorTrace)
    traceConcatCursor(sequenceOf(emptyChild, observedLeft, observedRight).flatten(), cursorTrace)
    cursorTrace.clear()
    val observedOuter = TraceConcatSequence("O", listOf(0, 1, 2), cursorTrace)
    val iterableChildren: Sequence<Iterable<Int>> = observedOuter.map { value ->
        cursorTrace.add("child:$value")
        if (value == 0) {
            Iterable {
                cursorTrace.add("failed:iterator")
                object : Iterator<Int> {
                    var firstProbe = true
                    var consumed = false
                    override fun hasNext(): Boolean {
                        cursorTrace.add("failed:has")
                        if (firstProbe) {
                            firstProbe = false
                            throw IllegalStateException("first child probe")
                        }
                        return !consumed
                    }
                    override fun next(): Int {
                        cursorTrace.add("failed:next")
                        consumed = true
                        return 0
                    }
                }
            }
        } else {
            Iterable { TraceConcatSequence("I$value", listOf(value), cursorTrace).iterator() }
        }
    }
    val iterableCursor = iterableChildren.flatten().iterator()
    try { iterableCursor.hasNext(); println("unexpected") } catch (e: IllegalStateException) { println(e.message) }
    println("${iterableCursor.hasNext()}:${iterableCursor.hasNext()}:$cursorTrace")
    println("${iterableCursor.next()}:$cursorTrace")
    println("${iterableCursor.next()}:$cursorTrace")
    println("${iterableCursor.hasNext()}:${iterableCursor.hasNext()}:$cursorTrace")
    try { iterableCursor.next(); println("unexpected") } catch (_: NoSuchElementException) { println("exhausted:$cursorTrace") }
    cursorTrace.clear()
    val once = observedLeft.constrainOnce()
    val composed = once + observedRight
    val unused = composed.iterator()
    println(unused.hasNext())
    val another = try { composed.iterator(); "created" } catch (e: IllegalStateException) { "claimed" }
    println(another)
    println(cursorTrace)
}

private fun case_sequence_join_to_string() {
    println(sequenceOf(1, 2, 3).joinToString(", "))
    println(sequenceOf("a", "b", "c").joinToString("-"))
    println(listOf<String>().asSequence().joinToString(prefix = "<", postfix = ">"))
    println(sequenceOf(1, 2, 3).joinToString(separator = ":", prefix = "[", postfix = "]"))
    println(sequenceOf(1, 2, 3).joinToString { (it * 10).toString() })
    println(sequenceOf(1, 2, 3).joinToString(",") { (it * 10).toString() })
    println(sequenceOf(1, 2, 3).joinToString(",", "[", "]") { (it * 10).toString() })
}

// STDLIB-563: Verify that sequence {} builder is lazy.
// Side effects in the builder should only execute when elements are consumed.
private fun case_sequence_shared_map_filter() {
    val trace = mutableListOf<String>()
    val input = sequenceOf(10, 20, 30)
    val filtered = input.onEach { trace.add("source:$it") }
        .map { trace.add("map:$it"); it + 1 }
        .mapIndexed { index, value -> trace.add("indexed:$index"); value + index }
        .filter { trace.add("filter:$it"); it < 30 }
        .onEachIndexed { i, v -> trace.add("sink:$i=$v") }
    println(trace)
    println(filtered.take(1).toList())
    println(trace)
    trace.clear()
    println(filtered.toList())
    println(trace)
    println(input.filterIndexed { i, _ -> i != 1 }.toList())
    println(input.filterNot { it == 20 }.toList())
    println(input.mapNotNull { if (it == 20) null else "n$it" }.toList())
    println(input.mapIndexedNotNull { i, n -> if (i == 1) null else "${i}:$n" }.toList())
    println(sequenceOf<String?>(null, "a", null, "b").filterNotNull().toList())
    var reads = 0
    val once = sequenceOf(1, 2, 3).onEach { reads++ }.mapNotNull { if (it == 1) null else it }.iterator()
    println(once.hasNext())
    println(once.hasNext())
    println(reads)
    println(once.next())
    println(reads)
    trace.clear()
    var thrown = false
    val observed = Sequence {
        trace.add("iterator")
        listOf<String?>(null, "skip", "stop", "a").iterator()
    }.filterNot { item ->
        trace.add("predicate:$item")
        if (item == "stop" && !thrown) {
            thrown = true
            error("predicate failed")
        }
        item == "skip"
    }
    println(trace)
    val first = observed.iterator()
    println(first.hasNext())
    println(first.hasNext())
    println(first.next())
    try {
        println(first.hasNext())
    } catch (e: IllegalStateException) {
        println(e.message)
    }
    println(first.next())
    println(first.hasNext())
    println(observed.toList())
    println(trace)
}

private fun case_sequence_indexed_map_retry_order() {
    for (filtering in listOf(false, true)) {
        for (failAt in listOf("none", "source", "transform")) {
            val trace = mutableListOf<String>()
            var failed = false
            val source = Sequence {
                trace.add("iterator")
                object : Iterator<Int> {
                    var position = 0
                    override fun hasNext(): Boolean {
                        trace.add("has:$position")
                        return position < 3
                    }
                    override fun next(): Int {
                        trace.add("source:$position")
                        if (position >= 3) throw NoSuchElementException()
                        if (!failed && failAt == "source") {
                            failed = true
                            throw IllegalStateException("source")
                        }
                        return position++
                    }
                }
            }
            val transform: (Int, Int) -> String? = { index, value ->
                trace.add("transform:$index:$value")
                if (!failed && failAt == "transform") {
                    failed = true
                    throw IllegalStateException("transform")
                }
                if (value == 1) null else "$index:$value"
            }
            val cursor: Iterator<String?> = if (filtering) {
                source.mapIndexedNotNull(transform).iterator()
            } else {
                source.mapIndexed(transform).iterator()
            }
            for (op in "hhnnhhnnhn") {
                try {
                    if (op == 'h') trace.add("has-result:${cursor.hasNext()}")
                    else trace.add("next-result:${cursor.next()}")
                } catch (failure: IllegalStateException) {
                    trace.add("failure:${failure.message}")
                } catch (_: NoSuchElementException) {
                    trace.add("end")
                }
            }
            println(trace)
        }
    }
}

private fun case_sequence_lazy_eval() {
    // Basic sequence builder: yield values one at a time
    val seq = sequence {
        yield(1)
        yield(2)
        yield(3)
    }
    println(seq.toList())

    // take(2) should not force evaluation beyond the 2nd element
    val seq2 = sequence {
        yield(10)
        yield(20)
        yield(30)
        yield(40)
    }
    println(seq2.take(2).toList())

    // map + filter chain on sequence builder
    val seq3 = sequence {
        yield(1)
        yield(2)
        yield(3)
        yield(4)
        yield(5)
    }
    println(seq3.filter { it % 2 == 0 }.map { it * 10 }.toList())

    // first() should only need one element
    val seq4 = sequence {
        yield(100)
        yield(200)
    }
    println(seq4.first())

    // yieldAll inside sequence builder
    val seq5 = sequence {
        yield(1)
        yieldAll(listOf(2, 3, 4))
        yield(5)
    }
    println(seq5.toList())

    // Nested yields with loop
    val seq6 = sequence {
        for (i in 1..5) {
            yield(i * i)
        }
    }
    println(seq6.toList())
    println(seq6.take(3).toList())
}

// KSP-441: source 実装の transform をネストさせたケース。内側の map/flatMap は
// 外側のラムダ本体が inline 展開された後に初めて現れるため、inline lowering を
// 1 回しか回さないと `undefined reference to 'map'` でリンクに失敗していた。
// 併せて遅延評価（消費した分しか transform が走らない）も固定する。
private fun case_sequence_filter_not_null() {
    val reads = mutableListOf<String?>()
    val filtered = sequenceOf<String?>(null, "a", null, "b").onEach { reads.add(it) }.filterNotNull()
    println(reads)
    val iter = filtered.iterator()
    println(iter.hasNext())
    println(iter.hasNext())
    println(reads)
    println(iter.next())
    println(reads)
    println(iter.next())
    println(iter.hasNext())
    println(emptySequence<String?>().filterNotNull().toList())
}

private fun case_sequence_nested_transform_lazy() {
    val base = sequenceOf(1, 2)
    println(base.map { x -> sequenceOf(x).map { y -> y + 1 }.toList() }.toList())
    println(base.flatMap { x -> sequenceOf(x).flatMap { y -> sequenceOf(y, y + 100) } }.toList())
    println(base.flatMap { x -> sequenceOf(x).map { y -> y * 10 } }.toList())

    var mapped = 0
    val lazyMapped = generateSequence(1) { it + 1 }.map { mapped++; it * 2 }
    println(lazyMapped.take(3).toList())
    println(mapped)

    var flattened = 0
    val lazyFlatMapped = generateSequence(1) { it + 1 }.flatMap { flattened++; sequenceOf(it, -it) }
    println(lazyFlatMapped.take(4).toList())
    println(flattened)

    var filtered = 0
    val lazyFiltered = generateSequence(1) { it + 1 }.filter { filtered++; it % 2 == 0 }
    println(lazyFiltered.take(2).toList())
    println(filtered)
}

private fun case_sequence_of_generate() {
    // sequenceOf: basic
    val s1 = sequenceOf(1, 2, 3).toList()
    println(s1)

    // sequenceOf: single element
    val single = sequenceOf(42).toList()
    println(single)

    // sequenceOf: strings
    val strs = sequenceOf("hello", "world").toList()
    println(strs)

    // sequenceOf: count and first/last
    println(sequenceOf(10, 20, 30).count())
    println(sequenceOf(10, 20, 30).first())
    println(sequenceOf(10, 20, 30).last())

    // generateSequence: with null termination
    val s2 = generateSequence(1) { if (it < 16) it * 2 else null }.toList()
    println(s2)

    // generateSequence: infinite with take
    val s3 = generateSequence(1) { it * 2 }.take(5).toList()
    println(s3)

    // generateSequence: seed function (nullable seed)
    val s4 = generateSequence({ 10 }) { if (it > 1) it / 2 else null }.toList()
    println(s4)

    // A null-only producer still infers the empty sequence without a second overload.
    println(generateSequence { null }.toList())
    val empty: Sequence<Nothing> = generateSequence { null }
    println(empty.toList())

    // chained operations on sequenceOf
    val chained = sequenceOf(1, 2, 3, 4, 5)
        .filter { it % 2 != 0 }
        .map { it * it }
        .toList()
    println(chained)
}

private fun <T> Iterator<T>.identityThroughReceiver(): Iterator<T> = iterator()
private fun case_iterator_identity_scope() {
    val iter = listOf<Int?>(1, null, 3).iterator()
    val view = iter.iterator()
    println(iter === view)
    println(iter === iter.identityThroughReceiver())
    println(view.next())
    println(iter.next())
    val rest = mutableListOf<Int?>()
    for (item in iter) rest.add(item)
    println(rest)
    println(view.hasNext())
    val list = listOf(4, 5)
    println(list.iterator().next())
    println(list.iterator() === list.iterator())
}

private fun case_sequence_single() {
    println(sequenceOf(42).single())
    println(sequenceOf("only").single())
}

private fun case_sequence_single_or_null() {
    println(sequenceOf(42).singleOrNull() ?: -1)
    println(emptySequence<Int>().singleOrNull() ?: -1)
    println(sequenceOf(1, 2).singleOrNull() ?: -1)
    println(sequenceOf("only").singleOrNull() ?: "missing")
}

private fun case_sequence_sorted() {
    println(sequenceOf(3, 1, 2).sorted().toList())
    println(sequenceOf("cc", "a", "bbb").sortedBy { it.length }.toList())
    println(sequenceOf(1, 2, 3).sortedBy {
        when (it) {
            1 -> "banana"
            2 -> "apple"
            else -> "carrot"
        }
    }.toList())
    println(sequenceOf(3, 1, 2).sortedDescending().toList())
}

private class SequenceNaturalSortRanked(val rank: Int, val label: String) : Comparable<SequenceNaturalSortRanked> {
    override fun compareTo(other: SequenceNaturalSortRanked): Int = rank.compareTo(other.rank)
    override fun toString(): String = label
}
private fun case_sequence_natural_sort() {
    var reads = 0
    val input = sequenceOf(SequenceNaturalSortRanked(2, "b1"), SequenceNaturalSortRanked(1, "a1"), SequenceNaturalSortRanked(2, "b2"), SequenceNaturalSortRanked(1, "a2")).onEach { reads++ }
    val asc = input.sorted()
    val desc = input.sortedDescending()
    println(reads)
    println(asc.toList())
    println(reads)
    println(desc.toList())
    println(reads)
    println(asc.toList())
    println(reads)
    println(sequenceOf(3, 1, 2, 1).sorted().toList())
    println(sequenceOf(3, 1, 2, 1).sortedDescending().toList())
    println(emptySequence<Int>().sorted().toList())
}

private open class SequenceSortedSelectorBase(val score: Int) : Comparable<SequenceSortedSelectorBase> {
    override fun compareTo(other: SequenceSortedSelectorBase): Int = score.compareTo(other.score)
}
private class SequenceSortedSelectorKey(score: Int) : SequenceSortedSelectorBase(score)

private fun sortedSelectorTrace(values: Array<String?>, trace: MutableList<String>): Sequence<String?> =
    object : Sequence<String?> {
        override fun iterator(): Iterator<String?> {
            trace.add("iterator")
            return object : Iterator<String?> {
                private var index = 0
                override fun hasNext(): Boolean { trace.add("has:$index"); return index < values.size }
                override fun next(): String? { trace.add("pull:$index"); return values[index++] }
            }
        }
    }

private inline fun chooseSequenceSortedSelector(descending: Boolean, values: Sequence<String?>, selector: (String?) -> SequenceSortedSelectorKey?): Boolean =
    if (descending) values.isSortedByDescending<String?, SequenceSortedSelectorKey>(selector = selector)
    else values.isSortedBy<String?, SequenceSortedSelectorKey>(selector = selector)

private fun escapeSequenceSortedBy(values: Sequence<Int>): Int {
    values.isSortedBy { x -> if (x > 0) return x; x }
    return -1
}
private fun escapeSequenceSortedByDescending(values: Sequence<Int>): Int {
    values.isSortedByDescending { x -> if (x > 0) return x; x }
    return -1
}

private fun caseSequenceSortedSelectors() {
    for (descending in listOf(false, true)) {
        for (values in listOf(
            emptyArray<String?>(), arrayOf<String?>(null), arrayOf<String?>(null, "a", "bb", "cc"),
            arrayOf<String?>("bb", "a", null), arrayOf<String?>("a", "bbb", "bb", "cccc")
        )) {
            val trace = mutableListOf<String>()
            val result = chooseSequenceSortedSelector(descending, sortedSelectorTrace(values, trace)) { x -> trace.add("select:$x"); x?.let { SequenceSortedSelectorKey(it.length) } }
            println("$result:$trace")
        }
        val values = arrayOf<String?>(if (descending) "aaaa" else "a", "bb", "ccc")
        val trace = mutableListOf<String>()
        val result = chooseSequenceSortedSelector(descending, sortedSelectorTrace(values, trace)) { x ->
            trace.add("select:$x")
            values[1] = "changed"
            x?.let { SequenceSortedSelectorKey(it.length) }
        }
        println("$result:$trace:${values.toList()}")
        trace.clear()
        val failing = arrayOf<String?>("a", "stop", "c")
        try {
            chooseSequenceSortedSelector(descending, sortedSelectorTrace(failing, trace)) { x ->
                trace.add("select:$x")
                if (x == "stop") throw IllegalStateException("stop")
                x?.let { SequenceSortedSelectorKey(it.length) }
            }
        } catch (e: IllegalStateException) {
            println("${e.message}:$trace")
        }
    }
    val values = sequenceOf(-1, 4, 8)
    println("${escapeSequenceSortedBy(values)}:${escapeSequenceSortedByDescending(values)}")
}

private class SequenceSortSharedKey(private val trace: MutableList<String>, private val fail: Boolean) : Comparable<SequenceSortSharedKey> {
    override fun compareTo(other: SequenceSortSharedKey): Int {
        trace.add("compare")
        if (fail) error("compare:shared")
        return 0
    }
}

private fun case_sequence_sorted_by_descending() {
    println(sequenceOf("cc", "a", "bbb").sortedByDescending { it.length }.toList())
    println(sequenceOf(1, 2, 3).sortedByDescending {
        when (it) {
            1 -> "banana"
            2 -> "apple"
            else -> "carrot"
        }
    }.toList())
    for (descending in listOf(false, true)) {
        for (fail in listOf(false, true)) {
            val trace = mutableListOf<String>()
            val key = SequenceSortSharedKey(trace, fail)
            val source = Sequence {
                trace.add("iterator")
                listOf("b", "a").iterator()
            }
            val selector: (String) -> SequenceSortSharedKey = { value -> trace.add("select:$value"); key }
            val sorted = if (descending) source.sortedByDescending(selector) else source.sortedBy(selector)
            println(trace)
            repeat(2) {
                try {
                    println(sorted.toList())
                } catch (e: IllegalStateException) {
                    println(e.message)
                }
                println(trace)
                trace.clear()
            }
        }
    }
}

private fun escapeSequenceSelectorExtrema(source: Sequence<String>, mode: Int): String {
    when (mode) {
        0 -> source.maxBy { if (it == "escape") return "max"; it.length }
        1 -> source.minBy { if (it == "escape") return "min"; it.length }
        2 -> source.maxByOrNull { if (it == "escape") return "maxOrNull"; it.length }
        else -> source.minByOrNull { if (it == "escape") return "minOrNull"; it.length }
    }
    return "unexpected"
}

private fun case_sequence_selector_extrema() {
    var calls = 0
    val one = sequenceOf("only")
    println(one.maxBy { calls++; it.length })
    println(one.minBy { calls++; it.length })
    println(one.maxByOrNull { calls++; it.length })
    println(one.minByOrNull { calls++; it.length })
    println(calls)
    val empty = emptySequence<String>()
    println(empty.maxByOrNull { calls++; it.length })
    println(empty.minByOrNull { calls++; it.length })
    try { empty.maxBy { calls++; it.length }; println("unexpected") }
    catch (_: NoSuchElementException) { println("empty-max") }
    try { empty.minBy { calls++; it.length }; println("unexpected") }
    catch (_: NoSuchElementException) { println("empty-min") }
    println(calls)
    var iterators = 0
    val source = object : Sequence<String> {
        override fun iterator(): Iterator<String> {
            iterators++
            return listOf("long", "same", "x").iterator()
        }
    }
    val visited = mutableListOf<String>()
    println(source.maxBy { visited.add(it); it.length })
    println(visited)
    visited.clear()
    println(source.minByOrNull { visited.add(it); it.length })
    println(visited)
    println(iterators)
    for (m in 0..3) println(escapeSequenceSelectorExtrema(sequenceOf("escape", "other"), m))
}

private class NullableExtremaKey(val label: String, val rank: Int) {
    override fun toString(): String = label
}

private fun sequenceComparatorExtremaTrace(values: Array<String?>, trace: MutableList<String>): Sequence<String?> =
    Sequence {
        trace.add("iterator")
        object : Iterator<String?> {
            private var index = 0
            override fun hasNext(): Boolean { trace.add("has:$index"); return index < values.size }
            override fun next(): String? { trace.add("pull:$index"); return values[index++] }
        }
    }

private fun chooseSequenceComparatorExtrema(maximum: Boolean, values: Sequence<String?>, comparator: Comparator<CharSequence?>): String? =
    if (maximum) values.maxWith(comparator = comparator) else values.minWith(comparator = comparator)

private fun caseSequenceComparatorExtrema() {
    for (maximum in listOf(false, true)) {
        for (values in listOf(emptyArray<String?>(), arrayOf<String?>(null), arrayOf<String?>("a", "bb", "cc", "d"), arrayOf<String?>(null, "bb", "a"))) {
            val trace = mutableListOf<String>()
            try {
                val result = chooseSequenceComparatorExtrema(maximum, sequenceComparatorExtremaTrace(values, trace), Comparator { x, y ->
                    trace.add("compare:$x:$y")
                    (x?.length ?: 0).compareTo(y?.length ?: 0)
                })
                println("$result:$trace")
            } catch (e: NoSuchElementException) {
                println("empty:${e.message}:$trace")
            }
        }
        val values = arrayOf<String?>("a", "bb", "c")
        val trace = mutableListOf<String>()
        val result = chooseSequenceComparatorExtrema(maximum, sequenceComparatorExtremaTrace(values, trace), Comparator { x, y ->
            trace.add("compare:$x:$y")
            values[2] = "changed"
            (x?.length ?: 0).compareTo(y?.length ?: 0)
        })
        println("$result:$trace:${values.toList()}")
        trace.clear()
        try {
            chooseSequenceComparatorExtrema(maximum, sequenceComparatorExtremaTrace(values, trace), Comparator { x, y ->
                trace.add("compare:$x:$y")
                if (y == "changed") throw IllegalStateException("stop")
                (x?.length ?: 0).compareTo(y?.length ?: 0)
            })
        } catch (e: IllegalStateException) {
            println("${e.message}:$trace")
        }
    }
}

private fun caseSequenceComparatorNullableExtrema() {
    val first = NullableExtremaKey("first", 2)
    val second = NullableExtremaKey("second", 2)
    val low = NullableExtremaKey("low", 1)
    val data = listOf(first, second, low)
    var trace = ""
    val comparator: Comparator<NullableExtremaKey> = Comparator { a, b -> trace += "${a.label}:${b.label};"; a.rank.compareTo(b.rank) }
    val biggest = data.asSequence().maxWithOrNull(comparator)
    println("max=$biggest:${biggest === first}:$trace")
    trace = ""
    val smallest = data.asSequence().minWithOrNull(comparator)
    println("min=$smallest:${smallest === low}:$trace")
    trace = ""
    println("empty=${emptySequence<NullableExtremaKey>().minWithOrNull(comparator)}:single=${sequenceOf(first).maxWithOrNull(comparator)}:$trace")
    val nullable = sequenceOf("b", null, "a")
    val order: Comparator<String?> = Comparator { a, b -> (a ?: "").compareTo(b ?: "") }
    println("nullable=${nullable.minWithOrNull(order)}:${nullable.maxWithOrNull(order)}")
}

private fun case_sequence_sorted_descending() {
    println(sequenceOf(3, 1, 2, 1).sortedDescending().toList())
    println(sequenceOf("b", "a", "c").sortedDescending().toList())
}

private fun case_sequence_sum() {
    println(sequenceOf(1, 2, 3, 4).sum())
    println(emptySequence<Int>().sum())
    println(sequenceOf(-3, 5, -2).sum())
    println(sequenceOf<Byte>(127, 1).sum())
    println(sequenceOf<Short>(32767, 1).sum())
    println(sequenceOf(Int.MAX_VALUE, 1).sum())
    println(sequenceOf(Long.MAX_VALUE, 1L).sum())
    println(sequenceOf(1.5f, 2.0f).sum())
    println(sequenceOf(1.5, 2.0).sum())
    println(sequenceOf(Float.NaN, 1.0f).sum().isNaN())
    println(sequenceOf(Double.POSITIVE_INFINITY, Double.NEGATIVE_INFINITY).sum().isNaN())
    var reads = 0
    val traced = sequenceOf(1, 2).onEach { reads++ }
    println(reads)
    println(traced.sum())
    println(reads)
}

private fun case_sequence_sumby() {
    val values = sequenceOf(1, 2, 3)
    println(values.sumBy { value ->
        if (value == 2) 10 else value
    })
    println(emptySequence<Int>().sumBy { 5 })
}

private fun escapeSequenceAggregate(input: Sequence<Int>, kind: Int): String {
    when (kind) {
        0 -> input.any { return "any" }
        1 -> input.all { return "all" }
        2 -> input.none { return "none" }
        3 -> input.first { return "first" }
        4 -> input.fold(1) { _, _ -> return "fold" }
        5 -> input.forEach { return "forEach" }
        6 -> input.indexOfLast { return "indexOfLast" }
        else -> input.indexOfFirst { return "indexOfFirst" }
    }
    return "unexpected"
}

private fun case_sequence_inline_aggregates() {
    val events = mutableListOf<Int>()
    val numbers = sequenceOf(1, 2, 3, 4).onEach { events.add(it) }
    println(numbers.any { it == 2 })
    println(events.toList())
    events.clear()
    println(numbers.all { it < 3 })
    println(events.toList())
    events.clear()
    println(numbers.none { it == 2 })
    println(events.toList())
    println(numbers.count { it % 2 == 0 })
    println(numbers.first { it > 2 })
    println(numbers.firstOrNull { it > 4 })
    println(numbers.lastOrNull { it % 2 == 1 })
    println(numbers.indexOfFirst { it > 2 })
    println(numbers.indexOfLast { it % 2 == 0 })

    val indexEvents = mutableListOf<String>()
    val indexed = sequenceOf<Int?>(1, null, 2, null).onEach { indexEvents.add("pull:$it") }
    println(indexed.indexOfFirst { indexEvents.add("predicate:$it"); it == null })
    println(indexEvents)
    indexEvents.clear()
    println(indexed.indexOfLast { indexEvents.add("predicate:$it"); it == null })
    println(indexEvents)
    println(emptySequence<Int>().indexOfFirst { true })
    println(sequenceOf(1, 2).indexOfLast { it == 3 })
    println(numbers.partition { it % 2 == 0 })
    println(numbers.groupBy { it % 2 })
    println(numbers.groupBy({ it % 2 }, { "n$it" }))
    println(numbers.associate { Pair(it % 2, "n$it") })
    println(numbers.associateBy { it % 2 })
    println(numbers.associateBy({ it % 2 }, { "n$it" }))
    println(numbers.associateWith { "n$it" })
    println(numbers.fold("") { left, right -> "$left$right" })
    println(numbers.sumBy { it + 1 })
    println(numbers.sumByDouble { it.toDouble() })
    try { emptySequence<Int>().first { true }; println("unexpected") }
    catch (_: NoSuchElementException) { println("empty-first") }
    for (kind in 0..7) println(escapeSequenceAggregate(numbers, kind))
}

private fun escapeFindLast(source: Sequence<Int>, visits: MutableList<Int>): String {
    source.findLast {
        visits.add(it)
        if (it == 2) return "escaped"
        it % 2 == 1
    }
    return "unexpected"
}
private fun escapeSequenceReduce(values: Sequence<Int>): Int {
    values.reduce { acc, value -> if (value > 0) return value; acc + value }
    return -1
}

private fun caseSequenceReductions() {
    val values = sequenceOf(2, 3, 4)
    var trace = ""
    val actual: Number = values.reduce<Number, Int> { acc, v -> trace += "$acc:$v;"; acc.toInt() * 10 + v }
    println("reduce=$actual:$trace")
    val nullable: Sequence<Int?> = sequenceOf(null, 2, 3)
    trace = ""
    val reduced = nullable.reduceOrNull { acc, v -> trace += "$acc:$v;"; (acc ?: 0) + (v ?: 0) }
    println("nullable=$reduced:$trace")
    val single = sequenceOf(7)
    val empty = emptySequence<Int>()
    println("single=${single.reduce { _, _ -> error("unexpected") }}:empty=${empty.reduceOrNull { _, _ -> error("unexpected") }}")
    try { empty.reduce { _, _ -> error("unexpected") } } catch (e: UnsupportedOperationException) { println("error=${e.message}") }
    trace = ""
    val folded = values.foldIndexed("seed") { i, acc, v -> trace += "$i:$acc:$v;"; "$acc|$i:$v" }
    println("folded=$folded:$trace")
    println("emptyFold=${empty.foldIndexed("init") { _, _, _ -> error("unexpected") }}")
    println("escape=${escapeSequenceReduce(sequenceOf(-1, -2, 3, 4))}")
}

private fun case_sequence_inline_find_last() {
    val visits = mutableListOf<Int>()
    val values = sequenceOf(1, 2, 3, 4)
    println(values.findLast { visits.add(it); it % 2 == 1 })
    println(visits)
    visits.clear()
    println(escapeFindLast(values, visits))
    println(visits)
    println(sequenceOf<String?>(null, "a", null).findLast { it == null })
    println(values.findLast { it > 9 })
    println(emptySequence<Int>().findLast { visits.add(it); true })
    println(visits)
}

private fun case_sequence_take() {
    println(sequenceOf(1, 2, 3, 4).take(2).toList())
    println(sequenceOf(1, 2).take(5).toList())
    println(sequenceOf(1, 2).take(0).toList())
}

private fun case_sequence_take_drop_negative() {
    val seq = sequenceOf(1, 2, 3, 4, 5)

    try {
        seq.take(-1).toList()
        println("no exception from take(-1)")
    } catch (e: IllegalArgumentException) {
        println("take(-1): ${e.message}")
    }

    try {
        seq.drop(-1).toList()
        println("no exception from drop(-1)")
    } catch (e: IllegalArgumentException) {
        println("drop(-1): ${e.message}")
    }

    // Positive-path sanity check alongside the negative-path regression guard.
    println(seq.take(2).toList())
    println(seq.drop(2).toList())
}

private fun case_sequence_takewhile() {
    sequenceOf(1, 2, 3, 4, 2).takeWhile { value -> value < 4 }.forEach { value -> println(value) }
    sequenceOf(4, 1, 2).takeWhile { value -> value < 4 }.forEach { value -> println(value) }
    sequenceOf(1, 2, 3).takeWhile { value -> value < 10 }.forEach { value -> println(value) }
}

private fun case_sequence_takewhile_dropwhile() {
    sequenceOf(1, 2, 3, 4, 5).takeWhile { it < 4 }.forEach { println(it) }
    sequenceOf(1, 2, 3, 4, 5).dropWhile { it < 3 }.forEach { println(it) }
}

private fun case_sequence_tolist() {
    println(sequenceOf(3, 1, 2, 1, 3).toList())
    println(emptySequence<Int>().toList())
    println(sequenceOf("a", "bb").map { it.length }.toList())
}

private fun case_sequence_tomutablelist() {
    val mutableList = sequenceOf(3, 1, 2, 1, 3).toMutableList()
    mutableList.add(99)
    println(mutableList)

    val empty = emptySequence<Int>().toMutableList()
    empty.add(7)
    println(empty)
}

private fun case_sequence_tomutableset() {
    val mutableSet = sequenceOf(3, 1, 2, 1, 3).toMutableSet()
    mutableSet.add(42)
    println(mutableSet)

    val empty = emptySequence<Int>().toMutableSet()
    empty.add(7)
    println(empty)
}

private fun case_sequence_toset() {
    val set = sequenceOf(3, 1, 2, 1, 3).toSet()
    println(set)
    println(set.contains(1))
    println(set.contains(99))

    val empty = emptySequence<Int>().toSet()
    println(empty)
}

private fun escapeSequenceFilterDestination(values: Sequence<Int>, destination: MutableList<Int>): Int {
    values.filterTo(destination) { if (it > 0) return it; true }
    return -1
}

private fun tracedSequenceMapDestination(values: Array<String?>, trace: MutableList<String>): Sequence<String?> =
    Sequence {
        trace.add("iterator")
        object : Iterator<String?> {
            private var i = 0
            override fun hasNext(): Boolean {
                trace.add("has:$i")
                return i < values.size
            }
            override fun next(): String? {
                trace.add("pull:$i")
                return values[i++]
            }
        }
    }

private fun escapeSequenceMapTo(values: Sequence<Int>, destination: MutableCollection<Any?>): Int {
    values.mapTo(destination) { x -> if (x > 0) return x; x }
    return -1
}

private fun escapeSequenceMapNotNullTo(values: Sequence<Int>, destination: MutableCollection<Any?>): Int {
    values.mapNotNullTo(destination) { x -> if (x > 0) return x; x }
    return -1
}

private fun caseSequenceMapDestinations() {
    for (skip in listOf(false, true)) {
        for (values in listOf(emptyArray<String?>(), arrayOf<String?>("a", null, "bb"))) {
            val destination = mutableListOf<Any?>("seed")
            val trace = mutableListOf<String>()
            val transform: (String?) -> Int? = { x -> trace.add("map:$x"); x?.length }
            val input = tracedSequenceMapDestination(values, trace)
            val result = if (skip) input.mapNotNullTo(destination = destination, transform = transform)
                else input.mapTo(destination = destination, transform = transform)
            println("${result === destination}:$destination:$trace")
        }
    }
    for (skip in listOf(false, true)) {
        val values = arrayOf<String?>("a", "b", "c")
        val destination = mutableListOf<Any?>()
        val trace = mutableListOf<String>()
        val transform: (String?) -> Int? = { x ->
            trace.add("map:$x")
            if (x == "a") values[1] = "changed"
            if (x == "changed") throw IllegalStateException("stop")
            x?.length
        }
        val input = tracedSequenceMapDestination(values, trace)
        try {
            if (skip) input.mapNotNullTo(destination, transform) else input.mapTo(destination, transform)
        } catch (e: IllegalStateException) {
            println("${e.message}:$destination:$trace:${values.toList()}")
        }
    }
    val destination = mutableListOf<Any?>()
    println("${escapeSequenceMapTo(sequenceOf(-1, 4, 8), destination)}:$destination")
    destination.clear()
    println("${escapeSequenceMapNotNullTo(sequenceOf(-1, 4, 8), destination)}:$destination")
}

private fun escapeSequenceFilterNotDestination(values: Sequence<Int>, destination: MutableList<Int>): Int {
    values.filterNotTo(destination) { if (it > 0) return it; false }
    return -1
}

private fun caseSequenceFilterDestinations() {
    val source = listOf(3, null, 2, 3)
    var trace = ""
    val dest = mutableListOf<Any?>(0)
    val filtered = source.asSequence().filterTo(dest) { trace += "$it;"; it != null }
    println("filter=$dest:${filtered === dest}:$trace")
    val inverse = linkedSetOf<Any?>(0)
    trace = ""
    val excluded = source.asSequence().filterNotTo(inverse) { trace += "$it;"; it == null }
    println("inverse=$inverse:${excluded === inverse}:$trace")
    val necessary = mutableListOf<Any>(0)
    val nonnull = source.asSequence().filterNotNullTo(necessary)
    println("nonnull=$necessary:${nonnull === necessary}")
    val marker = Any()
    for (fail in listOf(false, true)) {
        val events = mutableListOf<String>()
        val values = arrayOf<Any?>(marker, null, Long.MIN_VALUE, "stop", "tail")
        val input: Sequence<Any?> = sequenceNaturalSortedTrace(values, events)
        val stored = mutableListOf<Any>()
        val output: MutableList<Any> = object : MutableList<Any> by stored {
            override fun add(element: Any): Boolean {
                events.add(if (element === marker) "add:marker" else "add:$element")
                if (fail && element == "stop") error("add")
                return stored.add(element)
            }
        }
        try {
            val answer = input.filterNotNullTo<MutableList<Any>, Any>(output)
            println(answer === output)
        } catch (e: IllegalStateException) { println(e.message) }
        println("${stored[0] === marker}:${stored.size}:${stored[1]}:$events")
    }
    val empty = emptySequence<Int>()
    println("empty=${empty.filterTo(dest) { error("unexpected") } === dest}:$dest")
    val escape = mutableListOf<Int>()
    val escaped = escapeSequenceFilterDestination(sequenceOf(-1, 2, 4), escape)
    println("escape=$escaped:$escape")
    escape.clear()
    println("inverseEscape=${escapeSequenceFilterNotDestination(sequenceOf(-1, 2, 4), escape)}:$escape")
    for (fail in listOf("", "predicate", "add")) {
        val events = mutableListOf<String>()
        val input = tracedSequenceMapDestination(arrayOf<String?>(null, "skip", "stop", "tail"), events)
        val backing = mutableListOf<Any?>("seed")
        val output: MutableList<Any?> = object : MutableList<Any?> by backing {
            override fun add(element: Any?): Boolean {
                events.add("add:$element")
                if (fail == "add" && element == "stop") error(fail)
                return backing.add(element)
            }
        }
        try {
            val answer = input.filterNotTo(output) { item ->
                events.add("predicate:$item")
                if (fail == "predicate" && item == "stop") error(fail)
                item == "skip"
            }
            println(answer === output)
        } catch (e: IllegalStateException) { println(e.message) }
        println("$backing:$events")
    }
}

private fun case_sequence_windowed() {
    val windows = sequenceOf(1, 2, 3, 4, 5).windowed(3, 2, true).toList()
    println(windows)

    val empty = emptySequence<Int>().windowed(3, 1, true).toList()
    println(empty)
}

// BUG-255 regression: Verify that yieldAll(sequence) pulls from the source sequence
// lazily, interleaved with the outer builder's own execution, rather than
// eagerly draining it up front. If yieldAll materialized the whole inner
// sequence before yielding, "inner:3" would print before we stop early.
//
// Expected output (matches real kotlinc):
//   start
//   outer:before
//   inner:1
//   1
//   inner:2
//   2
//   stop early
private open class SequenceNaturalSortedBase(val score: Int, val label: String, private val trace: MutableList<String>) : Comparable<SequenceNaturalSortedBase> {
    override fun compareTo(other: SequenceNaturalSortedBase): Int {
        trace.add("compare:$label:${other.label}")
        if (label == "stop" || other.label == "stop") throw IllegalStateException("stop")
        return score.compareTo(other.score)
    }
}
private class SequenceNaturalSortedKey(score: Int, label: String, trace: MutableList<String>) : SequenceNaturalSortedBase(score, label, trace)

private fun <T> sequenceNaturalSortedTrace(values: Array<T>, trace: MutableList<String>): Sequence<T> =
    object : Sequence<T> {
        override fun iterator(): Iterator<T> {
            trace.add("iterator")
            return object : Iterator<T> {
                private var index = 0
                override fun hasNext(): Boolean { trace.add("has:$index"); return index < values.size }
                override fun next(): T { trace.add("pull:$index"); return values[index++] }
            }
        }
    }

private fun chooseSequenceNaturalSorted(descending: Boolean, values: Sequence<SequenceNaturalSortedKey>): Boolean =
    if (descending) values.isSortedDescending<SequenceNaturalSortedKey>() else values.isSorted<SequenceNaturalSortedKey>()

private fun caseSequenceNaturalSorted() {
    for (descending in listOf(false, true)) {
        val trace = mutableListOf<String>()
        for (values in listOf(
            emptyArray<SequenceNaturalSortedKey>(), arrayOf(SequenceNaturalSortedKey(1, "a", trace)),
            arrayOf(SequenceNaturalSortedKey(1, "a", trace), SequenceNaturalSortedKey(2, "b", trace), SequenceNaturalSortedKey(2, "c", trace)),
            arrayOf(SequenceNaturalSortedKey(3, "a", trace), SequenceNaturalSortedKey(2, "b", trace), SequenceNaturalSortedKey(1, "c", trace))
        )) {
            trace.clear()
            println("${chooseSequenceNaturalSorted(descending, sequenceNaturalSortedTrace(values, trace))}:$trace")
        }
        trace.clear()
        try {
            chooseSequenceNaturalSorted(descending, sequenceNaturalSortedTrace(arrayOf(SequenceNaturalSortedKey(1, "a", trace), SequenceNaturalSortedKey(2, "stop", trace), SequenceNaturalSortedKey(3, "c", trace)), trace))
        } catch (e: IllegalStateException) { println("${e.message}:$trace") }
    }
    for (values in listOf(emptyArray<String?>(), arrayOf<String?>(null), arrayOf<String?>(null, "a", "bb"), arrayOf<String?>("bb", "a", "ccc"))) {
        val trace = mutableListOf<String>()
        val comparator: Comparator<String?> = Comparator { x, y ->
            trace.add("compare:$x:$y")
            (x?.length ?: 0).compareTo(y?.length ?: 0)
        }
        println("${sequenceNaturalSortedTrace(values, trace).isSortedWith(comparator = comparator)}:$trace")
    }
}

private fun case_sequence_observation() {
    val calls = mutableListOf<String>()
    val values = sequenceOf("a", "b")
        .onEach { calls.add(it) }
        .onEachIndexed { i, value -> calls.add("$i:$value") }
    println(calls)
    println(values.take(1).toList())
    println(calls)
    calls.clear()
    println(values.toList())
    println(calls)
    val empty = emptySequence<String>().onEachIndexed { i, value -> calls.add("$i:$value") }
    println(empty.toList())
    println(calls)
}

private fun case_sequence_yieldall_lazy_order() {
    val inner = sequence {
        println("inner:1")
        yield(1)
        println("inner:2")
        yield(2)
        println("inner:3")
        yield(3)
    }
    val outer = sequence {
        println("outer:before")
        yieldAll(inner)
        println("outer:after")
        yield(99)
    }
    val iter = outer.iterator()
    println("start")
    println(iter.next())
    println(iter.next())
    println("stop early")
}

private fun case_sequence_zipwithnext() {
    val pairs = sequenceOf(1, 2, 3, 4).zipWithNext().toList()
    println(pairs)

    val firstPair = sequenceOf(1, 2, 3, 4).zipWithNext().take(1).toList()
    println(firstPair)

    val diffs = sequenceOf(1, 3, 6, 10).zipWithNext { left, right -> right - left }.toList()
    println(diffs)

    val firstDiff = sequenceOf(1, 3, 6, 10).zipWithNext { left, right -> right - left }.take(1).toList()
    println(firstDiff)

    val single = sequenceOf(42).zipWithNext().toList()
    println(single)
    for (transformed in listOf(false, true)) {
        val trace = mutableListOf<String>()
        var failAcquisition = true
        val source = Sequence {
            trace.add("source")
            if (failAcquisition) {
                failAcquisition = false
                error("source failed")
            }
            listOf<String?>(null, "a", "b").iterator()
        }
        val zipped: Sequence<Any?> = if (transformed) source.zipWithNext { left, right ->
            trace.add("transform:$left:$right")
            right
        } else source.zipWithNext()
        println(trace)
        try {
            val unused = zipped.iterator()
            val first = zipped.iterator()
            println(trace)
            repeat(2) {
                try {
                    println(first.hasNext())
                } catch (e: IllegalStateException) {
                    println(e.message)
                }
            }
            println(unused.next())
            println(unused.hasNext())
            println(unused.next())
            println(unused.hasNext())
        } catch (e: IllegalStateException) {
            println("creation:${e.message}")
        }
        println(trace)
    }
}

private class CountingSequence(private val values: List<String>) : Sequence<String> {
    var iteratorCalls = 0
    var nextCalls = 0
    override fun iterator(): Iterator<String> {
        iteratorCalls += 1
        val source = values.iterator()
        return object : Iterator<String> {
            override fun hasNext(): Boolean = source.hasNext()
            override fun next(): String {
                nextCalls += 1
                return source.next()
            }
        }
    }
}
private fun rejectSecond(sequence: Sequence<String>): String {
    return try { sequence.iterator(); "unexpected" } catch (_: IllegalStateException) { "rejected" }
}
@OptIn(ExperimentalStdlibApi::class)
private fun firstPositiveSequenceEquality(values: Sequence<Int>): Int {
    values.allEqualBy { if (it > 0) return it; it }
    return -1
}

@OptIn(ExperimentalStdlibApi::class)
private fun caseSequenceAllEqual() {
    println(emptySequence<String>().allEqual())
    println(sequenceOf<String?>(null).allEqual())
    println(sequenceOf<String?>(null, null).allEqual())
    println(sequenceOf<String?>(null, "x").allEqual())
    println(sequenceOf(Double.NaN, Double.NaN).allEqual())
    println(sequenceOf(0.0, -0.0).allEqual())
    println(emptySequence<String>().allEqualBy { error("unexpected") })
    println(sequenceOf<String?>(null).allEqualBy { error("unexpected") })
    val source = CountingSequence(listOf("a", "a", "cc", "d"))
    val trace = mutableListOf<String>()
    println(source.allEqualBy { trace.add(it); it.length })
    println(trace)
    println(source.iteratorCalls)
    println(source.nextCalls)
    println(sequenceOf("a", "b").allEqualBy { null })
    val mutable = mutableListOf(1, 2)
    println(mutable.asSequence().allEqualBy { if (it == 1) mutable[1] = 1; it })
    println(mutable)
    println(firstPositiveSequenceEquality(sequenceOf(-1, 4, 8)))
}

private fun case_sequence_views_laziness_and_once() {
    val source = CountingSequence(listOf("a", "b"))
    val iterable = source.asIterable()
    println("${source.iteratorCalls}/${source.nextCalls}")
    println(iterable.toList())
    println(iterable.toList())
    println("${source.iteratorCalls}/${source.nextCalls}")
    val once = source.constrainOnce()
    println(once === once.constrainOnce())
    println("${source.iteratorCalls}/${source.nextCalls}")
    val first = once.iterator()
    println("${source.iteratorCalls}/${source.nextCalls}")
    println(first.hasNext())
    println(first.hasNext())
    println("${source.iteratorCalls}/${source.nextCalls}")
    println(first.next())
    println(rejectSecond(once))
    println("${source.iteratorCalls}/${source.nextCalls}")
    val raw = listOf("c", "d").iterator()
    val adapted = raw.asSequence()
    println(adapted === adapted.constrainOnce())
    println(adapted.toList())
    println(rejectSecond(adapted))

    var acquisitions = 0
    val failing = object : Sequence<String> {
        override fun iterator(): Iterator<String> {
            acquisitions++
            throw IllegalArgumentException("acquisition")
        }
    }.constrainOnce()
    val sameFailing = failing.constrainOnce()
    println(failing === sameFailing)
    println(acquisitions)
    try { failing.iterator() } catch (e: IllegalArgumentException) { println(e.message) }
    try { sameFailing.iterator() } catch (e: IllegalStateException) { println(e.message) }
    println(acquisitions)

    val shortSource = CountingSequence(listOf("x", "y", "z"))
    val shortOnce = shortSource.constrainOnce()
    val mapped = shortOnce.map { it.uppercase() }.take(1)
    println("${shortSource.iteratorCalls}/${shortSource.nextCalls}")
    println(mapped.toList())
    println("${shortSource.iteratorCalls}/${shortSource.nextCalls}")
    println(rejectSecond(shortOnce))
    sharedSequenceViewProbe()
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

private class GroupingSequenceTrace : Sequence<String> {
    var trace = ""
    override fun iterator(): Iterator<String> {
        trace += "iterator;"
        return listOf("ab", "c", "de").iterator()
    }
}

private fun caseSequenceGroupingBy() {
    val source = GroupingSequenceTrace()
    var keys = ""
    val grouped = source.groupingBy { value -> keys += "$value;"; value.length }
    println("before=${source.trace}:$keys")
    println("counts=${grouped.eachCount()}:${source.trace}:$keys")
    println("again=${grouped.eachCount()}:${source.trace}:$keys")
    val empty = emptySequence<String>().groupingBy { error("unexpected") }
    println("empty=${empty.eachCount()}")
}

private fun case_sequence_materialization() {
    val source: Sequence<String?> = sequenceOf("b", null, "a", "b")
    val list = source.toMutableList()
    val set = source.toMutableSet()
    list.add("z")
    set.add("x")
    println(list)
    println(set)
    println(source.toList())
    println(source.toSet())
    println(emptySequence<String>().toList())
    println(sequenceOf(null).toSet())
}

private fun case_sequence_scalar_terminals() {
    var seen = 0
    val source: Sequence<String?> = sequenceOf("b", null, "a").onEach { seen++ }
    println(source.any())
    println(source.none())
    println(seen)
    println(source.first())
    println(seen)
    println(source.last())
    println(seen)
    println(source.count())
    println(seen)
    println(source.singleOrNull())
    val empty = emptySequence<String>()
    println(listOf(empty.any(), empty.none(), empty.count(), empty.firstOrNull(), empty.lastOrNull(), empty.singleOrNull()))
    println(sequenceOf("one").single())
    println(sequenceOf(null).firstOrNull())
    try { empty.first(); println("unexpected") } catch (_: NoSuchElementException) { println("empty-first") }
    try { empty.last(); println("unexpected") } catch (_: NoSuchElementException) { println("empty-last") }
    try { empty.single(); println("unexpected") } catch (_: NoSuchElementException) { println("empty-single") }
    try { source.single(); println("unexpected") } catch (_: IllegalArgumentException) { println("many-single") }
}

private fun <T> Sequence<T>.identityThroughReceiver(): Sequence<T> = asSequence()
private fun case_sequence_identity_view() {
    val source = sequenceOf<Int?>(1, null, 3)
    val direct = source.asSequence()
    println(source === direct)
    println(source === source.identityThroughReceiver())
    println(direct.toList())
    var reads = 0
    val lazy = sequenceOf(4, 5).map { reads++; it }
    val view = lazy.asSequence()
    println(lazy === view)
    println(reads)
    println(view.toList())
    println(reads)
    val iteratorSequence = listOf(7, 8).iterator().asSequence()
    println(iteratorSequence.toList())
}

private inline fun <reified R> sharedSequenceReifiedSelect(source: Sequence<*>): Sequence<R> = source.filterIsInstance<R>()
private fun caseSharedSequenceNestedReifiedFilter() {
    val source: List<Any?> = listOf(listOf(1), "x", null, setOf(2), listOf("y"))
    println(sharedSequenceReifiedSelect<List<*>>(source.asSequence()).toList())
    println(sharedSequenceReifiedSelect<List<*>?>(source.asSequence()).toList())
    println(sharedSequenceReifiedSelect<Set<*>>(source.asSequence()).toList())
}

private open class SequenceNaturalRank(val rank: Int, val label: String) : Comparable<SequenceNaturalRank> {
    override fun compareTo(other: SequenceNaturalRank): Int = rank.compareTo(other.rank)
    override fun toString(): String = label
}

private class SequenceNaturalChild(rank: Int, label: String) : SequenceNaturalRank(rank, label)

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
    println("[shared_sequence_nested_reified_filter]")
    caseSharedSequenceNestedReifiedFilter()
    println("[sequence_shared_natural_sorted_set]")
    caseSequenceSharedNaturalSortedSet()
    caseSequenceNaturalSortedFailure()
    println("[sequence_identity_view]")
    case_sequence_identity_view()
    println("[kuu2047_super_iterator_runtime_fallback]")
    case_kuu2047_super_iterator_runtime_fallback()
    println("[sequence_scalar_terminals]")
    case_sequence_scalar_terminals()
    println("[sequence_grouping_by]")
    caseSequenceGroupingBy()
    println("[sequence_materialization]")
    case_sequence_materialization()
    println("[sequence_views_laziness_and_once]")
    case_sequence_views_laziness_and_once()
    println("[sequence_builder_lexical_scope]")
    case_sequence_builder_lexical_scope()
    println("[iterator_traversal_ordinary]")
    caseIteratorTraversalOrdinary()
    println("[sequence_lazy_windows]")
    case_sequence_lazy_windows()
    println("[sequence_chunked_windowed_invalid_size]")
    case_sequence_chunked_windowed_invalid_size()
    println("[sequence_chunked_windowed_transform]")
    case_sequence_chunked_windowed_transform()
    println("[sequence_scalar_extrema]")
    case_sequence_scalar_extrema()
    println("[sequence_distinct_reiterate]")
    case_sequence_distinct_reiterate()
    println("[sequence_distinct_quantifiers]")
    caseSequenceDistinctQuantifiers()
    println("[sequence_drop_distinct_zip]")
    case_sequence_drop_distinct_zip()
    println("[sequence_element_access]")
    case_sequence_element_access()
    println("[sequence_edge_cases]")
    case_sequence_edge_cases()
    println("[sequence_inline_find]")
    case_sequence_inline_find()
    println("[sequence_factories_source_backed]")
    case_sequence_factories_source_backed()
    println("[sequence_flat_transforms]")
    case_sequence_flat_transforms()
    println("[sequence_forEach_flatMap]")
    case_sequence_forEach_flatMap()
    println("[sequence_contains]")
    case_sequence_contains()
    println("[sequence_generator_unbounded]")
    case_sequence_generator_unbounded()
    println("[sequence_concat_join]")
    case_sequence_concat_join()
    println("[sequence_join_to_string]")
    case_sequence_join_to_string()
    println("[sequence_shared_map_filter]")
    case_sequence_shared_map_filter()
    println("[sequence_indexed_map_retry_order]")
    case_sequence_indexed_map_retry_order()
    println("[sequence_lazy_eval]")
    case_sequence_lazy_eval()
    println("[sequence_filter_not_null]")
    case_sequence_filter_not_null()
    println("[sequence_nested_transform_lazy]")
    case_sequence_nested_transform_lazy()
    println("[sequence_of_generate]")
    case_sequence_of_generate()
    println("[iterator_identity_scope]")
    case_iterator_identity_scope()
    println("[sequence_single]")
    case_sequence_single()
    println("[sequence_single_or_null]")
    case_sequence_single_or_null()
    println("[sequence_sorted]")
    case_sequence_sorted()
    println("[sequence_natural_sort]")
    case_sequence_natural_sort()
    println("[sequence_sorted_by_descending]")
    case_sequence_sorted_by_descending()
    println("[sequence_sorted_selectors]")
    caseSequenceSortedSelectors()
    println("[sequence_selector_extrema]")
    case_sequence_selector_extrema()
    println("[sequence_comparator_nullable_extrema]")
    caseSequenceComparatorNullableExtrema()
    println("[sequence_comparator_extrema]")
    caseSequenceComparatorExtrema()
    println("[sequence_sorted_descending]")
    case_sequence_sorted_descending()
    println("[sequence_sum]")
    case_sequence_sum()
    println("[sequence_sumby]")
    case_sequence_sumby()
    println("[sequence_inline_aggregates]")
    case_sequence_inline_aggregates()
    println("[sequence_reductions]")
    caseSequenceReductions()
    println("[sequence_inline_find_last]")
    case_sequence_inline_find_last()
    println("[sequence_take]")
    case_sequence_take()
    println("[sequence_take_drop_negative]")
    case_sequence_take_drop_negative()
    println("[sequence_takewhile]")
    case_sequence_takewhile()
    println("[sequence_takewhile_dropwhile]")
    case_sequence_takewhile_dropwhile()
    println("[sequence_tolist]")
    case_sequence_tolist()
    println("[sequence_tomutablelist]")
    case_sequence_tomutablelist()
    println("[sequence_tomutableset]")
    case_sequence_tomutableset()
    println("[sequence_toset]")
    case_sequence_toset()
    println("[sequence_filter_destinations]")
    caseSequenceFilterDestinations()
    println("[sequence_map_destinations]")
    caseSequenceMapDestinations()
    println("[sequence_windowed]")
    case_sequence_windowed()
    println("[sequence_observation]")
    case_sequence_observation()
    println("[sequence_natural_sorted]")
    caseSequenceNaturalSorted()
    println("[sequence_yieldall_lazy_order]")
    case_sequence_yieldall_lazy_order()
    println("[sequence_all_equal]")
    caseSequenceAllEqual()
    println("[historical_jvm_string_line_sequence]")
    caseHistoricalJvmStringLineSequence()
    println("[sequence_zipwithnext]")
    case_sequence_zipwithnext()
}
