package java.time

public class Duration private constructor(
    public val seconds: Long,
    public val nano: Int,
) : Comparable<Duration> {
    public fun getSeconds(): Long = seconds

    public fun getNano(): Int = nano

    public fun isZero(): Boolean = seconds == 0L && nano == 0

    public fun isNegative(): Boolean = seconds < 0L

    public fun plus(other: Duration): Duration =
        ofSeconds(java.lang.Math.addExact(seconds, other.seconds), nano.toLong() + other.nano)

    public fun minus(other: Duration): Duration =
        if (other.seconds == Long.MIN_VALUE) {
            ofSeconds(java.lang.Math.addExact(seconds, Long.MAX_VALUE), nano.toLong() - other.nano).plusSeconds(1L)
        } else {
            ofSeconds(java.lang.Math.addExact(seconds, -other.seconds), nano.toLong() - other.nano)
        }

    public fun plusSeconds(secondsToAdd: Long): Duration = ofSeconds(java.lang.Math.addExact(seconds, secondsToAdd), nano.toLong())

    public fun plusMillis(millisToAdd: Long): Duration = plus(ofMillis(millisToAdd))

    public fun plusNanos(nanosToAdd: Long): Duration = ofSeconds(
        java.lang.Math.addExact(seconds, nanosToAdd / javaTimeNanosPerSecond),
        nano.toLong() + nanosToAdd % javaTimeNanosPerSecond
    )

    public fun minusSeconds(secondsToSubtract: Long): Duration =
        if (secondsToSubtract == Long.MIN_VALUE) plusSeconds(Long.MAX_VALUE).plusSeconds(1L) else plusSeconds(-secondsToSubtract)

    public fun minusMillis(millisToSubtract: Long): Duration =
        if (millisToSubtract == Long.MIN_VALUE) plusMillis(Long.MAX_VALUE).plusMillis(1L) else plusMillis(-millisToSubtract)

    public fun minusNanos(nanosToSubtract: Long): Duration =
        if (nanosToSubtract == Long.MIN_VALUE) plusNanos(Long.MAX_VALUE).plusNanos(1L) else plusNanos(-nanosToSubtract)

    public fun multipliedBy(multiplicand: Long): Duration {
        if (isZero() || multiplicand == 0L) return ZERO
        if (multiplicand == 1L) return this
        if (multiplicand == -1L) return negated()
        val secondsPart = if (seconds < 0L) seconds + 1L else seconds
        val nanoPart = if (seconds < 0L) nano.toLong() - javaTimeNanosPerSecond else nano.toLong()
        val lowProduct = nanoPart * (multiplicand % javaTimeNanosPerSecond)
        val carriedSeconds = java.lang.Math.addExact(
            nanoPart * (multiplicand / javaTimeNanosPerSecond),
            lowProduct / javaTimeNanosPerSecond
        )
        return ofSeconds(
            java.lang.Math.addExact(java.lang.Math.multiplyExact(secondsPart, multiplicand), carriedSeconds),
            lowProduct % javaTimeNanosPerSecond
        )
    }

    public fun negated(): Duration {
        if (nano == 0) {
            if (seconds == Long.MIN_VALUE) {
                throw ArithmeticException("Exceeds capacity of Duration: 9223372036854775808000000000")
            }
            return ofSeconds(-seconds)
        }
        return ofSeconds(-1L - seconds, javaTimeNanosPerSecond - nano.toLong())
    }

    public fun toDays(): Long = seconds / javaTimeSecondsPerDay

    public fun toHours(): Long = seconds / 3_600L

    public fun toMinutes(): Long = seconds / 60L

    public fun toMillis(): Long {
        val adjustedSeconds = if (seconds < 0L) seconds + 1L else seconds
        val adjustedNanos = if (seconds < 0L) nano.toLong() - javaTimeNanosPerSecond else nano.toLong()
        return java.lang.Math.addExact(
            java.lang.Math.multiplyExact(adjustedSeconds, 1_000L),
            adjustedNanos / 1_000_000L
        )
    }

    public fun toNanos(): Long {
        val adjustedSeconds = if (seconds < 0L) seconds + 1L else seconds
        val adjustedNanos = if (seconds < 0L) nano.toLong() - javaTimeNanosPerSecond else nano.toLong()
        return java.lang.Math.addExact(
            java.lang.Math.multiplyExact(adjustedSeconds, javaTimeNanosPerSecond),
            adjustedNanos
        )
    }

    public fun toSeconds(): Long = seconds

    override fun compareTo(other: Duration): Int {
        if (seconds != other.seconds) return seconds.compareTo(other.seconds)
        return nano.compareTo(other.nano)
    }

    override fun equals(other: Any?): Boolean = other is Duration && seconds == other.seconds && nano == other.nano

    override fun hashCode(): Int = seconds.hashCode() xor nano.hashCode()

    override fun toString(): String {
        val negative = seconds < 0L
        val nonPositiveSeconds: Long
        val absoluteNano: Int
        if (negative && nano > 0) {
            nonPositiveSeconds = seconds + 1L
            absoluteNano = 1_000_000_000 - nano
        } else {
            nonPositiveSeconds = if (negative) seconds else -seconds
            absoluteNano = nano
        }
        val hours = -(nonPositiveSeconds / 3_600L)
        val minutes = -(nonPositiveSeconds % 3_600L / 60L)
        val secondPart = -(nonPositiveSeconds % 60L)
        val sign = if (negative) "-" else ""
        val builder = StringBuilder("PT")
        if (hours != 0L) builder.append(sign).append(hours).append('H')
        if (minutes != 0L) builder.append(sign).append(minutes).append('M')
        if (secondPart != 0L || absoluteNano != 0 || (hours == 0L && minutes == 0L)) {
            builder.append(sign).append(secondPart)
            if (absoluteNano != 0) {
                val fraction = (absoluteNano + 1_000_000_000).toString().substring(1)
                var end = fraction.length
                while (end > 0 && fraction[end - 1] == '0') end -= 1
                builder.append('.').append(fraction.substring(0, end))
            }
            builder.append('S')
        }
        return builder.toString()
    }

    public companion object {
        public val ZERO: Duration = Duration(0L, 0)

        public fun ofDays(days: Long): Duration = ofSeconds(java.lang.Math.multiplyExact(days, javaTimeSecondsPerDay))

        public fun ofHours(hours: Long): Duration = ofSeconds(java.lang.Math.multiplyExact(hours, 3_600L))

        public fun ofMinutes(minutes: Long): Duration = ofSeconds(java.lang.Math.multiplyExact(minutes, 60L))

        public fun ofSeconds(seconds: Long): Duration = if (seconds == 0L) ZERO else Duration(seconds, 0)

        public fun ofSeconds(seconds: Long, nanoAdjustment: Long): Duration {
            val normalizedSeconds = java.lang.Math.addExact(seconds, javaTimeFloorDiv(nanoAdjustment, javaTimeNanosPerSecond))
            val normalizedNano = javaTimeFloorMod(nanoAdjustment, javaTimeNanosPerSecond).toInt()
            return if (normalizedSeconds == 0L && normalizedNano == 0) ZERO else Duration(normalizedSeconds, normalizedNano)
        }

        public fun ofMillis(milliseconds: Long): Duration {
            val seconds = milliseconds / 1_000L
            val remainder = milliseconds % 1_000L
            return ofSeconds(seconds, remainder * 1_000_000L)
        }

        public fun ofNanos(nanoseconds: Long): Duration =
            ofSeconds(javaTimeFloorDiv(nanoseconds, javaTimeNanosPerSecond), javaTimeFloorMod(nanoseconds, javaTimeNanosPerSecond))

        public fun between(startInclusive: Instant, endExclusive: Instant): Duration =
            ofSeconds(
                endExclusive.epochSecond - startInclusive.epochSecond,
                endExclusive.nano.toLong() - startInclusive.nano
            )

        public fun between(startInclusive: LocalDateTime, endExclusive: LocalDateTime): Duration {
            val days = endExclusive.date.toEpochDay() - startInclusive.date.toEpochDay()
            val seconds = days * javaTimeSecondsPerDay +
                endExclusive.time.secondOfDay - startInclusive.time.secondOfDay
            return ofSeconds(seconds, endExclusive.nano.toLong() - startInclusive.nano)
        }

        public fun between(startInclusive: LocalTime, endExclusive: LocalTime): Duration =
            ofSeconds(
                endExclusive.secondOfDay.toLong() - startInclusive.secondOfDay,
                endExclusive.nano.toLong() - startInclusive.nano
            )
    }
}
