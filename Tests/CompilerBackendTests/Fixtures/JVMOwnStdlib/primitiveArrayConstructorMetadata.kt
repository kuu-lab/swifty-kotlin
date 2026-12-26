fun main() {
    val trace = mutableListOf<Int>()
    println(ByteArray(size = 3, init = { i -> trace.add(i); i.toByte() }).toList())
    println(trace)
    println(ShortArray(3) { i -> i.toShort() }.toList())
    println(IntArray(3) { i -> i * 2 }.toList())
    println(LongArray(3) { i -> i.toLong() * 2L }.toList())
    println(FloatArray(3) { i -> i.toFloat() }.toList())
    println(DoubleArray(3) { i -> i.toDouble() }.toList())
    println(CharArray(3) { i -> if (i == 1) 'x' else 'y' }.toList())
    println(BooleanArray(3) { i -> i == 1 }.toList())
    println(IntArray(2).toList())
    println(IntArray(0) { error("must not run") }.size)
    try { IntArray(-1) { error("must not run") } } catch (e: NegativeArraySizeException) { println("negative") }
    println(escape())
}
private fun escape(): Int {
    IntArray(3) { i -> if (i == 1) return 42; i }
    return -1
}
