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
