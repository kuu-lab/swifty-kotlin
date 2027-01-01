class Offset(val base: Int) {
    fun apply(delta: Int): Int = base + delta
}

fun first(value: Int): Int = value
fun fifth(a: Int, b: Int, c: Int, d: Int, e: Int): Int = e
fun passLong(value: Long): Long = value
fun passFloat(value: Float): Float = value
fun passDouble(value: Double): Double = value
fun passString(value: String): String = value

fun mark(value: Int): Int {
    println(value)
    return value
}

fun divide(value: Int, divisor: Int): Int {
    try {
        return if (divisor < 0) -value else value / divisor
    } catch (error: ArithmeticException) {
        println("caught")
        return -1
    }
}

fun main() {
    println(first(42))
    println(fifth(1, 2, 3, 4, 5))
    println(passLong(4000000000L))
    println(passFloat(1.5f))
    println(passDouble(-0.0))
    println(passString("ok"))
    println(Offset(5).apply(7))
    println(divide(mark(8), mark(2)))
    println(divide(mark(8), mark(0)))
    println(divide(mark(9), mark(-1)))
}
