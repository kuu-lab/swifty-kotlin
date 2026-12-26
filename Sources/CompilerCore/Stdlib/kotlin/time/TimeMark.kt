package kotlin.time

// Reading arithmetic saturates at Long.MIN_VALUE/Long.MAX_VALUE, matching the previous
// native implementation so that shifting a mark by Duration.INFINITE stays well defined.

import kotlin.internal.KsSymbolName

public interface TimeMark {
    public fun elapsedNow(): Duration

    public fun hasPassedNow(): Boolean = !elapsedNow().isNegative()

    public fun hasNotPassedNow(): Boolean = elapsedNow().isNegative()

    public operator fun plus(duration: Duration): TimeMark = AdjustedTimeMark(this, duration)

    public operator fun minus(duration: Duration): TimeMark = plus(-duration)
}

private class AdjustedTimeMark(private val mark: TimeMark, private val adjustment: Duration) : TimeMark {
    override fun elapsedNow(): Duration = timeMarkDurationMinus(this.mark.elapsedNow(), this.adjustment)

    override fun plus(duration: Duration): TimeMark =
        AdjustedTimeMark(this.mark, timeMarkDurationPlus(this.adjustment, duration))
}

// Duration +/- must be evaluated at package scope: inside AdjustedTimeMark the
// member names `plus`/`minus` shadow the kotlin.time extension operators during
// operator resolution.
private fun timeMarkDurationPlus(lhs: Duration, rhs: Duration): Duration = lhs + rhs

private fun timeMarkDurationMinus(lhs: Duration, rhs: Duration): Duration = lhs - rhs

@KsSymbolName("__kk_time_mark_now_reading_nanos")
private external fun __kk_time_mark_now_reading_nanos(): Long

internal fun timeMarkNegateNanos(value: Long): Long =
    if (value == Long.MIN_VALUE) Long.MAX_VALUE else -value

internal fun timeMarkElapsedNanos(readingNanos: Long): Long =
    saturatingAdd(__kk_time_mark_now_reading_nanos(), timeMarkNegateNanos(readingNanos))
