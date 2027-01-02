fun sumOf(progression: UIntProgression): ULong = progression.sum().toULong()

fun <T : Comparable<T>> clamp(value: T, range: ClosedFloatingPointRange<T>): T = value.coerceIn(range)

fun throughParameter(range: ClosedFloatingPointRange<Double>, value: Double = 5.0): String =
    try {
        value.coerceIn(range).toString()
    } catch (e: IllegalArgumentException) {
        "threw ${e.message}"
    }

class Bounds(val range: ClosedFloatingPointRange<Double>) {
    fun clampFive(): Double = 5.0.coerceIn(range)
}

fun main() {
    println(sumOf(2147483647u..2147483648u step 1))
    println(sumOf(1u..10u step 3))
    val tracked = 2147483647u..2147483648u step 1
    println(tracked.sum().toULong())
    println(clamp(5.0, 0.0..1.0))
    println(clamp(-5.0, 0.0..1.0))
    println(clamp(0.5f, 0.0f..1.0f))
    println(clamp(0.5, 0.0..1.0))
    println(
        try {
            clamp(5.0, 1.0..0.0).toString()
        } catch (e: IllegalArgumentException) {
            e.message
        }
    )
    println(throughParameter(0.0..1.0))
    println(Bounds(0.0..2.0).clampFive())
    val nullable: Double? = 5.0
    println(nullable?.coerceIn(1.0..3.0))
    println(throughParameter(0.0..1.0, Double.NaN))
    println(throughParameter(1.0..0.0))
}
