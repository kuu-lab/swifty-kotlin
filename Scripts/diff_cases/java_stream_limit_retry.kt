// DIFF_EXPECT_STDERR_EMPTY
import java.util.stream.DoubleStream
import java.util.stream.IntStream
import java.util.stream.LongStream
import java.util.stream.Stream

private fun retry(kind: Int, limit: Long) {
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

fun main() {
    for (kind in 0..3) for (limit in listOf(0L, 1L, 3L)) retry(kind, limit)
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
