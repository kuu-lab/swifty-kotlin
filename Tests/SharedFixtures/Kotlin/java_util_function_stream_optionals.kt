import java.lang.Runnable
import java.util.Arrays
import java.util.Objects
import java.util.OptionalDouble
import java.util.OptionalInt
import java.util.OptionalLong
import java.util.function.BiConsumer
import java.util.function.BiFunction
import java.util.function.Consumer
import java.util.function.DoubleConsumer
import java.util.function.IntConsumer
import java.util.function.LongConsumer
import java.util.function.Function
import java.util.function.Predicate
import java.util.function.Supplier
import java.util.function.UnaryOperator
import java.util.stream.Collectors
import java.util.stream.IntStream
import java.util.stream.Stream

private fun optionalError(action: () -> Unit): String = try {
    action()
    "none"
} catch (e: IllegalStateException) {
    e.message ?: ""
}

fun main() {
    val function = Function<Int, Int> { it * 2 }
    val predicate = Predicate<Int> { it > 0 }
    val supplier = Supplier<Int> { 7 }
    val biFunction = BiFunction<Int, Int, Int> { first, second -> first + second }
    val biConsumer = BiConsumer<String, Int> { label, value -> println("$label:$value") }
    val consumer = Consumer<Int> { }

    println(function.apply(3))
    println(predicate.test(1))
    println(supplier.get())
    println(biFunction.apply(2, 4))
    biConsumer.accept("pair", 9)
    consumer.accept(0)

    println(Stream.of(1, 2, 3).filter(Predicate<Int> { it > 1 }).count())
    println(Stream.of(1, 2, 3).map(Function<Int, Int> { it * 2 }).collect(Collectors.toList()).joinToString(","))
    println(IntStream.of(1, 2, 3).sum())
    println(IntStream.range(1, 4).sum())
    println(Arrays.stream(intArrayOf(1, 2, 3)).sum())
    println(Arrays.stream(intArrayOf(1, 2, 3, 4), 1, 3).sum())
    println(listOf(1, 2, 3).stream().map(Function<Int, Int> { it + 1 }).collect(Collectors.toList()).joinToString(","))

    val values = mutableListOf(1, 2, 3)
    values.replaceAll(UnaryOperator<Int> { it * 2 })
    println(values.joinToString(","))
    println(Objects.requireNonNull("value") { "missing" })

    println(OptionalInt.of(5).orElse(0))
    println(OptionalInt.empty().orElse(9))
    println(OptionalInt.of(5).stream().sum())
    println(OptionalLong.of(8L).orElse(0L))
    println(OptionalDouble.of(2.5).orElse(0.0))

    val trace = StringBuilder()
    val onInt = IntConsumer { trace.append("I").append(it).append(',') }
    val onLong = LongConsumer { trace.append("L").append(it).append(',') }
    val onDouble = DoubleConsumer { trace.append("D").append(it).append(',') }
    val onEmpty = Runnable { trace.append("E,") }
    val failEmpty = Runnable { throw IllegalStateException("empty") }
    val failInt = IntConsumer { throw IllegalStateException("int") }
    val failLong = LongConsumer { throw IllegalStateException("long") }
    val failDouble = DoubleConsumer { throw IllegalStateException("double") }
    for (value in intArrayOf(Int.MIN_VALUE, -1, 0, 1, Int.MAX_VALUE)) {
        OptionalInt.of(value).ifPresentOrElse(onInt, failEmpty)
        OptionalInt.empty().ifPresentOrElse(failInt, onEmpty)
    }
    println("optional-int:$trace")
    trace.setLength(0)
    for (value in longArrayOf(Long.MIN_VALUE, -1L, 0L, 1L, Long.MAX_VALUE)) {
        OptionalLong.of(value).ifPresentOrElse(onLong, failEmpty)
        OptionalLong.empty().ifPresentOrElse(failLong, onEmpty)
    }
    println("optional-long:$trace")
    trace.setLength(0)
    for (value in doubleArrayOf(-0.0, 0.0, 2.5, Double.NaN, Double.POSITIVE_INFINITY)) {
        OptionalDouble.of(value).ifPresentOrElse(onDouble, failEmpty)
        OptionalDouble.empty().ifPresentOrElse(failDouble, onEmpty)
    }
    println("optional-double:$trace")
    trace.setLength(0)
    println("optional-errors:${optionalError { OptionalInt.of(7).ifPresentOrElse(failInt, onEmpty) }}:${optionalError { OptionalInt.empty().ifPresentOrElse(onInt, failEmpty) }}:${optionalError { OptionalLong.of(7L).ifPresentOrElse(failLong, onEmpty) }}:${optionalError { OptionalLong.empty().ifPresentOrElse(onLong, failEmpty) }}:${optionalError { OptionalDouble.of(7.0).ifPresentOrElse(failDouble, onEmpty) }}:${optionalError { OptionalDouble.empty().ifPresentOrElse(onDouble, failEmpty) }}:${trace.length}")
}
