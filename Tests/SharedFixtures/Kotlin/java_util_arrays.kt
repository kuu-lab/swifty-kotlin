import java.util.Arrays

private class MismatchProbe(
    private val value: Int,
    private val fail: Boolean,
    private val trace: MutableList<String>
) {
    override fun equals(other: Any?): Boolean {
        trace.add("eq:$value")
        if (fail) error("equals must not run for alias")
        return other is MismatchProbe && value == other.value
    }
    override fun hashCode(): Int = value
}

fun main() {
    println(Arrays.asList("a", "b"))
    println(Arrays.asList(1, 2))

    val integers = intArrayOf(4, 2, 6)
    Arrays.fill(integers, 1, 2, 5)
    println(Arrays.toString(integers))
    println(Arrays.binarySearch(intArrayOf(1, 3, 5), 3))
    println(Arrays.binarySearch(intArrayOf(1, 3, 5), 4))
    println(Arrays.equals(intArrayOf(1, 2), intArrayOf(1, 2)))
    println(Arrays.hashCode(intArrayOf(1, 2)))
    println(Arrays.toString(Arrays.copyOf(integers, 5)))
    println(Arrays.toString(Arrays.copyOfRange(integers, 1, 5)))

    val names = arrayOf("b", "a")
    Arrays.fill(names, 1, 2, "c")
    println(Arrays.toString(names))
    println(Arrays.equals(names, arrayOf("b", "c")))
    println(Arrays.binarySearch(arrayOf("a", "b", "c"), "b"))
    println(Arrays.toString(Arrays.copyOfRange(names, 1, 4)))

    val marker = Any()
    val refs = arrayOf<Any?>(Any(), marker, null, Long.MIN_VALUE)
    val range = Arrays.copyOfRange(refs, 1, 6)
    println("range-ref:${range.size}:${range[0] === marker}:${range[1]}:${range[2]}:${range[3]}:${range[4]}")
    println("range-empty:${Arrays.copyOfRange(refs, 4, 4).size}:${Arrays.copyOfRange(refs, 0, 4) !== refs}")

    val words = arrayOf("c", "a", "b")
    Arrays.sort(words)
    println(Arrays.toString(words))
    Arrays.parallelSort(integers)
    println(Arrays.toString(integers))
    val decimals = doubleArrayOf(Double.NaN, 0.0, -0.0, 2.0)
    Arrays.sort(decimals)
    println(Arrays.toString(decimals))

    val nested = arrayOf<Any>(arrayOf(1, 2), intArrayOf(3, 4))
    println(Arrays.deepToString(nested))
    println(Arrays.deepEquals(nested, arrayOf<Any>(arrayOf(1, 2), intArrayOf(3, 4))))
    println(Arrays.deepHashCode(nested) == Arrays.deepHashCode(arrayOf<Any>(arrayOf(1, 2), intArrayOf(3, 4))))
    println(Arrays.mismatch(intArrayOf(1, 2), intArrayOf(1, 3)))
    println(Arrays.mismatch(doubleArrayOf(Double.NaN), doubleArrayOf(Double.NaN)))
    val mismatchTrace = mutableListOf<String>()
    val alias = arrayOf<Any?>(MismatchProbe(7, true, mismatchTrace), null)
    println("mismatch-alias:${Arrays.mismatch(alias, alias)}:$mismatchTrace")
    val left = arrayOf<Any?>(MismatchProbe(2, false, mismatchTrace), null)
    val right = arrayOf<Any?>(MismatchProbe(2, false, mismatchTrace), null)
    println("mismatch-distinct:${Arrays.mismatch(left, right)}:$mismatchTrace")
    println("mismatch-different:${Arrays.mismatch(arrayOf<Any?>("a", null), arrayOf<Any?>("b", null))}")
    try {
        Arrays.mismatch(null as Array<Any?>?, null as Array<Any?>?)
        println("mismatch-null:missing")
    } catch (_: NullPointerException) { println("mismatch-null") }
    println(Arrays.toString(null as IntArray?))
    println(Arrays.equals(null as IntArray?, null))
}
