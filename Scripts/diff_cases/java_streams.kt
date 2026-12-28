// DIFF_EXPECT_STDERR_EMPTY
import java.util.Arrays
import java.util.Comparator
import java.util.Optional
import java.util.function.DoublePredicate
import java.util.function.IntUnaryOperator
import java.util.function.LongPredicate
import java.util.function.ToDoubleFunction
import java.util.function.ToLongFunction
import java.util.stream.DoubleStream
import java.util.stream.IntStream
import java.util.stream.LongStream
import java.util.stream.Stream

fun caseIntStreamAverageOverflow(): String {
    val maximumAverage = IntStream.of(Int.MAX_VALUE, Int.MAX_VALUE).average().getAsDouble()
    val wrappedSum = IntStream.of(Int.MAX_VALUE, Int.MAX_VALUE).sum()
    val minimumAverage = IntStream.of(Int.MIN_VALUE, Int.MIN_VALUE).average().getAsDouble()
    val mixedAverage = IntStream.of(Int.MAX_VALUE, Int.MIN_VALUE).average().getAsDouble()
    return "$maximumAverage|$wrappedSum|$minimumAverage|$mixedAverage"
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

private fun values(stream: IntStream): String = stream.toArray().joinToString(",")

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
    println("[int_stream_average_overflow] ${caseIntStreamAverageOverflow()}")
    println("[java_stream_pipeline_single_use] ${caseJavaStreamPipelineSingleUse()}")
    println("[stream_concat_ownership]")
    caseStreamConcatOwnership()
    println("[java_stream_optional_bounds]")
    caseJavaStreamOptionalBounds()
    println("[java_generic_stream_array_materialization]")
    caseJavaGenericStreamArrayMaterialization()
    println("[charsequence_streams_lazy]")
    caseCharSequenceStreamsRemainLazy()
    println("[primitive_long_double_stream_single_use]")
    casePrimitiveStreamsAreSingleUse()
}
