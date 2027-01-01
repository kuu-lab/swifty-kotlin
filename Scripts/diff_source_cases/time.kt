import kotlin.time.Duration.Companion.days
import kotlin.time.Duration.Companion.hours
import kotlin.time.Duration.Companion.microseconds
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.minutes
import kotlin.time.Duration.Companion.nanoseconds
import kotlin.time.Duration.Companion.seconds

private fun caseDurationUnitExtensionsInt() {
    println(1.seconds.inWholeSeconds)
    println(1500.milliseconds.inWholeMilliseconds)
    println(7.microseconds.inWholeMicroseconds)
    println(7.nanoseconds.inWholeNanoseconds)
    println(3.minutes.inWholeMinutes)
    println(2.hours.inWholeHours)
    // 4 days expressed in hours: 4 * 24 = 96
    println(4.days.inWholeHours)
}

private fun caseDurationUnitExtensionsLong() {
    println(5L.seconds.inWholeSeconds)
    println(2500L.milliseconds.inWholeMilliseconds)
    // 1_000_000 ns == 1 ms
    println(1_000_000L.nanoseconds.inWholeMilliseconds)
    println(5L.microseconds.inWholeMicroseconds)
    println(5L.minutes.inWholeSeconds)
    println(5L.hours.inWholeMinutes)
    println(5L.days.inWholeHours)
    println((-5L).hours.inWholeHours)
    println(0L.days.inWholeNanoseconds)

    println(9223372036854775807L.days.isInfinite())
    println(9223372036854775807L.hours.isInfinite())
    println(9223372036854775807L.minutes.isInfinite())
    println(9223372036854775807L.microseconds.isInfinite())
}

private fun caseDurationInWholeAccessors() {
    val twoHours = 2.hours
    println(twoHours.inWholeHours)
    println(twoHours.inWholeMinutes)
    println(twoHours.inWholeSeconds)
    println(twoHours.inWholeMilliseconds)
    println(twoHours.inWholeMicroseconds)
    println(twoHours.inWholeNanoseconds)
}

fun main() {
    caseDurationUnitExtensionsInt()
    caseDurationUnitExtensionsLong()
    caseDurationInWholeAccessors()
}
