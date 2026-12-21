// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the JVM official-runtime producer contract of runM11.
// DIFF_JVM_RUNTIME_PARITY: official-jar

import kotlin.time.Duration.Companion.seconds
import kotlin.time.Duration

private val officialDurationResults = mutableListOf<String>()

private fun <T> observeDurationOfficial(actual: T) {
    val text = actual.toString()
    officialDurationResults.add(text)
    println(text)
}

private fun caseDurationPlusValueClassAbiMatchesKotlinc() {
    val sum = 30.seconds.plus(20.seconds)
    observeDurationOfficial(sum.inWholeSeconds)
}

private fun caseDurationPlusAssignValueClassAbiMatchesKotlinc() {
    var duration = 30.seconds
    duration += 20.seconds
    observeDurationOfficial(duration.inWholeSeconds)
}

private fun caseDurationNullablePlusValueClassAbiMatchesKotlincWithoutClasspath() {
    val duration: Duration? = 30.seconds
    observeDurationOfficial(duration?.plus(20.seconds)?.inWholeSeconds)
    val absent: Duration? = null
    observeDurationOfficial(absent?.plus(20.seconds)?.inWholeSeconds)
}

fun main() {
    println("[durationPlusValueClassAbiMatchesKotlinc]")
    officialDurationResults.clear()
    caseDurationPlusValueClassAbiMatchesKotlinc()
    check(officialDurationResults == listOf(
        "50"
    ))
    println("[durationPlusAssignValueClassAbiMatchesKotlinc]")
    officialDurationResults.clear()
    caseDurationPlusAssignValueClassAbiMatchesKotlinc()
    check(officialDurationResults == listOf(
        "50"
    ))
    println("[durationNullablePlusValueClassAbiMatchesKotlincWithoutClasspath]")
    officialDurationResults.clear()
    caseDurationNullablePlusValueClassAbiMatchesKotlincWithoutClasspath()
    check(officialDurationResults == listOf(
        "50",
        "null"
    ))
}
