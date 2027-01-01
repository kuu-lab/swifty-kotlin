// DIFF_EXPECT_STDERR_EMPTY
import java.util.Arrays
import java.util.Comparator
import java.util.Optional
import java.util.function.DoublePredicate
import java.util.function.IntUnaryOperator
import java.util.function.LongPredicate
import java.util.function.ToDoubleFunction
import java.util.function.ToLongFunction
import java.util.stream.Collectors
import java.util.stream.DoubleStream
import java.util.stream.IntStream
import java.util.stream.LongStream
import java.util.stream.Stream

private fun retryStreamLimit(kind: Int, limit: Long) {
    val failure = IllegalStateException("advance")
    var calls = 0
    fun advance(value: Int): Int {
        calls++
        if (calls == 1) throw failure
        return value + 1
    }
    val cursor: Iterator<*> = when (kind) {
        0 -> Stream.iterate(1) { advance(it) }.limit(limit).iterator()
        1 -> IntStream.iterate(1) { advance(it) }.limit(limit).boxed().iterator()
        2 -> LongStream.iterate(1L) { advance(it.toInt()).toLong() }.limit(limit).boxed().iterator()
        else -> DoubleStream.iterate(1.0) { advance(it.toInt()).toDouble() }.limit(limit).boxed().iterator()
    }
    println("$kind:$limit")
    repeat(4) {
        try {
            if (cursor.hasNext()) println(cursor.next()) else println("end")
        } catch (e: IllegalStateException) {
            println(e === failure)
        }
    }
    println("calls:$calls")
}

private fun caseStreamLimitRetry() {
    for (kind in 0..3) for (limit in listOf(0L, 1L, 3L)) retryStreamLimit(kind, limit)
    val cursor = Stream.iterate(1) { it + 1 }.limit(2L).map {
        if (it == 1) error("downstream")
        it
    }.iterator()
    try {
        println(cursor.next())
    } catch (e: IllegalStateException) {
        println(e.message)
    }
    println(cursor.next())
    println(cursor.hasNext())
}

private fun caseIterateSeedAndAdvanceOrder() {
    for (kind in 0..3) for (limit in listOf(0L, 1L, 3L)) for (fail in listOf(false, true)) {
        var calls = 0
        try {
            val result = when (kind) {
                0 -> Stream.iterate("x") { calls++; if (fail) error("advance"); it + "x" }.limit(limit).toList().joinToString(",")
                1 -> IntStream.iterate(7) { calls++; if (fail) error("advance"); it + 1 }.limit(limit).toArray().joinToString(",")
                2 -> LongStream.iterate(7L) { calls++; if (fail) error("advance"); it + 1L }.limit(limit).toArray().joinToString(",")
                else -> DoubleStream.iterate(7.5) { calls++; if (fail) error("advance"); it + 1.0 }.limit(limit).toArray().joinToString(",")
            }
            println("$kind:$limit:$fail:$result:$calls")
        } catch (e: IllegalStateException) {
            println("$kind:$limit:$fail:${e.message}:$calls")
        }
    }
}

fun caseIntStreamAverageOverflow(): String {
    val maximumAverage = IntStream.of(Int.MAX_VALUE, Int.MAX_VALUE).average().getAsDouble()
    val wrappedSum = IntStream.of(Int.MAX_VALUE, Int.MAX_VALUE).sum()
    val minimumAverage = IntStream.of(Int.MIN_VALUE, Int.MIN_VALUE).average().getAsDouble()
    val mixedAverage = IntStream.of(Int.MAX_VALUE, Int.MIN_VALUE).average().getAsDouble()
    return "$maximumAverage|$wrappedSum|$minimumAverage|$mixedAverage"
}

private fun caseLongStreamAverageAccumulation() {
    println(LongStream.of(9_007_199_254_740_992L, 1L, -9_007_199_254_740_992L).average().getAsDouble())
    println(LongStream.of(Long.MAX_VALUE, 1L, -Long.MAX_VALUE).average().getAsDouble())
    println(LongStream.of(Long.MAX_VALUE, Long.MAX_VALUE).average().getAsDouble())
    println(LongStream.of(Long.MIN_VALUE, Long.MIN_VALUE).average().getAsDouble())
    println(LongStream.of(Long.MIN_VALUE, Long.MAX_VALUE, 1L).average().getAsDouble())
    println(LongStream.of(7L, 8L, 9L).average().getAsDouble())
    println(LongStream.empty().average().isPresent())
    val once = LongStream.of(3L)
    println(once.average().getAsDouble())
    try {
        println(once.average().getAsDouble())
    } catch (e: IllegalStateException) {
        println(e.message)
    }
}

fun caseJavaStreamPipelineSingleUse(): String {
    val stream = IntStream.of(1, 2, 2, 3).mapToObj { "value$it" }.distinct()
    val result = stream.toList().joinToString(",")
    val secondUse = try {
        stream.count().toString()
    } catch (failure: IllegalStateException) {
        failure.javaClass.simpleName
    }
    return "$result|$secondUse"
}

private fun caseStreamConcatSourceSequences() {
    println(Stream.concat(Stream.of("a"), Stream.of("b")).toList())
    println(Stream.concat(Stream.generate { "g" }.limit(2), Stream.of("h").map { it + "1" }.filter { true }).toList())
    println(Stream.concat(Stream.of("x").map { it }, Stream.generate { "y" }).limit(3).toList())
}

private fun concatReuse(stream: Stream<String>): String = try {
    stream.count().toString()
} catch (e: IllegalStateException) {
    e.message ?: "rejected"
}

private fun caseStreamConcatOwnership() {
    for (alias in listOf(false, true)) for (firstUsed in listOf(false, true)) for (secondUsed in listOf(false, true)) {
        val first = Stream.of("a", "b")
        val second = if (alias) first else Stream.of("c", "d")
        if (firstUsed) concatReuse(first)
        if (secondUsed) concatReuse(second)
        val label = "$alias:$firstUsed:$secondUsed"
        try {
            val combined = Stream.concat(first, second)
            println("$label:${combined.limit(3).toList().joinToString(",")}")
        } catch (e: IllegalStateException) {
            println("$label:${e.message}")
        }
        println(concatReuse(first))
        println(concatReuse(second))
    }
    val trace = mutableListOf<String>()
    val first = Stream.of("a", "b").map { trace.add(it); it }
    val second = Stream.of("c", "d").map { trace.add(it); it }
    val combined = Stream.concat(first, second)
    println(trace.joinToString(","))
    println(combined.limit(3).toList().joinToString(","))
    println(trace.joinToString(","))
}

private fun <T> streamFirst(s: Stream<T>): Optional<T> = s.findFirst()
private fun <T> streamAny(s: Stream<T>): Optional<T> = s.findAny()
private fun <T> streamReduce(s: Stream<T>, op: java.util.function.BinaryOperator<T>): Optional<T> = s.reduce(op)
private fun <T> streamMax(s: Stream<T>, comparator: Comparator<in T>): Optional<T> = s.max(comparator)
private fun <T> streamMin(s: Stream<T>, comparator: Comparator<in T>): Optional<T> = s.min(comparator)

private fun streamTerminalNpe(label: String, f: () -> Unit) {
    try { f(); println("$label: missed") }
    catch (e: NullPointerException) { println("$label: NPE") }
}
private fun caseStreamConcatParallelFlag() {
    println(Stream.concat(Stream.of("a").parallel(), Stream.of("b")).isParallel())
    println(Stream.concat(Stream.of("a"), Stream.of("b").parallel()).isParallel())
    println(Stream.concat(Stream.of("a"), Stream.of("b")).isParallel())
}

private fun caseStreamFlatMapNullStream() {
    println(Stream.of("a", "b").flatMap { if (it == "a") null else Stream.of(it) }.toList())
    println(Stream.of("a").flatMap<String> { null }.toList())
}

private fun caseJavaStreamOptionalBounds() {
    val nullsFirst = Comparator<String?> { a, b ->
        if (a == null) { if (b == null) 0 else -1 }
        else if (b == null) 1 else a.compareTo(b)
    }
    println(streamFirst(Stream.of<String?>("x", null)).get())
    println(streamAny(Stream.empty<String?>()).isEmpty())
    println(Stream.ofNullable<String?>(null).count())
    println(Stream.of<String?>(null, "x").map { it ?: "fallback" }.toList())
    println(streamReduce(Stream.of("x", "y")) { a, b -> a + b }.get())
    println(streamReduce(Stream.empty<String?>()) { a, _ -> a }.isEmpty())
    println(streamMax(Stream.of<String?>("a", null), nullsFirst).get())
    println(streamMin(Stream.empty<String?>(), nullsFirst).isEmpty())
    streamTerminalNpe("first") { streamFirst(Stream.of<String?>(null, "x")) }
    streamTerminalNpe("any") { streamAny(Stream.of<String?>(null)) }
    streamTerminalNpe("reduce") { streamReduce(Stream.of<String?>("x", "y")) { _, _ -> null } }
    streamTerminalNpe("max") { streamMax(Stream.of<String?>(null), nullsFirst) }
    streamTerminalNpe("min") { streamMin(Stream.of<String?>("a", null), nullsFirst) }
    val present = streamFirst(Stream.of<String?>("x", null))
    println(present.filter { it == "x" }.get())
    println(present.filter { false }.isEmpty())
    println(streamFirst(Stream.empty<String?>()).filter { error("empty predicate") }.isEmpty())
    println(Optional.empty<String>().isEmpty())
    println(Optional.ofNullable<String>(null).isEmpty())
}

private fun caseStreamFlatMapNestedOwnership() {
    for (shape in 0..2) for (used in listOf(false, true)) for (limit in listOf(0L, 1L, 3L)) {
        val nested = if (shape == 1) Stream.empty<String>() else Stream.of("a", "b")
        if (used) nested.count()
        val trace = mutableListOf<String>()
        val combined = Stream.of("0", "1", "2").flatMap {
            trace.add("M$it")
            if (shape == 2) Stream.of("f$it") else nested
        }
        val result = try {
            combined.limit(limit).toList().joinToString(",")
        } catch (e: IllegalStateException) {
            e.message ?: "rejected"
        }
        val reuse = try {
            nested.count().toString()
        } catch (e: IllegalStateException) {
            e.message ?: "rejected"
        }
        println("$shape:$used:$limit:$result:${trace.joinToString(",")}:$reuse")
    }
    for (limit in listOf(1L, 3L)) {
        val trace = mutableListOf<String>()
        try {
            val combined = Stream.of("a", "b").flatMap {
                trace.add(it)
                if (it == "b") error("mapper")
                Stream.of(it)
            }
            println("$limit:${combined.limit(limit).toList().joinToString(",")}:${trace.joinToString(",")}")
        } catch (e: IllegalStateException) {
            println("$limit:${e.message}:${trace.joinToString(",")}")
        }
    }
}

private fun <T> arraySliceStream(values: Array<out T>, start: Int, end: Int): Stream<T> =
    Arrays.stream(values, start, end)

private fun <T> materializeStream(stream: Stream<T>): Array<Any?> = stream.toArray()

private fun caseJavaGenericStreamArrayMaterialization() {
    val values = arrayOf<String?>("before", null, "inside", "after")
    val selected = arraySliceStream(values, 1, 3)
    println(materializeStream(selected).joinToString())
    try {
        selected.count()
        println("second: missed")
    } catch (e: IllegalStateException) {
        println("second: rejected")
    }
    println(materializeStream(arraySliceStream(values, 2, 2)).size)
    try {
        arraySliceStream(values, -1, 2)
        println("bounds: missed")
    } catch (e: IndexOutOfBoundsException) {
        println("bounds: rejected")
    }
    val boxed: Array<Any?> = materializeStream(Stream.of<Any?>(Long.MIN_VALUE, 17, null, "tail"))
    println(boxed.joinToString())
    println(boxed[0] is Long)
    println(boxed[1] is Int)
    println(boxed[2] == null)
    println(materializeStream(Stream.empty<String>()).size)
}

private fun streamMutation(action: () -> Unit) {
    try {
        action()
        println("mutated")
    } catch (e: UnsupportedOperationException) {
        println("UnsupportedOperationException")
    }
}

private fun caseStreamToListMutability() {
    val source = Stream.of<String?>("first", null, "last")
    val items = source.toList() as MutableList<String?>
    println(items)
    streamMutation { items.add("another") }
    streamMutation { items[0] = "other" }
    streamMutation { items.removeAt(1) }
    streamMutation { items.remove("absent") }
    streamMutation { items.addAll(emptyList()) }
    streamMutation { items.subList(0, 1).clear() }
    val cursor = items.listIterator()
    println(cursor.next())
    streamMutation { cursor.remove() }
    streamMutation { cursor.set("changed") }
    streamMutation { cursor.add(null) }
    println(items)
    val empty = Stream.empty<Int>().toList() as MutableList<Int>
    streamMutation { empty.clear() }
    val single = Stream.of(1).toList() as MutableList<Int>
    streamMutation { single.add(2) }
    try {
        println(source.count())
    } catch (e: IllegalStateException) {
        println("IllegalStateException")
    }
    val collected = Stream.of(1, 2).collect(Collectors.toList()) as MutableList<Int>
    collected.add(3)
    println(collected)
    val copy = sequenceOf(1, 2).toMutableList()
    copy.add(3)
    println(copy)
}

private fun caseGenericStreamTerminalTraversal() {
    for (mode in 0..2) for (pattern in 0..3) {
        val trace = mutableListOf<String>()
        val stream = when (pattern) {
            0 -> Stream.empty<Any?>()
            1 -> Stream.of<Any?>(Long.MIN_VALUE, null, "tail")
            2 -> Stream.of<Any?>("first", null, "tail")
            else -> Stream.of<Any?>("first", "stop", "never")
        }
        val predicate = java.util.function.Predicate<Any?> { value ->
            trace.add(value.toString())
            if (value == "stop") error("match stop")
            if (mode == 1) value != null else value == null
        }
        try {
            val result = if (mode == 0) stream.anyMatch(predicate)
                else if (mode == 1) stream.allMatch(predicate) else stream.noneMatch(predicate)
            println("$mode:$pattern:$result:$trace")
        } catch (e: IllegalStateException) { println("$mode:$pattern:${e.message}:$trace") }
        try { stream.count(); println("reuse=accepted") }
        catch (_: IllegalStateException) { println("reuse=rejected") }
    }
    for (pattern in 0..2) {
        val trace = mutableListOf<String>()
        val stream = when (pattern) {
            0 -> Stream.empty<String?>()
            1 -> Stream.of<String?>(null, "a", "b")
            else -> Stream.of<String?>("a", "stop", "never")
        }
        try {
            val reduced = stream.reduce("seed") { acc, value ->
                trace.add("$acc:$value")
                if (value == "stop") error("reduce stop")
                if (value == null) null else "$acc/$value"
            }
            println("$pattern:$reduced:$trace")
        } catch (e: IllegalStateException) { println("$pattern:${e.message}:$trace") }
        try { stream.count(); println("reuse=accepted") }
        catch (_: IllegalStateException) { println("reuse=rejected") }
    }
}

private fun values(stream: IntStream): String = stream.toArray().joinToString(",")

private fun caseDoubleStreamCompensatedSum() {
    println(DoubleStream.of(1.0e16, 1.0, 1.0, -1.0e16).sum())
    println(DoubleStream.of(7.5, 8.0, -1.5).sum())
    println(DoubleStream.of(Double.MAX_VALUE, Double.MAX_VALUE).sum())
    println(DoubleStream.of(Double.POSITIVE_INFINITY, 1.0).sum())
    println(DoubleStream.of(Double.NEGATIVE_INFINITY, 1.0).sum())
    println(DoubleStream.of(Double.POSITIVE_INFINITY, Double.NEGATIVE_INFINITY).sum().isNaN())
    println(DoubleStream.of(Double.NaN, 1.0).sum().isNaN())
    println(DoubleStream.of(-0.0).sum().toBits())
    println(DoubleStream.of(0.0, -0.0).sum().toBits())
    println(DoubleStream.empty().sum().toBits())
    val once = DoubleStream.of(2.5)
    println(once.sum())
    try {
        println(once.sum())
    } catch (e: IllegalStateException) {
        println(e.message)
    }
}

private class MutableSequence : CharSequence {
    private val contents = StringBuilder("A")
    override val length: Int get() = contents.length
    override fun get(index: Int): Char = contents[index]
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence =
        contents.subSequence(startIndex, endIndex)
    fun append(value: String) { contents.append(value) }
}

private fun caseCharSequenceStreamsRemainLazy() {
    val text: CharSequence = "A\uD83D\uDE00B"
    println("chars=" + values(text.chars()))
    println("points=" + values(text.codePoints()))
    println("empty=" + values("".codePoints()))
    val unpaired: CharSequence = StringBuilder().append(charArrayOf('X', '\uD800', 'Y', '\uDC00'))
    println("unpaired=" + values(unpaired.codePoints()))

    val mutable = StringBuilder("A")
    val mapped = mutable.chars().map(IntUnaryOperator { it + 1 })
    mutable.append("B")
    println("late-map=" + mapped.sum())
    val boxedBuilder = StringBuilder("A")
    val boxed = boxedBuilder.codePoints().boxed()
    boxedBuilder.append("B")
    println("late-boxed=" + boxed.count())
    val custom = MutableSequence()
    val customStream = (custom as CharSequence).codePoints()
    custom.append("B")
    println("late-custom=" + customStream.sum())

    var calls = 0
    val short = "ABC".chars().map(IntUnaryOperator { calls++; it })
    println("calls-before=$calls")
    println("first=" + short.findFirst().getAsInt())
    println("calls-after=$calls")

    val converted = StringBuilder("A")
    val longs = converted.chars().boxed().mapToLong(ToLongFunction<Int> { (it + 1).toLong() })
    converted.append("B")
    println("late-long=" + longs.sum())
    val once = "A".chars()
    println("once=" + once.count())
    try { once.count(); println("reuse=accepted") } catch (e: IllegalStateException) { println("reuse=rejected") }
}

private fun caseIntStreamTerminalTraversal() {
    for (mode in 0..2) for (pattern in 0..3) {
        val trace = mutableListOf<Int>()
        val stream = when (pattern) {
            0 -> IntStream.empty()
            1 -> IntStream.of(Int.MIN_VALUE, 0, Int.MAX_VALUE)
            2 -> IntStream.of(1, 2, 3)
            else -> IntStream.of(1, -7, 3)
        }
        val predicate = java.util.function.IntPredicate { value ->
            trace.add(value)
            if (value == -7) error("int match stop")
            if (mode == 1) value != 0 else value == 0
        }
        try {
            val result = if (mode == 0) stream.anyMatch(predicate)
                else if (mode == 1) stream.allMatch(predicate) else stream.noneMatch(predicate)
            println("$mode:$pattern:$result:$trace")
        } catch (e: IllegalStateException) { println("$mode:$pattern:${e.message}:$trace") }
        try { stream.count(); println("reuse=accepted") }
        catch (_: IllegalStateException) { println("reuse=rejected") }
    }
    for (pattern in 0..2) {
        val trace = mutableListOf<String>()
        val stream = when (pattern) {
            0 -> IntStream.empty()
            1 -> IntStream.of(Int.MIN_VALUE, 2, Int.MAX_VALUE)
            else -> IntStream.of(1, -7, 3)
        }
        try {
            val result = stream.reduce(7) { acc, value ->
                trace.add("$acc:$value")
                if (value == -7) error("int reduce stop")
                acc - value
            }
            println("$pattern:$result:$trace")
        } catch (e: IllegalStateException) { println("$pattern:${e.message}:$trace") }
        try { stream.count(); println("reuse=accepted") }
        catch (_: IllegalStateException) { println("reuse=rejected") }
    }
}

private fun casePrimitiveStreamsAreSingleUse() {
    val longs = LongStream.of(1L, 2L, 3L)
    var calls = 0
    val filtered = longs.filter(LongPredicate { calls++; it > 1L })
    println("long-before=$calls")
    try { longs.sum(); println("long-parent=accepted") }
    catch (e: IllegalStateException) { println("long-parent=rejected") }
    println("long-first=${filtered.findFirst().getAsLong()}")
    println("long-calls=$calls")
    try { filtered.count(); println("long-child=accepted") }
    catch (e: IllegalStateException) { println("long-child=rejected") }

    val doubles = DoubleStream.of(1.5, 2.5)
    val boxed = doubles.boxed()
    try { doubles.sum(); println("double-parent=accepted") }
    catch (e: IllegalStateException) { println("double-parent=rejected") }
    println("boxed-count=${boxed.count()}")
    try { boxed.count(); println("boxed-reuse=accepted") }
    catch (e: IllegalStateException) { println("boxed-reuse=rejected") }

    println("[double_stream_compensated_average]")
    println(DoubleStream.of(1.0e16, 1.0, 1.0, -1.0e16).average().getAsDouble())
    println(DoubleStream.of(7.5, 8.0, -1.5).average().getAsDouble())
    println(DoubleStream.of(Double.MAX_VALUE, Double.MAX_VALUE).average().getAsDouble())
    println(DoubleStream.of(Double.POSITIVE_INFINITY, 1.0).average().getAsDouble())
    println(DoubleStream.of(Double.NEGATIVE_INFINITY, 1.0).average().getAsDouble())
    println(DoubleStream.of(Double.POSITIVE_INFINITY, Double.NEGATIVE_INFINITY).average().getAsDouble().isNaN())
    println(DoubleStream.of(Double.NaN, 1.0).average().getAsDouble().isNaN())
    println(DoubleStream.of(-0.0).average().getAsDouble().toBits())
    println(DoubleStream.of(0.0, -0.0).average().getAsDouble().toBits())
    println(DoubleStream.empty().average().isPresent())
    val averageOnce = DoubleStream.of(2.5)
    println(averageOnce.average().getAsDouble())
    try {
        println(averageOnce.average().getAsDouble())
    } catch (e: IllegalStateException) {
        println(e.message)
    }

    val longConverted = Stream.of("a", "bb").mapToLong(ToLongFunction<String> { it.length.toLong() })
    println("long-sum=${longConverted.sum()}")
    try { longConverted.sum(); println("long-reuse=accepted") }
    catch (e: IllegalStateException) { println("long-reuse=rejected") }

    var doubleCalls = 0
    val doubleConverted = Stream.of("a", "bb").mapToDouble(ToDoubleFunction<String> { it.length.toDouble() })
        .filter(DoublePredicate { doubleCalls++; it > 0.0 })
    println("double-before=$doubleCalls")
    println("double-first=${doubleConverted.findFirst().getAsDouble()}")
    println("double-calls=$doubleCalls")
    try { doubleConverted.count(); println("double-reuse=accepted") }
    catch (e: IllegalStateException) { println("double-reuse=rejected") }

    val empty = LongStream.empty()
    println("empty-present=${empty.min().isPresent()}")
    try { empty.max(); println("empty-reuse=accepted") }
    catch (e: IllegalStateException) { println("empty-reuse=rejected") }

    val validAfterLongError = LongStream.of(4L)
    try { validAfterLongError.limit(-1L); println("long-limit=accepted") }
    catch (e: IllegalArgumentException) { println("long-limit=rejected") }
    println("long-after-limit=${validAfterLongError.sum()}")
    val validAfterDoubleError = DoubleStream.of(4.5)
    try { validAfterDoubleError.skip(-1L); println("double-skip=accepted") }
    catch (e: IllegalArgumentException) { println("double-skip=rejected") }
    println("double-after-skip=${validAfterDoubleError.sum()}")
}

fun main() {
    caseStreamConcatParallelFlag()
    caseStreamFlatMapNullStream()
    println("[iterate_seed_and_advance_order]")
    caseIterateSeedAndAdvanceOrder()
    println("[stream_limit_retry]")
    caseStreamLimitRetry()
    println("[int_stream_average_overflow] ${caseIntStreamAverageOverflow()}")
    println("[long_stream_average_accumulation]")
    caseLongStreamAverageAccumulation()
    println("[java_stream_pipeline_single_use] ${caseJavaStreamPipelineSingleUse()}")
    println("[stream_concat_ownership]")
    caseStreamConcatOwnership()
    println("[java_stream_optional_bounds]")
    caseJavaStreamOptionalBounds()
    println("[stream_flatmap_nested_ownership]")
    caseStreamFlatMapNestedOwnership()
    println("[java_generic_stream_array_materialization]")
    caseJavaGenericStreamArrayMaterialization()
    println("[java_generic_stream_terminal_traversal]")
    caseGenericStreamTerminalTraversal()
    println("[stream_to_list_mutability]")
    caseStreamToListMutability()
    println("[charsequence_streams_lazy]")
    caseCharSequenceStreamsRemainLazy()
    println("[double_stream_compensated_sum]")
    caseDoubleStreamCompensatedSum()
    println("[primitive_long_double_stream_single_use]")
    casePrimitiveStreamsAreSingleUse()
    println("[int_stream_terminal_traversal]")
    caseIntStreamTerminalTraversal()
    println("[stream_concat_source_sequences]")
    caseStreamConcatSourceSequences()
}
