fun sumOf(progression: UIntProgression): ULong = progression.sum().toULong()

fun <T : Comparable<T>> clamp(value: T, range: ClosedFloatingPointRange<T>): T = value.coerceIn(range)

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
}
