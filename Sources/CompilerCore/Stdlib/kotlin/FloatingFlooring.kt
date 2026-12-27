package kotlin

public inline fun Float.mod(other: Float): Float {
    val remainder = this % other
    return if ((remainder < 0.0f && other > 0.0f) || (remainder > 0.0f && other < 0.0f)) {
        remainder + other
    } else remainder
}

public inline fun Double.mod(other: Double): Double {
    val remainder = this % other
    return if ((remainder < 0.0 && other > 0.0) || (remainder > 0.0 && other < 0.0)) {
        remainder + other
    } else remainder
}

public inline fun Float.mod(other: Double): Double = this.toDouble().mod(other)
public inline fun Double.mod(other: Float): Double = this.mod(other.toDouble())
