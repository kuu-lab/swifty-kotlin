package kotlin.ranges
fun Byte.coerceAtLeast(minimumValue: Byte): Byte = if (this < minimumValue) minimumValue else this
fun Byte.coerceAtMost(maximumValue: Byte): Byte = if (this > maximumValue) maximumValue else this
fun Short.coerceAtLeast(minimumValue: Short): Short = if (this < minimumValue) minimumValue else this
fun Short.coerceAtMost(maximumValue: Short): Short = if (this > maximumValue) maximumValue else this
fun Int.coerceAtLeast(minimumValue: Int): Int = if (this < minimumValue) minimumValue else this
fun Int.coerceAtMost(maximumValue: Int): Int = if (this > maximumValue) maximumValue else this
fun Long.coerceAtLeast(minimumValue: Long): Long = if (this < minimumValue) minimumValue else this
fun Long.coerceAtMost(maximumValue: Long): Long = if (this > maximumValue) maximumValue else this
fun Float.coerceAtLeast(minimumValue: Float): Float = if (this < minimumValue) minimumValue else this
fun Float.coerceAtMost(maximumValue: Float): Float = if (this > maximumValue) maximumValue else this
fun Double.coerceAtLeast(minimumValue: Double): Double = if (this < minimumValue) minimumValue else this
fun Double.coerceAtMost(maximumValue: Double): Double = if (this > maximumValue) maximumValue else this

public fun <T : Comparable<T>> T.coerceAtLeast(minimumValue: T): T = if (this < minimumValue) minimumValue else this

public fun <T : Comparable<T>> T.coerceIn(minimumValue: T?, maximumValue: T?): T {
    if (minimumValue != null && maximumValue != null && minimumValue > maximumValue) {
        throw IllegalArgumentException("Cannot coerce value to an empty range: maximum $maximumValue is less than minimum $minimumValue.")
    }
    if (minimumValue != null && this < minimumValue) return minimumValue
    if (maximumValue != null && this > maximumValue) return maximumValue
    return this
}

public fun Int.coerceIn(minimumValue: Int, maximumValue: Int): Int {
    if (minimumValue > maximumValue) throw IllegalArgumentException("Cannot coerce value to an empty range: maximum $maximumValue is less than minimum $minimumValue.")
    if (this < minimumValue) return minimumValue
    if (this > maximumValue) return maximumValue
    return this
}

public fun Int.coerceIn(range: ClosedRange<Int>): Int {
    if (range.isEmpty()) throw IllegalArgumentException("Cannot coerce value to an empty range: $range.")
    return coerceIn(range.start, range.endInclusive)
}

public fun Long.coerceIn(minimumValue: Long, maximumValue: Long): Long {
    if (minimumValue > maximumValue) throw IllegalArgumentException("Cannot coerce value to an empty range: maximum $maximumValue is less than minimum $minimumValue.")
    if (this < minimumValue) return minimumValue
    if (this > maximumValue) return maximumValue
    return this
}

public fun Float.coerceIn(minimumValue: Float, maximumValue: Float): Float {
    if (minimumValue > maximumValue) throw IllegalArgumentException("Cannot coerce value to an empty range: maximum $maximumValue is less than minimum $minimumValue.")
    if (this < minimumValue) return minimumValue
    if (this > maximumValue) return maximumValue
    return this
}

public fun Double.coerceIn(minimumValue: Double, maximumValue: Double): Double {
    if (minimumValue > maximumValue) throw IllegalArgumentException("Cannot coerce value to an empty range: maximum $maximumValue is less than minimum $minimumValue.")
    if (this < minimumValue) return minimumValue
    if (this > maximumValue) return maximumValue
    return this
}

public infix fun Int.downTo(to: Int): IntProgression = IntProgression(this, to, -1)

public infix fun Int.until(to: Int): IntRange =
    if (to == Int.MIN_VALUE) IntRange(1, 0) else IntRange(this, to - 1)

// Primitive half-open range overloads also provide the physical JVM targets
// used by external Kotlin compilers when lowering rangeUntil.

public infix fun Byte.until(to: Byte): IntRange =
    IntRange(this.toInt(), to.toInt() - 1)

public infix fun Byte.until(to: Short): IntRange =
    IntRange(this.toInt(), to.toInt() - 1)

public infix fun Byte.until(to: Int): IntRange =
    if (to == Int.MIN_VALUE) IntRange(1, 0) else IntRange(this.toInt(), to - 1)

public infix fun Byte.until(to: Long): LongRange =
    if (to == Long.MIN_VALUE) LongRange(1L, 0L) else LongRange(this.toLong(), to - 1L)

public infix fun Short.until(to: Byte): IntRange =
    IntRange(this.toInt(), to.toInt() - 1)

public infix fun Short.until(to: Short): IntRange =
    IntRange(this.toInt(), to.toInt() - 1)

public infix fun Short.until(to: Int): IntRange =
    if (to == Int.MIN_VALUE) IntRange(1, 0) else IntRange(this.toInt(), to - 1)

public infix fun Short.until(to: Long): LongRange =
    if (to == Long.MIN_VALUE) LongRange(1L, 0L) else LongRange(this.toLong(), to - 1L)

public infix fun Int.until(to: Byte): IntRange =
    IntRange(this, to.toInt() - 1)

public infix fun Int.until(to: Short): IntRange =
    IntRange(this, to.toInt() - 1)

public infix fun Int.until(to: Long): LongRange =
    if (to == Long.MIN_VALUE) LongRange(1L, 0L) else LongRange(this.toLong(), to - 1L)

public infix fun Long.until(to: Byte): LongRange =
    LongRange(this, to.toLong() - 1L)

public infix fun Long.until(to: Short): LongRange =
    LongRange(this, to.toLong() - 1L)

public infix fun Long.until(to: Int): LongRange =
    LongRange(this, to.toLong() - 1L)

public infix fun Long.until(to: Long): LongRange =
    if (to == Long.MIN_VALUE) LongRange(1L, 0L) else LongRange(this, to - 1L)

public infix fun Char.until(to: Char): CharRange =
    if (to == '\u0000') CharRange('\u0001', '\u0000') else CharRange(this, (to.code - 1).toChar())

public inline fun IntRange.all(predicate: (Int) -> Boolean): Boolean {
    for (element in this) if (!predicate(element)) return false
    return true
}

public interface ClosedFloatingPointRange<T : Comparable<T>> : ClosedRange<T> {
    public fun lessThanOrEquals(a: T, b: T): Boolean
    public override operator fun contains(value: T): Boolean
    public override fun isEmpty(): Boolean
}

public fun <T : Comparable<T>> T.coerceIn(range: ClosedFloatingPointRange<T>): T {
    if (range.isEmpty()) throw IllegalArgumentException("Cannot coerce value to an empty range: $range.")
    if (range.lessThanOrEquals(this, range.start) && !range.lessThanOrEquals(range.start, this)) return range.start
    if (range.lessThanOrEquals(range.endInclusive, this) && !range.lessThanOrEquals(this, range.endInclusive)) return range.endInclusive
    return this
}

public class ClosedDoubleRange(
    public override val start: Double,
    public override val endInclusive: Double
) : ClosedFloatingPointRange<Double> {
    public override fun lessThanOrEquals(a: Double, b: Double): Boolean = a <= b
    public override operator fun contains(value: Double): Boolean = value >= start && value <= endInclusive
    public override fun isEmpty(): Boolean = !(start <= endInclusive)
    override fun toString(): String = "$start..$endInclusive"
    override fun equals(other: Any?): Boolean = other is ClosedDoubleRange && (isEmpty() && other.isEmpty() || start == other.start && endInclusive == other.endInclusive)
    override fun hashCode(): Int = if (isEmpty()) -1 else 31 * start.hashCode() + endInclusive.hashCode()
}

public class ClosedFloatRange(
    public override val start: Float,
    public override val endInclusive: Float
) : ClosedFloatingPointRange<Float> {
    public override fun lessThanOrEquals(a: Float, b: Float): Boolean = a <= b
    public override operator fun contains(value: Float): Boolean = value >= start && value <= endInclusive
    public override fun isEmpty(): Boolean = !(start <= endInclusive)
    override fun toString(): String = "$start..$endInclusive"
    override fun equals(other: Any?): Boolean = other is ClosedFloatRange && (isEmpty() && other.isEmpty() || start == other.start && endInclusive == other.endInclusive)
    override fun hashCode(): Int = if (isEmpty()) -1 else 31 * start.hashCode() + endInclusive.hashCode()
}

private open class ComparableRange<T : Comparable<T>>(
    override val start: T,
    override val endInclusive: T
) : ClosedRange<T> {
    override operator fun contains(value: T): Boolean = value >= start && value <= endInclusive
    override fun isEmpty(): Boolean = start > endInclusive

    @Suppress("UNCHECKED_CAST")
    override fun equals(other: Any?): Boolean {
        if (other !is ComparableRange<*>) return false
        val o = other as ComparableRange<T>
        return isEmpty() && o.isEmpty() ||
                start == o.start && endInclusive == o.endInclusive
    }

    // Generic T member resolution does not see Any.hashCode through the Comparable bound on JVM.
    override fun hashCode(): Int = if (isEmpty()) -1 else 31 * (start as Any).hashCode() + (endInclusive as Any).hashCode()
    override fun toString(): String = "$start..$endInclusive"
}

public operator fun <T : Comparable<T>> T.rangeTo(that: T): ClosedRange<T> = ComparableRange(this, that)

public operator fun Double.rangeTo(that: Double): ClosedFloatingPointRange<Double> = ClosedDoubleRange(this, that)
public operator fun Float.rangeTo(that: Float): ClosedFloatingPointRange<Float> = ClosedFloatRange(this, that)

public infix fun IntProgression.step(step: Int): IntProgression {
    if (step <= 0) throw IllegalArgumentException("Step must be positive, was: $step.")
    return IntProgression.fromClosedRange(first, last, if (this.step > 0) step else -step)
}

public infix fun LongProgression.step(step: Long): LongProgression {
    if (step <= 0L) throw IllegalArgumentException("Step must be positive, was: $step.")
    return LongProgression.fromClosedRange(first, last, if (this.step > 0L) step else -step)
}

public infix fun CharProgression.step(step: Int): CharProgression {
    if (step <= 0) throw IllegalArgumentException("Step must be positive, was: $step.")
    return CharProgression.fromClosedRange(first, last, if (this.step > 0) step else -step)
}

// Mirrors the common containsInt: widened Long arithmetic keeps `value - first`
// from wrapping when the endpoints sit near Int.MIN_VALUE / Int.MAX_VALUE.
public operator fun IntProgression.contains(value: Int): Boolean {
    if (step > 0) {
        if (value < first || value > last) return false
    } else if (step < 0) {
        if (value > first || value < last) return false
    } else {
        return false
    }
    return (value.toLong() - first.toLong()) % step.toLong() == 0L
}

public fun IntProgression.reversed(): IntProgression =
    IntProgression.fromClosedRange(last, first, -step)

public fun LongProgression.reversed(): LongProgression =
    LongProgression.fromClosedRange(last, first, -step)

public fun CharProgression.reversed(): CharProgression =
    CharProgression.fromClosedRange(last, first, -step)
