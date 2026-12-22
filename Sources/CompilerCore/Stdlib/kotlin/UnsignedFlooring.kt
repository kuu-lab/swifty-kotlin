package kotlin

// Unsigned floor division has the same quotient as ordinary unsigned division.
// Unlike rem, mod returns the divisor's width. Both preserve the checked zero-divisor behavior.

public inline fun UByte.floorDiv(other: UByte): UInt = this / other
public inline fun UByte.floorDiv(other: UShort): UInt = this / other
public inline fun UByte.floorDiv(other: UInt): UInt = this / other
public inline fun UByte.floorDiv(other: ULong): ULong = this / other

public inline fun UByte.mod(other: UByte): UByte = (this % other).toUByte()
public inline fun UByte.mod(other: UShort): UShort = (this % other).toUShort()
public inline fun UByte.mod(other: UInt): UInt = this % other
public inline fun UByte.mod(other: ULong): ULong = this % other

public inline fun UShort.floorDiv(other: UByte): UInt = this / other
public inline fun UShort.floorDiv(other: UShort): UInt = this / other
public inline fun UShort.floorDiv(other: UInt): UInt = this / other
public inline fun UShort.floorDiv(other: ULong): ULong = this / other

public inline fun UShort.mod(other: UByte): UByte = (this % other).toUByte()
public inline fun UShort.mod(other: UShort): UShort = (this % other).toUShort()
public inline fun UShort.mod(other: UInt): UInt = this % other
public inline fun UShort.mod(other: ULong): ULong = this % other

public inline fun UInt.floorDiv(other: UByte): UInt = this / other
public inline fun UInt.floorDiv(other: UShort): UInt = this / other
public inline fun UInt.floorDiv(other: UInt): UInt = this / other
public inline fun UInt.floorDiv(other: ULong): ULong = this / other

public inline fun UInt.mod(other: UByte): UByte = (this % other).toUByte()
public inline fun UInt.mod(other: UShort): UShort = (this % other).toUShort()
public inline fun UInt.mod(other: UInt): UInt = this % other
public inline fun UInt.mod(other: ULong): ULong = this % other

public inline fun ULong.floorDiv(other: UByte): ULong = this / other
public inline fun ULong.floorDiv(other: UShort): ULong = this / other
public inline fun ULong.floorDiv(other: UInt): ULong = this / other
public inline fun ULong.floorDiv(other: ULong): ULong = this / other

public inline fun ULong.mod(other: UByte): UByte = (this % other).toUByte()
public inline fun ULong.mod(other: UShort): UShort = (this % other).toUShort()
public inline fun ULong.mod(other: UInt): UInt = (this % other).toUInt()
public inline fun ULong.mod(other: ULong): ULong = this % other
