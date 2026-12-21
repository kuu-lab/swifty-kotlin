import kotlin.random.Random
import kotlin.random.nextInt
import kotlin.random.nextLong

private class RecordingRandom : Random() {
    override fun nextBits(bitCount: Int): Int = error("unexpected nextBits")
    override fun nextInt(): Int = 17
    override fun nextLong(): Long = 33L
    override fun nextInt(from: Int, until: Int): Int = from
    override fun nextLong(from: Long, until: Long): Long = from
}

private fun caseSeededAndEmptyRanges() {
    println("[seeded_and_empty_ranges]")
    val a = Random(42)
    val b = Random(42)
    println(a.nextInt(-7..20) == b.nextInt(-7, 21))
    println(a.nextInt(Int.MAX_VALUE - 50..Int.MAX_VALUE) == b.nextInt(Int.MAX_VALUE - 51, Int.MAX_VALUE) + 1)
    println(a.nextInt(Int.MIN_VALUE..Int.MAX_VALUE) == b.nextInt())
    println(a.nextLong(-7L..20L) == b.nextLong(-7L, 21L))
    println(a.nextLong(Long.MAX_VALUE - 50L..Long.MAX_VALUE) == b.nextLong(Long.MAX_VALUE - 51L, Long.MAX_VALUE) + 1L)
    println(a.nextLong(Long.MIN_VALUE..Long.MAX_VALUE) == b.nextLong())
    try {
        a.nextInt(5..4)
        println("No exception")
    } catch (_: IllegalArgumentException) {
        println("IllegalArgumentException")
    }
    try {
        a.nextLong(8L..3L)
        println("No exception")
    } catch (_: IllegalArgumentException) {
        println("IllegalArgumentException")
    }
    println(a.nextInt() == b.nextInt())
}

private fun caseVirtualDispatch() {
    println("[virtual_dispatch]")
    val custom: Random = RecordingRandom()
    println(custom.nextInt(8..10) == 8)
    println(custom.nextLong((Long.MAX_VALUE - 3L)..Long.MAX_VALUE) == Long.MAX_VALUE - 3L)
    println(custom.nextInt(Int.MIN_VALUE..Int.MAX_VALUE) == 17)
    println(custom.nextLong(Long.MIN_VALUE..Long.MAX_VALUE) == 33L)
}

private fun caseDefaultRangeMaxima() {
    println("[default_range_maxima]")
    val c: Random = Random.Default
    println(c.nextInt(Int.MAX_VALUE..Int.MAX_VALUE) == Int.MAX_VALUE)
    println(c.nextLong(Long.MAX_VALUE..Long.MAX_VALUE) == Long.MAX_VALUE)
}

private fun caseEdgeRandomNextLongRange() {
    val r = Random(7)
    val value = r.nextLong(10L..15L)
    println(value >= 10L && value <= 15L)

    try {
        r.nextLong(15L..10L)
        println(false)
    } catch (_: IllegalArgumentException) {
        println("IllegalArgumentException")
        println(true)
    }
}

private fun caseEdgeRandomNextIntRange() {
    val r = Random(7)
    val value = r.nextInt(10..15)
    println(value >= 10 && value <= 15)
    val range = 20..25
    val variableRangeValue = r.nextInt(range)
    println(variableRangeValue >= 20 && variableRangeValue <= 25)

    try {
        r.nextInt(15..10)
        println(false)
    } catch (_: IllegalArgumentException) {
        println("IllegalArgumentException")
        println(true)
    }
}

fun main() {
    println("[edge_random_next_long_range]")
    caseEdgeRandomNextLongRange()
    println("[edge_random_next_int_range]")
    caseEdgeRandomNextIntRange()

    caseSeededAndEmptyRanges()
    caseVirtualDispatch()
    caseDefaultRangeMaxima()
}
