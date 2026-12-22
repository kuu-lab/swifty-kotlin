// DIFF_WASM

import kotlin.math.nextDown
import kotlin.math.nextUp

private fun printBits(bits: Int) {
    println(Float.fromBits(bits).toRawBits())
}

private fun combine(first: Int, second: Int): Int = first or second

private fun caseFloatBitABI() {
    println("[float_bit_abi]")
    printBits(Int.MIN_VALUE)
    printBits(combine(Int.MIN_VALUE, 1))
    printBits(combine(0x7F80_0001, 0x0040_0000))
    printBits(combine(Int.MIN_VALUE, 0x7FC1_2345))
    println(combine(0x0123_4500, 0x67))
}

private class NullableScalarBox(val value: Int)
private fun optionalInt(value: Int?): Int? = value
private fun optionalUInt(value: UInt?): UInt? = value
private fun optionalBoolean(value: Boolean?): Boolean? = value
private fun optionalChar(value: Char?): Char? = value
private fun optionalBox(value: NullableScalarBox?): NullableScalarBox? = value
private fun optionalString(value: String?): String? = value

private fun caseNullableScalarLiteralEquality() {
    println("[nullable_scalar_literal_equality]")
    println((optionalBoolean(false) == null).toString())
    println((null == optionalBoolean(null)).toString())
    println((null != optionalBoolean(false)).toString())
    println((optionalInt(0) == null).toString())
    println((optionalInt(null) != null).toString())
    println((null == optionalUInt(0u)).toString())
    println((optionalUInt(null) == null).toString())
    println((optionalChar('\u0000') != null).toString())
    println((null != optionalChar(null)).toString())
    println((optionalBox(NullableScalarBox(0)) != null).toString())
    println((optionalBox(null) == null).toString())
    println((optionalString("text") != null).toString())
    println((optionalString(null) == null).toString())
}

private fun caseNullableScalarZeroABI() {
    println("[nullable_scalar_zero_abi]")
    val values = arrayOf<Int?>(0, null, 1)
    val filled = arrayOfNulls<Int>(2)
    filled[0] = 0
    println(optionalInt(0) ?: -1)
    println(optionalInt(null) ?: -1)
    println(optionalInt(1) ?: -1)
    println(if ((optionalUInt(0u) ?: 1u) == 0u) "uint zero" else "wrong uint zero")
    println(if ((optionalUInt(null) ?: 1u) == 1u) "uint null" else "wrong uint null")
    println(if ((optionalBoolean(false) ?: true) == false) "false" else "wrong false")
    println(if (optionalBoolean(null) ?: true) "boolean null" else "wrong boolean null")
    println(if ((optionalChar('\u0000') ?: 'x') == '\u0000') "char zero" else "wrong char zero")
    println(if ((optionalChar(null) ?: 'x') == 'x') "char null" else "wrong char null")
    println(values[0] ?: -1)
    println(values[1] ?: -1)
    println(values[2] ?: -1)
    println(filled[0] ?: -1)
    println(filled[1] ?: -1)
    println(optionalBox(null)?.value ?: -1)
    println(optionalBox(NullableScalarBox(0))?.value ?: -1)
    println(optionalString(null)?.length ?: -1)
    println(optionalString("")?.length ?: -1)
}

private fun printShifts(value: Int, count: Int) {
    println(value shl count)
    println(value ushr count)
}

private fun caseIntShiftABI() {
    println("[int_shift_abi]")
    printShifts(-5, 0)
    printShifts(-5, 32)
    printShifts(-5, 33)
    printShifts(1, -1)
    printShifts(Int.MIN_VALUE, 1)
    printShifts(Int.MIN_VALUE, 31)
    caseNullableScalarZeroABI()
    caseNullableScalarLiteralEquality()
}

private fun printShifts(value: Long, count: Int) {
    println(value shl count)
    println(value ushr count)
}

private fun caseLongShiftABI() {
    println("[long_shift_abi]")
    printShifts(-5L, 0)
    printShifts(-5L, 64)
    printShifts(-5L, 65)
    printShifts(1L, -1)
    printShifts(Long.MIN_VALUE, 1)
    printShifts(Long.MIN_VALUE, 63)
}

private fun printNeighbors(bits: Int) {
    val value = Float.fromBits(bits)
    println(value.nextUp().toRawBits())
    println(value.nextDown().toRawBits())
}

private fun caseFloatAdjacentValues() {
    println("[float_adjacent_values]")
    for (bits in intArrayOf(
        0, Int.MIN_VALUE, 1, Int.MIN_VALUE + 1,
        0x007F_FFFF, 0x0080_0000, Int.MIN_VALUE + 0x007F_FFFF, Int.MIN_VALUE + 0x0080_0000,
        0x3F80_0000, Int.MIN_VALUE + 0x3F80_0000,
        0x7F7F_FFFF, 0x7F80_0000, Int.MIN_VALUE + 0x7F7F_FFFF, Int.MIN_VALUE + 0x7F80_0000,
        0x7FC5_6789, Int.MIN_VALUE + 0x7FC1_1123,
    )) {
        printNeighbors(bits)
    }
}

private fun caseFloatSignalingNaNPayload() {
    println("[float_signaling_nan_payload]")
    // The JVM and Native may quiet a signaling NaN at different points.
    // Compare the sign and all payload bits other than the IEEE quiet bit.
    val withoutQuietBit = -0x0040_0001
    for (bits in intArrayOf(0x7F80_0001, Int.MIN_VALUE + 0x7F81_2345)) {
        val value = Float.fromBits(bits)
        println((value.nextUp().toRawBits() and withoutQuietBit) == bits)
        println((value.nextDown().toRawBits() and withoutQuietBit) == bits)
    }
}


private fun printNeighbors(bits: Long) {
    val value = Double.fromBits(bits)
    println(value.nextUp().toRawBits())
    println(value.nextDown().toRawBits())
}

private fun caseDoubleAdjacentValues() {
    println("[double_adjacent_values]")
    for (bits in longArrayOf(
        0L, Long.MIN_VALUE, 1L, Long.MIN_VALUE + 1L,
        0x000F_FFFF_FFFF_FFFFL, 0x0010_0000_0000_0000L,
        Long.MIN_VALUE + 0x000F_FFFF_FFFF_FFFFL, Long.MIN_VALUE + 0x0010_0000_0000_0000L,
        0x3FF0_0000_0000_0000L, Long.MIN_VALUE + 0x3FF0_0000_0000_0000L,
        0x7FEF_FFFF_FFFF_FFFFL, 0x7FF0_0000_0000_0000L,
        Long.MIN_VALUE + 0x7FEF_FFFF_FFFF_FFFFL, Long.MIN_VALUE + 0x7FF0_0000_0000_0000L,
        0x7FF8_0567_89AB_CDEFL, Long.MIN_VALUE + 0x7FF8_1234_5678_9ABCL,
    )) {
        printNeighbors(bits)
    }
}

private fun caseDoubleSignalingNaNPayload() {
    println("[double_signaling_nan_payload]")
    // The JVM and Native may quiet signaling NaNs at different points.
    val withoutQuietBit = -0x0008_0000_0000_0001L
    for (bits in longArrayOf(0x7FF0_0000_0000_0001L, Long.MIN_VALUE + 0x7FF0_1234_5678_9ABCL)) {
        val value = Double.fromBits(bits)
        println((value.nextUp().toRawBits() and withoutQuietBit) == bits)
        println((value.nextDown().toRawBits() and withoutQuietBit) == bits)
    }
}

fun main() {
    caseFloatAdjacentValues()
    caseFloatSignalingNaNPayload()
    caseDoubleAdjacentValues()
    caseDoubleSignalingNaNPayload()
    caseFloatBitABI()
    caseIntShiftABI()
    caseLongShiftABI()
}
