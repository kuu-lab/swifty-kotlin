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

private fun compareInt(a: Int, b: Int): Int = a.compareTo(b)
private fun compareLong(a: Long, b: Long): Int = a.compareTo(b)
private fun compareUInt(a: UInt, b: UInt): Int = a.compareTo(b)
private fun compareULong(a: ULong, b: ULong): Int = a.compareTo(b)
private fun compareBool(a: Boolean, b: Boolean): Int = a.compareTo(b)
private fun compareFloat(a: Float, b: Float): Int = a.compareTo(b)
private fun compareDouble(a: Double, b: Double): Int = a.compareTo(b)
private fun compareOperand(marker: Int, value: Int): Int {
    println(marker)
    return value
}
private fun caseStaticPrimitiveCompare() {
    println("[static_primitive_compare]")
    println(compareOperand(101, 2).compareTo(compareOperand(102, 5)))
    println(compareInt(Int.MIN_VALUE, Int.MAX_VALUE))
    println(compareInt(Int.MAX_VALUE, Int.MIN_VALUE))
    println(compareInt(-1, -1))
    println(compareLong(Long.MIN_VALUE, Long.MAX_VALUE))
    println(compareLong(Long.MAX_VALUE, Long.MIN_VALUE))
    println(compareLong(Long.MIN_VALUE, Long.MIN_VALUE))
    println(compareUInt(UInt.MAX_VALUE, 1u))
    println(compareUInt(1u, UInt.MAX_VALUE))
    println(compareUInt(UInt.MAX_VALUE, UInt.MAX_VALUE))
    println(compareULong(ULong.MAX_VALUE, 1uL))
    println(compareULong(1uL, ULong.MAX_VALUE))
    println(compareULong(ULong.MAX_VALUE, ULong.MAX_VALUE))
    println(compareBool(false, true))
    println(compareBool(true, false))
    println(compareBool(true, true))
    println(compareFloat(Float.fromBits(Int.MIN_VALUE + 0x7FC0_0001), Float.NaN))
    println(compareFloat(Float.fromBits(0x7F80_0001), Float.POSITIVE_INFINITY))
    println(compareDouble(Double.fromBits(Long.MIN_VALUE + 0x7FF8_0000_0000_0001L), Double.NaN))
    println(compareDouble(Double.fromBits(0x7FF0_0000_0000_0001L), Double.POSITIVE_INFINITY))
    for (a in floatArrayOf(Float.NEGATIVE_INFINITY, -1.5f, -Float.MIN_VALUE, -0.0f, 0.0f, Float.MIN_VALUE, 1.5f, Float.POSITIVE_INFINITY, Float.NaN)) {
        for (b in floatArrayOf(Float.NEGATIVE_INFINITY, -0.0f, 0.0f, Float.POSITIVE_INFINITY, Float.NaN)) {
            println(compareFloat(a, b))
        }
    }
    for (a in doubleArrayOf(Double.NEGATIVE_INFINITY, -1.5, -Double.MIN_VALUE, -0.0, 0.0, Double.MIN_VALUE, 1.5, Double.POSITIVE_INFINITY, Double.NaN)) {
        for (b in doubleArrayOf(Double.NEGATIVE_INFINITY, -0.0, 0.0, Double.POSITIVE_INFINITY, Double.NaN)) {
            println(compareDouble(a, b))
        }
    }
}

private fun narrowByteOperand(marker: Int, value: Byte): Byte { println(marker); return value }
private fun narrowShortOperand(marker: Int, value: Short): Short { println(marker); return value }
private fun narrowUByteOperand(marker: Int, value: UByte): UByte { println(marker); return value }
private fun narrowUShortOperand(marker: Int, value: UShort): UShort { println(marker); return value }

private fun narrowByteRow(a: Byte) {
    println(a.compareTo(Byte.MIN_VALUE))
    println(a.compareTo((-1).toByte()))
    println(a.compareTo(0.toByte()))
    println(a.compareTo(1.toByte()))
    println(a.compareTo(Byte.MAX_VALUE))
}
private fun narrowShortRow(a: Short) {
    println(a.compareTo(Short.MIN_VALUE))
    println(a.compareTo((-1).toShort()))
    println(a.compareTo(0.toShort()))
    println(a.compareTo(1.toShort()))
    println(a.compareTo(Short.MAX_VALUE))
}
private fun narrowUByteRow(a: UByte) {
    println(a.compareTo(UByte.MIN_VALUE))
    println(a.compareTo(1u.toUByte()))
    println(a.compareTo(127u.toUByte()))
    println(a.compareTo(128u.toUByte()))
    println(a.compareTo(UByte.MAX_VALUE))
}
private fun narrowUShortRow(a: UShort) {
    println(a.compareTo(UShort.MIN_VALUE))
    println(a.compareTo(1u.toUShort()))
    println(a.compareTo(32767u.toUShort()))
    println(a.compareTo(32768u.toUShort()))
    println(a.compareTo(UShort.MAX_VALUE))
}
private fun caseStaticNarrowCompare() {
    println("[static_narrow_compare]")
    println(narrowByteOperand(201, Byte.MIN_VALUE).compareTo(narrowByteOperand(202, Byte.MAX_VALUE)))
    println(narrowShortOperand(203, Short.MAX_VALUE).compareTo(narrowShortOperand(204, Short.MIN_VALUE)))
    println(narrowUByteOperand(205, UByte.MAX_VALUE).compareTo(narrowUByteOperand(206, 1u.toUByte())))
    println(narrowUShortOperand(207, UShort.MIN_VALUE).compareTo(narrowUShortOperand(208, UShort.MAX_VALUE)))
    narrowByteRow(Byte.MIN_VALUE)
    narrowByteRow((-1).toByte())
    narrowByteRow(0.toByte())
    narrowByteRow(1.toByte())
    narrowByteRow(Byte.MAX_VALUE)
    narrowShortRow(Short.MIN_VALUE)
    narrowShortRow((-1).toShort())
    narrowShortRow(0.toShort())
    narrowShortRow(1.toShort())
    narrowShortRow(Short.MAX_VALUE)
    narrowUByteRow(UByte.MIN_VALUE)
    narrowUByteRow(1u.toUByte())
    narrowUByteRow(127u.toUByte())
    narrowUByteRow(128u.toUByte())
    narrowUByteRow(UByte.MAX_VALUE)
    narrowUShortRow(UShort.MIN_VALUE)
    narrowUShortRow(1u.toUShort())
    narrowUShortRow(32767u.toUShort())
    narrowUShortRow(32768u.toUShort())
    narrowUShortRow(UShort.MAX_VALUE)
}

fun main() {
    caseStaticNarrowCompare()
    caseStaticPrimitiveCompare()
    caseFloatingUlp()
    caseFloatAdjacentValues()
    caseFloatSignalingNaNPayload()
    caseDoubleAdjacentValues()
    caseDoubleSignalingNaNPayload()
    caseFloatBitABI()
    caseIntShiftABI()
    caseLongShiftABI()
}
