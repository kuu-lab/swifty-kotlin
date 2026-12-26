package kotlin

// Division and remainder retain their checked zero-divisor behavior.
// Compute the floor adjustment only when the division has a nonzero remainder.

public inline fun Byte.floorDiv(other: Byte): Int = this.toLong().floorDiv(other = other.toLong()).toInt()
public inline fun Byte.floorDiv(other: Short): Int = this.toLong().floorDiv(other = other.toLong()).toInt()
public inline fun Byte.floorDiv(other: Int): Int = this.toLong().floorDiv(other = other.toLong()).toInt()
public inline fun Byte.floorDiv(other: Long): Long = this.toLong().floorDiv(other = other)

public inline fun Byte.mod(other: Byte): Byte = this.toLong().mod(other = other.toLong()).toByte()
public inline fun Byte.mod(other: Short): Short = this.toLong().mod(other = other.toLong()).toShort()
public inline fun Byte.mod(other: Int): Int = this.toLong().mod(other = other.toLong()).toInt()
public inline fun Byte.mod(other: Long): Long = this.toLong().mod(other = other)

public inline fun Short.floorDiv(other: Byte): Int = this.toLong().floorDiv(other = other.toLong()).toInt()
public inline fun Short.floorDiv(other: Short): Int = this.toLong().floorDiv(other = other.toLong()).toInt()
public inline fun Short.floorDiv(other: Int): Int = this.toLong().floorDiv(other = other.toLong()).toInt()
public inline fun Short.floorDiv(other: Long): Long = this.toLong().floorDiv(other = other)

public inline fun Short.mod(other: Byte): Byte = this.toLong().mod(other = other.toLong()).toByte()
public inline fun Short.mod(other: Short): Short = this.toLong().mod(other = other.toLong()).toShort()
public inline fun Short.mod(other: Int): Int = this.toLong().mod(other = other.toLong()).toInt()
public inline fun Short.mod(other: Long): Long = this.toLong().mod(other = other)

public inline fun Int.floorDiv(other: Byte): Int = this.toLong().floorDiv(other = other.toLong()).toInt()
public inline fun Int.floorDiv(other: Short): Int = this.toLong().floorDiv(other = other.toLong()).toInt()
public inline fun Int.floorDiv(other: Int): Int = this.toLong().floorDiv(other = other.toLong()).toInt()
public inline fun Int.floorDiv(other: Long): Long = this.toLong().floorDiv(other = other)

public inline fun Int.mod(other: Byte): Byte = this.toLong().mod(other = other.toLong()).toByte()
public inline fun Int.mod(other: Short): Short = this.toLong().mod(other = other.toLong()).toShort()
public inline fun Int.mod(other: Int): Int = this.toLong().mod(other = other.toLong()).toInt()
public inline fun Int.mod(other: Long): Long = this.toLong().mod(other = other)

public inline fun Long.floorDiv(other: Byte): Long = this.floorDiv(other = other.toLong())
public inline fun Long.floorDiv(other: Short): Long = this.floorDiv(other = other.toLong())
public inline fun Long.floorDiv(other: Int): Long = this.floorDiv(other = other.toLong())
public inline fun Long.floorDiv(other: Long): Long {
    val quotient = this / other
    return if ((this xor other) < 0L && quotient * other != this) quotient - 1L else quotient
}

public inline fun Long.mod(other: Byte): Byte = this.mod(other = other.toLong()).toByte()
public inline fun Long.mod(other: Short): Short = this.mod(other = other.toLong()).toShort()
public inline fun Long.mod(other: Int): Int = this.mod(other = other.toLong()).toInt()
public inline fun Long.mod(other: Long): Long {
    val remainder = this % other
    return if (remainder != 0L && (remainder xor other) < 0L) remainder + other else remainder
}
