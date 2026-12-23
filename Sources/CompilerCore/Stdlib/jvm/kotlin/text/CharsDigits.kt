@file:kotlin.jvm.JvmName("CharsKt")
package kotlin.text

import kotlin.jvm.internal.__jvmCharDigit

public fun Char.digitToInt(): Int =
    digitToIntOrNull(10) ?: throw IllegalArgumentException("Char $this is not a decimal digit")

public fun Char.digitToInt(radix: Int): Int =
    digitToIntOrNull(radix) ?: throw IllegalArgumentException("Char $this is not a digit in the given radix=$radix")

public fun Char.digitToIntOrNull(): Int? = digitToIntOrNull(10)

public fun Char.digitToIntOrNull(radix: Int): Int? {
    checkRadix(radix)
    val digit = __jvmCharDigit(this, radix)
    return if (digit < 0) null else digit
}

public fun Int.digitToChar(): Char {
    if (this < 0 || this > 9) {
        throw IllegalArgumentException("Int $this is not a decimal digit")
    }
    return ('0'.code + this).toChar()
}

public fun Int.digitToChar(radix: Int): Char {
    if (radix < 2 || radix > 36) {
        throw IllegalArgumentException("Invalid radix: $radix. Valid radix values are in range 2..36")
    }
    if (this < 0 || this >= radix) {
        throw IllegalArgumentException("Digit $this does not represent a valid digit in radix $radix")
    }
    val code = if (this < 10) '0'.code + this else 'A'.code + this - 10
    return code.toChar()
}
