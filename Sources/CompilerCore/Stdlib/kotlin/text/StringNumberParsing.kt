package kotlin.text

import kotlin.internal.KsSymbolName
import java.math.BigDecimal

@KsSymbolName("__kk_string_toFloat")
private external fun __kk_string_toFloat(str: String): Float

@KsSymbolName("__kk_string_toFloatOrNull")
private external fun __kk_string_toFloatOrNull(str: String): Float?

@KsSymbolName("__kk_string_toDouble")
private external fun __kk_string_toDouble(str: String): Double

@KsSymbolName("__kk_string_toDoubleOrNull")
private external fun __kk_string_toDoubleOrNull(str: String): Double?

@KsSymbolName("__kk_string_toBigDecimal")
private external fun __kk_string_toBigDecimal(str: String): BigDecimal

@KsSymbolName("__kk_string_toBigDecimalOrNull")
private external fun __kk_string_toBigDecimalOrNull(str: String): BigDecimal?

public fun String.toFloat(): Float {
    return __kk_string_toFloat(this)
}

public fun String.toFloatOrNull(): Float? {
    return __kk_string_toFloatOrNull(this)
}

public fun String.toDouble(): Double {
    return __kk_string_toDouble(this)
}

public fun String.toDoubleOrNull(): Double? {
    return __kk_string_toDoubleOrNull(this)
}

public fun String.toBigDecimal(): BigDecimal {
    return __kk_string_toBigDecimal(this)
}

public fun String.toBigDecimalOrNull(): BigDecimal? {
    return __kk_string_toBigDecimalOrNull(this)
}

public fun String.toInt(): Int = toInt(10)

public fun String.toInt(radix: Int): Int {
    val parsed = parseSignedInt(this, checkRadix(radix))
    if (parsed != null) return parsed
    val inputMessage = "For input string: \"$this\""
    throw NumberFormatException(if (radix == 10) inputMessage else "$inputMessage under radix $radix")
}

public fun String.toIntOrNull(): Int? = toIntOrNull(10)

public fun String.toIntOrNull(radix: Int): Int? = parseSignedInt(this, checkRadix(radix))

// CharSequence boxes a native flat String once; indexing then uses its cached UTF-16 units.
private fun parseSignedInt(input: CharSequence, radix: Int): Int? {
    val length = input.length
    if (length == 0) return null

    val first = input[0]
    val negative = first == '-'
    var index = if (negative || first == '+') 1 else 0
    if (index == length) return null

    // The negative range can represent Int.MIN_VALUE as well as -Int.MAX_VALUE.
    val limit = if (negative) Int.MIN_VALUE else -Int.MAX_VALUE
    val multiplyLimit = limit / radix
    var result = 0
    while (index < length) {
        val digit = __charDigitValue(input[index].code)
        if (digit < 0 || digit >= radix || result < multiplyLimit) return null
        result *= radix
        if (result < limit + digit) return null
        result -= digit
        index++
    }
    return if (negative) result else -result
}

public fun String.toShort(): Short = toShort(10)

// java.lang.Short.parseShort(s, radix): unparsable input reports the Int
// parse failure, out-of-range values report "Value out of range".
public fun String.toShort(radix: Int): Short {
    val value = toInt(radix)
    if (value < -32768 || value > 32767) {
        throw NumberFormatException("Value out of range. Value:\"$this\" Radix:$radix")
    }
    return value.toShort()
}

public fun String.toShortOrNull(): Short? = toShortOrNull(10)

public fun String.toShortOrNull(radix: Int): Short? {
    val value = toIntOrNull(radix) ?: return null
    if (value < -32768 || value > 32767) return null
    return value.toShort()
}

public fun String.toByte(): Byte = toByte(10)

public fun String.toByte(radix: Int): Byte {
    val value = toInt(radix)
    if (value < -128 || value > 127) {
        throw NumberFormatException("Value out of range. Value:\"$this\" Radix:$radix")
    }
    return value.toByte()
}

public fun String.toByteOrNull(): Byte? = toByteOrNull(10)

public fun String.toByteOrNull(radix: Int): Byte? {
    val value = toIntOrNull(radix) ?: return null
    if (value < -128 || value > 127) return null
    return value.toByte()
}

public fun String.toUByte(): UByte {
    return toUByteOrNull() ?: throw NumberFormatException("Invalid number format: '$this'")
}

public fun String.toUByte(radix: Int): UByte {
    return toUByteOrNull(radix) ?: throw NumberFormatException("Invalid number format: '$this'")
}

public fun String.toUByteOrNull(): UByte? = toUByteOrNull(10)

public fun String.toUByteOrNull(radix: Int): UByte? {
    val value = toUIntOrNull(radix) ?: return null
    if (value > 255u) return null
    return value.toUByte()
}

public fun String.toUShort(): UShort {
    return toUShortOrNull() ?: throw NumberFormatException("Invalid number format: '$this'")
}

public fun String.toUShort(radix: Int): UShort {
    return toUShortOrNull(radix) ?: throw NumberFormatException("Invalid number format: '$this'")
}

public fun String.toUShortOrNull(): UShort? = toUShortOrNull(10)

public fun String.toUShortOrNull(radix: Int): UShort? {
    val value = toUIntOrNull(radix) ?: return null
    if (value > 65535u) return null
    return value.toUShort()
}

public fun String.toUInt(): UInt {
    return toUIntOrNull() ?: throw NumberFormatException("Invalid number format: '$this'")
}

public fun String.toUInt(radix: Int): UInt {
    return toUIntOrNull(radix) ?: throw NumberFormatException("Invalid number format: '$this'")
}

public fun String.toUIntOrNull(): UInt? = toUIntOrNull(10)

public fun String.toUIntOrNull(radix: Int): UInt? = parseUnsignedInt(this, checkRadix(radix))

// CharSequence boxes a native flat String once; indexing then uses its cached UTF-16 units.
private fun parseUnsignedInt(input: CharSequence, radix: Int): UInt? {
    val length = input.length
    if (length == 0) return null

    var index = if (input[0] == '+') 1 else 0
    if (index == length) return null

    val base = radix.toUInt()
    val beforeMultiply = UInt.MAX_VALUE / base
    val finalDigitLimit = UInt.MAX_VALUE % base
    var result = 0u
    while (index < length) {
        val digit = __charDigitValue(input[index].code)
        if (digit < 0 || digit >= radix) return null
        val unsignedDigit = digit.toUInt()
        if (result > beforeMultiply || (result == beforeMultiply && unsignedDigit > finalDigitLimit)) return null
        result = result * base + unsignedDigit
        index++
    }
    return result
}

public fun String.toULong(): ULong {
    return toULongOrNull() ?: throw NumberFormatException("Invalid number format: '$this'")
}

public fun String.toULong(radix: Int): ULong {
    return toULongOrNull(radix) ?: throw NumberFormatException("Invalid number format: '$this'")
}

public fun String.toULongOrNull(): ULong? = toULongOrNull(10)

public fun String.toULongOrNull(radix: Int): ULong? = parseUnsignedLong(this, checkRadix(radix))

// CharSequence boxes a native flat String once; indexing then uses its cached UTF-16 units.
private fun parseUnsignedLong(input: CharSequence, radix: Int): ULong? {
    val length = input.length
    if (length == 0) return null

    var index = if (input[0] == '+') 1 else 0
    if (index == length) return null

    val base = radix.toULong()
    val beforeMultiply = ULong.MAX_VALUE / base
    val finalDigitLimit = ULong.MAX_VALUE % base
    var result = 0uL
    while (index < length) {
        val digit = __charDigitValue(input[index].code)
        if (digit < 0 || digit >= radix) return null
        val unsignedDigit = digit.toULong()
        if (result > beforeMultiply || (result == beforeMultiply && unsignedDigit > finalDigitLimit)) return null
        result = result * base + unsignedDigit
        index++
    }
    return result
}

public fun String?.toBoolean(): Boolean =
    this != null && this.equals("true", ignoreCase = true)

public fun String.toBooleanStrict(): Boolean =
    when (this) {
        "true" -> true
        "false" -> false
        else -> throw IllegalArgumentException("The string doesn't represent a boolean value: $this")
    }

public fun String.toBooleanStrictOrNull(): Boolean? =
    when (this) {
        "true" -> true
        "false" -> false
        else -> null
    }
