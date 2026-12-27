package kotlin.time

// The implementation follows Kotlin 2.3.10's TimeSources.kt.

private fun timeSourceDurationPlus(lhs: Duration, rhs: Duration): Duration =
    lhs + rhs

private fun timeSourceDurationMinus(lhs: Duration, rhs: Duration): Duration =
    lhs - rhs

private fun timeSourceTruncateTo(duration: Duration, unit: DurationUnit): Duration =
    duration.toLong(unit).toDuration(unit)

private fun timeSourceSaturatingSubtract(lhs: Long, rhs: Long): Long {
    if (rhs == Long.MIN_VALUE) {
        return if (lhs >= 0L) Long.MAX_VALUE else saturatingAdd(lhs, Long.MAX_VALUE) + 1L
    }
    return saturatingAdd(lhs, -rhs)
}

private fun timeSourceUnitDifference(lhs: Long, rhs: Long, unit: DurationUnit): Duration =
    timeSourceSaturatingSubtract(lhs, rhs).toDuration(unit)

private fun timeSourceUnitAdd(lhs: Long, duration: Duration, unit: DurationUnit): Long =
    saturatingAdd(lhs, duration.toLong(unit))

private fun timeSourceUnitShortName(unit: DurationUnit): String = when (unit) {
    DurationUnit.NANOSECONDS -> "ns"
    DurationUnit.MICROSECONDS -> "us"
    DurationUnit.MILLISECONDS -> "ms"
    DurationUnit.SECONDS -> "s"
    DurationUnit.MINUTES -> "min"
    DurationUnit.HOURS -> "h"
    DurationUnit.DAYS -> "d"
}

public abstract class AbstractLongTimeSource(
    sourceUnit: DurationUnit
) : TimeSource.WithComparableMarks {
    protected val unit: DurationUnit = sourceUnit

    protected open abstract fun read(): Long

    internal var zeroInitialized: Boolean = false
    internal var zero: Duration = Duration.ZERO

    internal fun adjustedRead(): Long {
        val current = read()
        if (!zeroInitialized) {
            zero = current.toDuration(unit)
            zeroInitialized = true
        }
        return timeSourceSaturatingSubtract(current, zero.toLong(unit))
    }

    internal fun timeSourceUnit(): DurationUnit = unit

    public open override fun markNow(): ComparableTimeMark = AbstractLongTimeMark(adjustedRead(), this, Duration.ZERO)
}

public abstract class AbstractDoubleTimeSource(
    sourceUnit: DurationUnit
) : TimeSource.WithComparableMarks {
    protected val unit: DurationUnit = sourceUnit

    protected open abstract fun read(): Double

    internal fun currentReading(): Double = read()

    internal fun timeSourceUnit(): DurationUnit = unit

    public open override fun markNow(): ComparableTimeMark = AbstractDoubleTimeMark(currentReading(), this, Duration.ZERO)
}

internal class AbstractLongTimeMark(
    startedAt: Long,
    timeSource: AbstractLongTimeSource,
    offset: Duration
) : ComparableTimeMark {
    public val startedAtValue: Long = startedAt
    private val timeSourceValue: AbstractLongTimeSource = timeSource
    public val offsetValue: Duration = offset

    override fun elapsedNow(): Duration =
        timeSourceDurationMinus(
            timeSourceUnitDifference(
                this.timeSourceValue.adjustedRead(),
                this.startedAtValue,
                this.timeSourceValue.timeSourceUnit()
            ),
            this.offsetValue
        )

    override fun plus(duration: Duration): ComparableTimeMark {
        if (duration.isInfinite()) {
            return AbstractLongTimeMark(
                timeSourceUnitAdd(this.startedAtValue, duration, this.timeSourceValue.timeSourceUnit()),
                this.timeSourceValue,
                Duration.ZERO
            )
        }

        val durationInUnit = timeSourceTruncateTo(duration, this.timeSourceValue.timeSourceUnit())
        val rest = timeSourceDurationPlus(
            timeSourceDurationMinus(duration, durationInUnit),
            this.offsetValue
        )
        var sum = timeSourceUnitAdd(this.startedAtValue, durationInUnit, this.timeSourceValue.timeSourceUnit())
        val restInUnit = timeSourceTruncateTo(rest, this.timeSourceValue.timeSourceUnit())
        sum = timeSourceUnitAdd(sum, restInUnit, this.timeSourceValue.timeSourceUnit())
        var restUnderUnit = timeSourceDurationMinus(rest, restInUnit)
        val restUnderUnitNs = restUnderUnit.inWholeNanoseconds
        val oppositeSigns = (sum > 0L && restUnderUnitNs < 0L) ||
            (sum < 0L && restUnderUnitNs > 0L)
        if (sum != 0L && restUnderUnitNs != 0L && oppositeSigns) {
            val correction = if (restUnderUnitNs < 0L) {
                (-1L).toDuration(this.timeSourceValue.timeSourceUnit())
            } else {
                1L.toDuration(this.timeSourceValue.timeSourceUnit())
            }
            sum = timeSourceUnitAdd(sum, correction, this.timeSourceValue.timeSourceUnit())
            restUnderUnit = timeSourceDurationMinus(restUnderUnit, correction)
        }
        val newOffset = if (sum == Long.MIN_VALUE || sum == Long.MAX_VALUE) {
            Duration.ZERO
        } else {
            restUnderUnit
        }
        return AbstractLongTimeMark(sum, this.timeSourceValue, newOffset)
    }

    override fun minus(other: ComparableTimeMark): Duration {
        if (other !is AbstractLongTimeMark || this.timeSourceValue !== other.timeSourceValue) {
            throw IllegalArgumentException(
                "Subtracting or comparing time marks from different time sources is not possible: $this and $other"
            )
        }
        val otherMark = other as AbstractLongTimeMark
        return timeSourceDurationPlus(
            timeSourceUnitDifference(
                this.startedAtValue,
                otherMark.startedAtValue,
                this.timeSourceValue.timeSourceUnit()
            ),
            timeSourceDurationMinus(this.offsetValue, otherMark.offsetValue)
        )
    }

    override fun equals(other: Any?): Boolean =
        other is AbstractLongTimeMark && this.timeSourceValue === other.timeSourceValue &&
            this.minus(other) == Duration.ZERO

    override fun hashCode(): Int = this.offsetValue.hashCode() * 37 + this.startedAtValue.hashCode()

    override fun toString(): String =
        "LongTimeMark(${this.startedAtValue}${timeSourceUnitShortName(this.timeSourceValue.timeSourceUnit())} + ${this.offsetValue}, ${this.timeSourceValue})"
}

internal class AbstractDoubleTimeMark(
    startedAt: Double,
    timeSource: AbstractDoubleTimeSource,
    offset: Duration
) : ComparableTimeMark {
    public val startedAtValue: Double = startedAt
    private val timeSourceValue: AbstractDoubleTimeSource = timeSource
    public val offsetValue: Duration = offset

    override fun elapsedNow(): Duration =
        timeSourceDurationMinus(
            (this.timeSourceValue.currentReading() - this.startedAtValue).toDuration(this.timeSourceValue.timeSourceUnit()),
            this.offsetValue
        )

    override fun plus(duration: Duration): ComparableTimeMark =
        AbstractDoubleTimeMark(this.startedAtValue, this.timeSourceValue, timeSourceDurationPlus(this.offsetValue, duration))

    override fun minus(other: ComparableTimeMark): Duration {
        if (other !is AbstractDoubleTimeMark || this.timeSourceValue !== other.timeSourceValue) {
            throw IllegalArgumentException(
                "Subtracting or comparing time marks from different time sources is not possible: $this and $other"
            )
        }
        val otherMark = other as AbstractDoubleTimeMark
        return timeSourceDurationPlus(
            (this.startedAtValue - otherMark.startedAtValue).toDuration(this.timeSourceValue.timeSourceUnit()),
            timeSourceDurationMinus(this.offsetValue, otherMark.offsetValue)
        )
    }

    override fun equals(other: Any?): Boolean =
        other is AbstractDoubleTimeMark && this.timeSourceValue === other.timeSourceValue &&
            this.minus(other) == Duration.ZERO

    override fun hashCode(): Int = timeSourceDurationPlus(
        this.startedAtValue.toDuration(this.timeSourceValue.timeSourceUnit()),
        this.offsetValue
    ).hashCode()

    override fun toString(): String =
        "DoubleTimeMark(${this.startedAtValue}${timeSourceUnitShortName(this.timeSourceValue.timeSourceUnit())} + ${this.offsetValue}, ${this.timeSourceValue})"
}

public class TestTimeSource : AbstractLongTimeSource(DurationUnit.NANOSECONDS) {
    internal var reading: Duration = Duration.ZERO

    init {
        markNow()
    }

    override fun read(): Long = reading.inWholeNanoseconds

    public operator fun plusAssign(duration: Duration) {
        if (duration.isInfinite()) {
            overflow(duration)
        }
        val delta = duration.toLong(unit)
        val current = reading.inWholeNanoseconds
        if ((delta > 0L && current > Long.MAX_VALUE - delta) ||
            (delta < 0L && current < Long.MIN_VALUE - delta)
        ) {
            overflow(duration)
        }
        reading = (current + delta).toDuration(unit)
    }

    private fun overflow(duration: Duration): Nothing =
        throw IllegalStateException(
            "TestTimeSource will overflow if its reading ${read()}${timeSourceUnitShortName(unit)} is advanced by $duration."
        )
}
