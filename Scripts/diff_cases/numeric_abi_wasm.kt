// DIFF_WASM

import kotlin.comparisons.compareValues
import kotlin.comparisons.naturalOrder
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

private fun runExistingNumericABIDomain() {
    caseFloatAdjacentValues()
    caseFloatSignalingNaNPayload()
    caseDoubleAdjacentValues()
    caseDoubleSignalingNaNPayload()
    caseFloatBitABI()
    caseIntShiftABI()
    caseLongShiftABI()
}

private fun runPublicTextUTF16Domain() {
    println("[wasm_utf16_public_search_slice]")
    val original = "Aβ😀Z"
    val found = original.indexOf("😀")
    println(found)
    println(original.substring(found))
    println(original.length)
    println(original[3].code)
    val firstHalf = original.substring(2, 3)
    val secondHalf = original.substring(3, 4)
    println(firstHalf[0].code)
    println(secondHalf[0].code)
    println(firstHalf + secondHalf == "😀")
    println((firstHalf + secondHalf).hashCode())
    println("β\uDC00\uD800γ".reversed())
    println(original.startsWith("\uDE00", 3))
    println(original.substringAfter('\uD83D')[0].code)
    println(" x😀x ".trim())

    println("[wasm_utf16_public_chararray]")
    val words = charArrayOf('p', '\u0000', 'β', '\uD83D', '\uDE00', 's')
    println(words.concatToString(1, 5).length)
    println(words.concatToString(2, 5))
    println(words.concatToString(4, 5)[0].code)
    println(words.concatToString(6, 6).length)

    println("[wasm_utf16_public_stringbuilder]")
    val b = StringBuilder()
    b.append("Aβ😀Z")
    b.insert(1, 'Ω')
    b.insertRange(2, charArrayOf('\uD83D', '\uDE00'), 0, 2)
    println(b.toString())
    println(b.length)
    val buf = CharArray(6)
    b.toCharArray(buf, 1, 1, 5)
    println(buf[0].code)
    println(buf[1].code)
    println(buf[2].code)
    println(buf[3].code)
    println(buf[4].code)
    println(buf[5].code)
    b.deleteRange(2, 4)
    b.setRange(0, 1, "δ")
    println(b.toString())
    b.reverse()
    println(b.toString())
    try {
        b.toCharArray(buf, 2, 0, b.length)
        println("unexpected no range error")
    } catch (expected: IndexOutOfBoundsException) {
        println("range checked")
    }

    println("[wasm_utf16_public_performance_sum]")
    val repeated = "Aβ😀ZαΓ🦀".repeat(32)
    var i = 0
    var total = 0
    while (i < 200000) {
        val n = repeated.length
        total += n
        total += repeated[(i * 149) % n].code
        i++
    }
    println(total)
}

private fun printStringComparison(lhs: String, rhs: String) {
    println(lhs.compareTo(rhs))
    println(lhs < rhs)
    println(lhs > rhs)
}

private fun runStringCompareUTF16Domain() {
    println("[wasm_string_compare_utf16]")
    printStringComparison("", "")
    printStringComparison("a", "z")
    printStringComparison("z", "a")
    printStringComparison("ab", "abcde")
    printStringComparison("😀x", "😀")
    printStringComparison("x\u0000y", "x\u0000z")
    printStringComparison("x\u0000", "x")
    printStringComparison("β", "γ")
    printStringComparison("😀", "\uE000")
    printStringComparison("😀", "😁")
    printStringComparison("😀", "\uD83D")
    printStringComparison("\uDE00", "\uD83D")
    printStringComparison("😀", "\uD83D\uDE00")
}

private fun printNullableStringOrder(lhs: String?, rhs: String?) {
    println(compareValues(lhs, rhs))
}

private fun runGenericStringOrderingDomain() {
    println("[wasm_generic_string_ordering]")
    printNullableStringOrder("a", "z")
    printNullableStringOrder("z", "a")
    printNullableStringOrder("😀", "\uE000")
    printNullableStringOrder("\uE000", "😀")
    printNullableStringOrder("😀x", "😀")
    printNullableStringOrder("\uDE00", "\uD83D")
    printNullableStringOrder(null, "")
    printNullableStringOrder("", null)
    printNullableStringOrder(null, null)
    println(compareValues(11, 39))
    println(compareValues(-0.0, 0.0))
    println(compareValues(Double.NaN, 1.0))
    val natural = naturalOrder<String>()
    println(natural.compare("A", "😀"))
    println(natural.compare("😀", "\uE000"))
    println(natural.compare("\uE000", "😀"))
    println(natural.compare("x\u0000", "x\u0000"))
}

fun main() {
    runExistingNumericABIDomain()
    runPublicTextUTF16Domain()
    runStringCompareUTF16Domain()
    runGenericStringOrderingDomain()
}
