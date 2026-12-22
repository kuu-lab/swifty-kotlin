package kotlin.text

import kotlin.contracts.contract
import java.math.BigDecimal

fun String.isEmpty(): Boolean = null!!
fun String.isNotEmpty(): Boolean = null!!
fun String.intern(): String = null!!
fun String.isBlank(): Boolean = null!!
fun String.isNotBlank(): Boolean = null!!
fun String.first(): Char = null!!
fun String.firstOrNull(): Char? = null!!
fun String.last(): Char = null!!
fun String.lastOrNull(): Char? = null!!
fun CharSequence.isEmpty(): Boolean = null!!
fun CharSequence.isNotEmpty(): Boolean = null!!
fun CharSequence.isBlank(): Boolean = null!!
fun CharSequence.isNotBlank(): Boolean = null!!
fun CharSequence.first(): Char = null!!
fun CharSequence.firstOrNull(): Char? = null!!
fun CharSequence.last(): Char = null!!
fun CharSequence.lastOrNull(): Char? = null!!
fun String.take(n: Int): String = null!!
fun String.takeLast(n: Int): String = null!!
fun String.drop(n: Int): String = null!!
fun String.dropLast(n: Int): String = null!!
fun String.slice(indices: IntRange): String = null!!
fun CharSequence.slice(indices: Iterable<Int>): CharSequence = null!!
fun String.uppercase(): String = null!!
fun String.lowercase(): String = null!!
fun String.reversed(): String = null!!
fun String.repeat(n: Int): String = null!!
fun String.padStart(length: Int, padChar: Char = null!!): String = null!!
fun String.padEnd(length: Int, padChar: Char = null!!): String = null!!
fun String.toByte(radix: Int = null!!): Byte = null!!
fun String.toByteOrNull(radix: Int = null!!): Byte? = null!!
fun String.toShort(radix: Int = null!!): Short = null!!
fun String.toShortOrNull(radix: Int = null!!): Short? = null!!
fun String.toInt(radix: Int = null!!): Int = null!!
fun String.toIntOrNull(radix: Int = null!!): Int? = null!!
fun String.toLong(radix: Int = null!!): Long = null!!
fun String.toLongOrNull(radix: Int = null!!): Long? = null!!
fun String.toFloat(): Float = null!!
fun String.toFloatOrNull(): Float? = null!!
fun String.toDouble(): Double = null!!
fun String.toDoubleOrNull(): Double? = null!!
fun String.toBigDecimal(): BigDecimal = null!!
fun Byte.toString(radix: Int): String = null!!
fun Short.toString(radix: Int): String = null!!
fun Int.toString(radix: Int): String = null!!
fun Long.toString(radix: Int): String = null!!
fun UByte.toString(radix: Int): String = null!!
fun UShort.toString(radix: Int): String = null!!
fun UInt.toString(radix: Int): String = null!!
fun ULong.toString(radix: Int): String = null!!
fun String?.toBoolean(): Boolean = null!!
fun String.toBooleanStrict(): Boolean = null!!
fun String.toBooleanStrictOrNull(): Boolean? = null!!
fun String?.orEmpty(): String = null!!
fun String?.isNullOrEmpty(): Boolean {
    contract { returns(false) implies (this@isNullOrEmpty != null) }
    null!!
}
fun String?.isNullOrBlank(): Boolean {
    contract { returns(false) implies (this@isNullOrBlank != null) }
    null!!
}
fun String.trim(): String = null!!
fun String.trim(vararg chars: Char): String = null!!
fun String.trimStart(): String = null!!
fun String.trimStart(vararg chars: Char): String = null!!
fun String.trimEnd(): String = null!!
fun String.trimEnd(vararg chars: Char): String = null!!
fun String.removePrefix(prefix: CharSequence): String = null!!
fun String.removeSuffix(suffix: CharSequence): String = null!!
fun String.removeSurrounding(delimiter: CharSequence): String = null!!
fun String.removeSurrounding(prefix: CharSequence, suffix: CharSequence): String = null!!
fun String.startsWith(prefix: String, ignoreCase: Boolean = null!!): Boolean = null!!
// Keep the old String-specific named argument while using the CharSequence declaration.
@kotlin.internal.InlineOnly
inline fun String.startsWith(prefix: Char, ignoreCase: Boolean = false): Boolean =
    (this as CharSequence).startsWith(char = prefix, ignoreCase = ignoreCase)
fun CharSequence.endsWith(suffix: CharSequence, ignoreCase: Boolean = false): Boolean = null!!
infix fun CharSequence?.contentEquals(other: CharSequence?): Boolean = null!!
fun CharSequence?.contentEquals(other: CharSequence?, ignoreCase: Boolean): Boolean = null!!
fun String.endsWith(suffix: String, ignoreCase: Boolean = null!!): Boolean = null!!
// Keep the old String-specific named argument while using the CharSequence declaration.
@kotlin.internal.InlineOnly
inline fun String.endsWith(suffix: Char, ignoreCase: Boolean = false): Boolean =
    (this as CharSequence).endsWith(char = suffix, ignoreCase = ignoreCase)
operator fun String.contains(other: CharSequence, ignoreCase: Boolean = null!!): Boolean = null!!
operator fun String.contains(char: Char, ignoreCase: Boolean = null!!): Boolean = null!!
operator fun CharSequence.contains(other: CharSequence): Boolean = null!!
fun CharSequence.contains(other: CharSequence, ignoreCase: Boolean = null!!): Boolean = null!!
operator fun CharSequence.contains(char: Char): Boolean = null!!
fun CharSequence.contains(char: Char, ignoreCase: Boolean = null!!): Boolean = null!!
fun String.startsWith(prefix: String, startIndex: Int, ignoreCase: Boolean = null!!): Boolean = null!!
fun String.indexOf(string: String, startIndex: Int = null!!, ignoreCase: Boolean = null!!): Int = null!!
fun String.indexOf(char: Char, startIndex: Int = null!!, ignoreCase: Boolean = null!!): Int = null!!
fun String.lastIndexOf(string: String, startIndex: Int = null!!, ignoreCase: Boolean = null!!): Int = null!!
fun String.lastIndexOf(char: Char, startIndex: Int = null!!, ignoreCase: Boolean = null!!): Int = null!!
fun String.substringBefore(delimiter: String, missingDelimiterValue: String = null!!): String = null!!
fun String.substringBefore(delimiter: Char, missingDelimiterValue: String = null!!): String = null!!
fun String.substringAfter(delimiter: String, missingDelimiterValue: String = null!!): String = null!!
fun String.substringAfter(delimiter: Char, missingDelimiterValue: String = null!!): String = null!!
fun String.substringBeforeLast(delimiter: String, missingDelimiterValue: String = null!!): String = null!!
fun String.substringBeforeLast(delimiter: Char, missingDelimiterValue: String = null!!): String = null!!
fun String.substringAfterLast(delimiter: String, missingDelimiterValue: String = null!!): String = null!!
fun String.substringAfterLast(delimiter: Char, missingDelimiterValue: String = null!!): String = null!!
fun String.replaceBefore(delimiter: String, replacement: String, missingDelimiterValue: String = null!!): String = null!!
fun String.replaceBefore(delimiter: Char, replacement: String, missingDelimiterValue: String = null!!): String = null!!
fun String.replaceAfter(delimiter: String, replacement: String, missingDelimiterValue: String = null!!): String = null!!
fun String.replaceAfter(delimiter: Char, replacement: String, missingDelimiterValue: String = null!!): String = null!!
fun String.replaceBeforeLast(delimiter: String, replacement: String, missingDelimiterValue: String = null!!): String = null!!
fun String.replaceBeforeLast(delimiter: Char, replacement: String, missingDelimiterValue: String = null!!): String = null!!
fun String.replaceAfterLast(delimiter: String, replacement: String, missingDelimiterValue: String = null!!): String = null!!
fun String.replaceAfterLast(delimiter: Char, replacement: String, missingDelimiterValue: String = null!!): String = null!!
fun String.replace(oldValue: String, newValue: String, ignoreCase: Boolean = null!!): String = null!!
fun String.replace(oldChar: Char, newChar: Char, ignoreCase: Boolean = null!!): String = null!!
fun String.replaceFirst(oldValue: String, newValue: String, ignoreCase: Boolean = null!!): String = null!!
fun String.replaceFirst(oldChar: Char, newChar: Char, ignoreCase: Boolean = null!!): String = null!!
fun String.compareTo(other: String, ignoreCase: Boolean = null!!): Int = null!!
