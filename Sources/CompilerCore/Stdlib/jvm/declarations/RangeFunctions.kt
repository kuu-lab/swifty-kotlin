package kotlin.ranges

public interface ClosedRange<T : Comparable<T>> {
    public val start: T
    public val endInclusive: T
    public operator fun contains(value: T): Boolean = value >= start && value <= endInclusive
    public fun isEmpty(): Boolean = start > endInclusive
}

public interface ClosedFloatingPointRange<T : Comparable<T>> : ClosedRange<T> {
    public fun lessThanOrEquals(a: T, b: T): Boolean
    public override operator fun contains(value: T): Boolean
    public override fun isEmpty(): Boolean
}

public interface OpenEndRange<T : Comparable<T>> {
    public val start: T
    public val endExclusive: T
    public operator fun contains(value: T): Boolean = value >= start && value < endExclusive
    public fun isEmpty(): Boolean = start >= endExclusive
}

external fun Byte.coerceAtLeast(minimumValue: Byte): Byte
external fun Byte.coerceAtMost(maximumValue: Byte): Byte
external fun Short.coerceAtLeast(minimumValue: Short): Short
external fun Short.coerceAtMost(maximumValue: Short): Short
external fun Int.coerceAtLeast(minimumValue: Int): Int
external fun Int.coerceAtMost(maximumValue: Int): Int
external fun Long.coerceAtLeast(minimumValue: Long): Long
external fun Long.coerceAtMost(maximumValue: Long): Long
external fun Float.coerceAtLeast(minimumValue: Float): Float
external fun Float.coerceAtMost(maximumValue: Float): Float
external fun Double.coerceAtLeast(minimumValue: Double): Double
external fun Double.coerceAtMost(maximumValue: Double): Double
external fun <T : Comparable<T>> T.coerceAtLeast(minimumValue: T): T

external fun Int.coerceIn(minimumValue: Int, maximumValue: Int): Int
external fun Int.coerceIn(range: ClosedRange<Int>): Int
external fun Long.coerceIn(minimumValue: Long, maximumValue: Long): Long
external fun Float.coerceIn(minimumValue: Float, maximumValue: Float): Float
external fun Double.coerceIn(minimumValue: Double, maximumValue: Double): Double
external fun <T : Comparable<T>> T.coerceIn(minimumValue: T?, maximumValue: T?): T
external fun <T : Comparable<T>> T.coerceIn(range: ClosedFloatingPointRange<T>): T

external operator fun <T : Comparable<T>> T.rangeTo(that: T): ClosedRange<T>

public infix fun Int.until(to: Int): IntRange =
    if (to == Int.MIN_VALUE) IntRange(1, 0) else IntRange(this, to - 1)

external infix fun Byte.until(to: Byte): IntRange
external infix fun Byte.until(to: Short): IntRange
external infix fun Byte.until(to: Int): IntRange
external infix fun Byte.until(to: Long): LongRange
external infix fun Short.until(to: Byte): IntRange
external infix fun Short.until(to: Short): IntRange
external infix fun Short.until(to: Int): IntRange
external infix fun Short.until(to: Long): LongRange
external infix fun Int.until(to: Byte): IntRange
external infix fun Int.until(to: Short): IntRange
external infix fun Int.until(to: Long): LongRange
external infix fun Long.until(to: Byte): LongRange
external infix fun Long.until(to: Short): LongRange
external infix fun Long.until(to: Int): LongRange
external infix fun Long.until(to: Long): LongRange
external infix fun Char.until(to: Char): CharRange
