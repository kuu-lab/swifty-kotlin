// DIFF_WASM

import kotlin.math.nextDown
import kotlin.math.nextUp
import kotlin.math.ulp

private fun printBits(bits: Int) {
    println(Float.fromBits(bits).toRawBits())
}

private fun combine(first: Int, second: Int): Int = first or second

private fun charCodeFromParameter(value: Char): Int = value.code

private fun caseCharCodeABI() {
    println("[char_code_abi]")
    val chars = CharArray(5)
    chars[0] = '\u0000'
    chars[1] = 'A'
    chars[2] = 'β'
    chars[3] = '\uD800'
    chars[4] = '\uFFFF'
    var index = 0
    while (index < chars.size) {
        println(charCodeFromParameter(chars[index]))
        index++
    }
}

private fun caseFloatBitABI() {
    caseCharCodeABI()
    println("[float_bit_abi]")
    printBits(Int.MIN_VALUE)
    printBits(combine(Int.MIN_VALUE, 1))
    printBits(combine(0x7F80_0001, 0x0040_0000))
    printBits(combine(Int.MIN_VALUE, 0x7FC1_2345))
    println(combine(0x0123_4500, 0x67))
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

private fun caseFloatingUlp() {
    println("[floating_ulp]")
    for (bits in intArrayOf(0, Int.MIN_VALUE, 1, 0x0080_0000, 0x0B80_0000, 0x0C00_0000,
        0x3F80_0000, -0x4080_0000, 0x7F7F_FFFF, 0x7F80_0000, -0x0080_0000, 0x7FC0_0000)) {
        println(Float.fromBits(bits).ulp.toBits())
    }
    for (bits in longArrayOf(0L, Long.MIN_VALUE, 1L, 0x0010_0000_0000_0000L,
        0x0340_0000_0000_0000L, 0x0350_0000_0000_0000L, 0x3FF0_0000_0000_0000L,
        -0x4010_0000_0000_0000L, 0x7FEF_FFFF_FFFF_FFFFL, 0x7FF0_0000_0000_0000L,
        -0x0010_0000_0000_0000L, 0x7FF8_0000_0000_0000L)) {
        println(Double.fromBits(bits).ulp.toBits())
    }
}

private fun printFloatFma(a: Float, b: Float, c: Float) {
    println(java.lang.Math.fma(a, b, c).toBits())
}
private fun caseFloatFma() {
    println("[floating_fma_float]")
    // Exact product at a Float midpoint; the tiny addend decides the rounding.
    val midpoint = Float.fromBits(0x3F80_0800)
    printFloatFma(midpoint, midpoint, Float.MIN_VALUE)
    printFloatFma(midpoint, midpoint, -Float.MIN_VALUE)
    printFloatFma(-midpoint, midpoint, Float.MIN_VALUE)
    printFloatFma(-midpoint, midpoint, -Float.MIN_VALUE)
    printFloatFma(midpoint, midpoint, 0.0f)
    printFloatFma(Float.MAX_VALUE, 2.0f, -Float.MAX_VALUE)
    printFloatFma(-Float.MAX_VALUE, 2.0f, Float.MAX_VALUE)
    printFloatFma(Float.MIN_VALUE, 0.5f, 0.0f)
    printFloatFma(Float.MIN_VALUE, 0.5f, Float.MIN_VALUE)
    printFloatFma(-Float.MIN_VALUE, 0.5f, -0.0f)
    printFloatFma(Float.fromBits(0x0080_0000), 0.5f, Float.MIN_VALUE)
    printFloatFma(Float.fromBits(0x007F_FFFF), 1.0f, Float.MIN_VALUE)
    for (a in floatArrayOf(0.0f, -0.0f, 1.0f, -1.0f, Float.MIN_VALUE, Float.MAX_VALUE, Float.POSITIVE_INFINITY, Float.NEGATIVE_INFINITY, Float.NaN)) {
        for (b in floatArrayOf(0.0f, -0.0f, 1.0f, -1.0f, Float.MIN_VALUE, Float.MAX_VALUE, Float.POSITIVE_INFINITY, Float.NEGATIVE_INFINITY, Float.NaN)) {
            for (c in floatArrayOf(0.0f, -0.0f, 1.0f, -1.0f, Float.MIN_VALUE, Float.MAX_VALUE, Float.POSITIVE_INFINITY, Float.NEGATIVE_INFINITY, Float.NaN)) {
                printFloatFma(a, b, c)
            }
        }
    }
}

fun main() {
    caseFloatFma()
    caseFloatingUlp()
    caseFloatAdjacentValues()
    caseFloatSignalingNaNPayload()
    caseDoubleAdjacentValues()
    caseDoubleSignalingNaNPayload()
    caseFloatBitABI()
    caseIntShiftABI()
    caseLongShiftABI()
}
