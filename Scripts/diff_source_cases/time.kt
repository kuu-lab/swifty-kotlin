import kotlin.time.Duration
import kotlin.time.Duration.Companion.days
import kotlin.time.Duration.Companion.hours
import kotlin.time.Duration.Companion.microseconds
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.minutes
import kotlin.time.Duration.Companion.nanoseconds
import kotlin.time.Duration.Companion.seconds
import kotlin.time.DurationUnit

fun <T> genericHash(x: T): Int = x.hashCode()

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

private fun caseDurationIsoStringAndParse() {
    println(3.nanoseconds.toIsoString())
    println(Duration.parse("PT1H30M").toIsoString())
    println(Duration.parse("PT1H30M").inWholeMinutes)
    println(Duration.parse("1.5h").inWholeMinutes)
    println(Duration.parseOrNull("1 hour 30 minutes") == null)
    println(Duration.parse("1.005s").toString())
    println(Duration.parse("1.000005s").toString())
    println(Duration.parse("1.000000005s").toString())
    println(Duration.parse("1.005s").toIsoString())
    println(Duration.parse("1.005s").toString(DurationUnit.SECONDS, 6))
    println(Duration.parseOrNull("1m 2h") == null)
    println(Duration.parseOrNull("1m 2m") == null)
    println(Duration.parse("9223372036854775807d").isInfinite())
    println(Duration.parse("0.016666666666666666666m").inWholeNanoseconds)
}

private fun caseDurationParseIsoString() {
    println(Duration.parseIsoString("P1DT2H3M4.005S").inWholeSeconds)
    println(Duration.parseIsoStringOrNull("PT1H30M") == null)
    println(Duration.parseIsoStringOrNull("1h 30m") == null)
}

private fun caseDurationInvalidInput() {
    try {
        Duration.parse("not a duration")
    } catch (e: IllegalArgumentException) {
        println("iae-parse")
    }
    try {
        Duration.parseIsoString("not iso")
    } catch (e: IllegalArgumentException) {
        println("iae-parseIsoString")
    }
    println("done")
}

private fun caseDurationToComponentsOverloads() {
    val composite = 1.days + 2.hours + 3.minutes + 4.seconds + 5.nanoseconds
    composite.toComponents { days, hours, minutes, seconds, nanoseconds ->
        println(days)
        println(hours)
        println(minutes)
        println(seconds)
        println(nanoseconds)
    }
    composite.toComponents { hours, minutes, seconds, nanoseconds ->
        println(hours)
        println(minutes)
        println(seconds)
        println(nanoseconds)
    }
    composite.toComponents { minutes, seconds, nanoseconds ->
        println(minutes)
        println(seconds)
        println(nanoseconds)
    }
    (-1500).milliseconds.toComponents { seconds, nanoseconds ->
        println(seconds)
        println(nanoseconds)
    }
}

private fun caseDurationHashCode() {
    val d = 5.seconds
    println(d.hashCode())
    println((d as Any).hashCode())
    println(genericHash(d))

    val nullable: Duration? = d
    println(nullable?.hashCode())

    println(0.seconds.hashCode())
    println(1.nanoseconds.hashCode())
    println((1.nanoseconds as Any).hashCode())
}

fun main() {
    caseDurationUnitExtensionsInt()
    caseDurationUnitExtensionsLong()
    caseDurationInWholeAccessors()
    caseDurationIsoStringAndParse()
    caseDurationParseIsoString()
    caseDurationInvalidInput()
    caseDurationToComponentsOverloads()
    caseDurationHashCode()
}
