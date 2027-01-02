// DIFF_WASM

import kotlin.uuid.Uuid
import kotlin.comparisons.compareValues
import kotlin.comparisons.naturalOrder
import kotlin.comparisons.reverseOrder
import kotlin.comparisons.compareBy
import kotlin.math.hypot
import kotlin.math.nextTowards
import kotlin.math.nextDown
import kotlin.math.nextUp
import kotlin.math.roundToInt
import kotlin.math.roundToLong
import kotlin.math.ulp
import kotlin.math.IEEErem
import kotlin.system.measureTimeMillis
import kotlin.system.measureNanoTime
import kotlin.time.*

private fun printInstantDifference(from: Instant, to: Instant) {
    val difference = to - from
    println(difference.inWholeNanoseconds)
    println(difference.toString())
}

private fun caseInstantDifferences() {
    println("[wasm_instant_difference]")
    val early = Instant.fromEpochSeconds(3L, 999_999_999L)
    val late = Instant.fromEpochSeconds(4L, 1L)
    printInstantDifference(early, early)
    printInstantDifference(early, late)
    printInstantDifference(late, early)
    val epoch = Instant.fromEpochSeconds(0L, 0L)
    printInstantDifference(epoch, Instant.fromEpochSeconds(4_611_686_018L, 426_999_999L))
    printInstantDifference(epoch, Instant.fromEpochSeconds(4_611_686_018L, 427_000_000L))
    val past = Instant.fromEpochSeconds(Long.MIN_VALUE, 0L)
    val future = Instant.fromEpochSeconds(Long.MAX_VALUE, 0L)
    printInstantDifference(past, future)
    printInstantDifference(future, past)
}

private fun printInstantShift(base: Instant, delta: Duration) {
    val added = base + delta
    val subtracted = base - delta
    println(added.epochSeconds)
    println(added.nanosecondsOfSecond)
    println(subtracted.epochSeconds)
    println(subtracted.nanosecondsOfSecond)
    println(base.epochSeconds)
    println(base.nanosecondsOfSecond)
}

private fun caseInstantArithmetic() {
    println("[wasm_instant_arithmetic]")
    val start = Instant.fromEpochSeconds(3L, 999_999_999L)
    printInstantShift(start, 2L.toDuration(DurationUnit.NANOSECONDS))
    printInstantShift(start, (-1_500L).toDuration(DurationUnit.MILLISECONDS))
    printInstantShift(start, 4_611_686_018_427L.toDuration(DurationUnit.MILLISECONDS))
    printInstantShift(Instant.fromEpochSeconds(Long.MIN_VALUE, 0L), Duration.INFINITE)
    printInstantShift(Instant.fromEpochSeconds(Long.MAX_VALUE, 0L), -Duration.INFINITE)
}

private fun caseSystemTiming() {
    println("[system_timing]")
    var calls = 0
    val millis = measureTimeMillis { calls = calls * 10 + 1; println("millis") }
    // Wall time may be adjusted by the host; do not assert a nonnegative delta.
    println(calls)
    val nanos = measureNanoTime { calls = calls * 10 + 2; println("nanos") }
    println(nanos >= 0L)
    val duration = measureTime { calls = calls * 10 + 3; println("duration") }
    println(!duration.isNegative())
    val timed = measureTimedValue { calls = calls * 10 + 4; 17 }
    println(timed.value)
    println(!timed.duration.isNegative())
    println(calls)
    try {
        measureNanoTime { calls = calls * 10 + 5; throw IllegalStateException("timing block") }
        println("missed exception")
    } catch (e: IllegalStateException) {
        println("caught exception")
    }
    println(calls)
}


private fun caseNominalPairErasedOperations() {
    println("[wasm_nominal_pair_erased_operations]")
    val first: Any = Pair(7, 11)
    val equal: Any = Pair(7, 11)
    val different: Any = Pair(7, 12)
    val nested: Any = Pair(Pair(7, 11), 13)
    val nestedEqual: Any = Pair(Pair(7, 11), 13)
    println(first == equal)
    println(first == different)
    println(first.hashCode())
    println(equal.hashCode())
    println(nested == nestedEqual)
    println(nested.hashCode())
    println(listOf(first) == listOf(equal))

    println("[wasm_nominal_triple_erased_operations]")
    val triple: Any = Triple(1, 2, 3)
    val equalTriple: Any = Triple(1, 2, 3)
    val differentTriple: Any = Triple(1, 2, 4)
    val tripleOfPair: Any = Triple(Pair(7, 11), 13, 17)
    val equalTripleOfPair: Any = Triple(Pair(7, 11), 13, 17)
    println(triple == equalTriple)
    println(triple == differentTriple)
    println(triple == first)
    println(first == triple)
    println(triple.hashCode())
    println(tripleOfPair == equalTripleOfPair)
    println(tripleOfPair.hashCode())
    println(listOf(triple) == listOf(equalTriple))
}

private fun caseCurrentKotlinVersionABI() {
    println("[kotlin_version_current_abi]")
    val current = KotlinVersion.CURRENT
    println(current.major)
    println(current.minor)
    println(current.patch)
    println(current.isAtLeast(2, 4))
    println(current.isAtLeast(2, 5))
}

private fun printBits(bits: Int) {
    println(Float.fromBits(bits).toRawBits())
}

private fun caseIEEEremainder() {
    println("[floating_ieee_remainder]")
    for (a in doubleArrayOf(0.0, -0.0, 1.0, -1.0, 3.0, -3.0, 5.0, -5.0, 7.0, Double.MIN_VALUE, -Double.MIN_VALUE, Double.MAX_VALUE, -Double.MAX_VALUE, Double.POSITIVE_INFINITY, Double.NEGATIVE_INFINITY, Double.NaN)) {
        for (b in doubleArrayOf(0.0, -0.0, 2.0, -2.0, 3.0, 0.1, Double.MIN_VALUE, Double.MAX_VALUE, Double.POSITIVE_INFINITY, Double.NEGATIVE_INFINITY, Double.NaN)) {
            println(a.IEEErem(b).toBits())
            println((a % b).toBits())
            println(a.mod(b).toBits())
        }
    }
    for (a in floatArrayOf(0.0f, -0.0f, 1.0f, -1.0f, 3.0f, -3.0f, 5.0f, -5.0f, 7.0f, Float.MIN_VALUE, -Float.MIN_VALUE, Float.MAX_VALUE, -Float.MAX_VALUE, Float.POSITIVE_INFINITY, Float.NEGATIVE_INFINITY, Float.NaN)) {
        for (b in floatArrayOf(0.0f, -0.0f, 2.0f, -2.0f, 3.0f, 0.1f, Float.MIN_VALUE, Float.MAX_VALUE, Float.POSITIVE_INFINITY, Float.NEGATIVE_INFINITY, Float.NaN)) {
            println(a.IEEErem(b).toBits())
            println((a % b).toBits())
            println(a.mod(b).toBits())
        }
    }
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
    for (c in charArrayOf('a', 'Z', 'é', 'É', 'ω', 'Ω', 'ς', 'İ', 'ı', 'ß', 'ǆ', '\u1F80', '\uFB00', '\uD800', '\uDFFF', '\uFFFF')) {
        println(c.uppercaseChar().code)
        println(c.lowercaseChar().code)
        println(c.titlecaseChar().code)
    }
}

private data class WasmDoubleEqualityValue(val value: Double)
private data class WasmFloatEqualityValue(val value: Float)
private data class WasmNullableDoubleEqualityValue(val value: Double?)
private data class WasmNullableFloatEqualityValue(val value: Float?)

private fun caseStructuralFloatingEqualityABI() {
    val doubleNaN = Double.fromBits(0x7ff8000000000001L)
    val otherDoubleNaN = Double.fromBits(0x7ff8000000000002L)
    val floatNaN = Float.fromBits(0x7fc00001)
    val otherFloatNaN = Float.fromBits(0x7fc00002)
    println(WasmDoubleEqualityValue(doubleNaN) == WasmDoubleEqualityValue(otherDoubleNaN))
    println(WasmDoubleEqualityValue(-0.0) == WasmDoubleEqualityValue(0.0))
    println(WasmFloatEqualityValue(floatNaN) == WasmFloatEqualityValue(otherFloatNaN))
    println(WasmFloatEqualityValue(-0.0f) == WasmFloatEqualityValue(0.0f))
    println(WasmNullableDoubleEqualityValue(doubleNaN) == WasmNullableDoubleEqualityValue(otherDoubleNaN))
    println(WasmNullableDoubleEqualityValue(-0.0) == WasmNullableDoubleEqualityValue(0.0))
    println(WasmNullableFloatEqualityValue(floatNaN) == WasmNullableFloatEqualityValue(otherFloatNaN))
    println(WasmNullableFloatEqualityValue(-0.0f) == WasmNullableFloatEqualityValue(0.0f))
    println(WasmNullableDoubleEqualityValue(null) == WasmNullableDoubleEqualityValue(null))
    println(WasmNullableDoubleEqualityValue(null) == WasmNullableDoubleEqualityValue(-0.0))
    println(WasmNullableFloatEqualityValue(null) == WasmNullableFloatEqualityValue(null))
    println(WasmNullableFloatEqualityValue(null) == WasmNullableFloatEqualityValue(-0.0f))
    println(doubleNaN == otherDoubleNaN)
    println(-0.0 == 0.0)
    println(floatNaN == otherFloatNaN)
    println(-0.0f == 0.0f)
}

private fun caseFloatBitABI() {
    caseCharCodeABI()
    caseStructuralFloatingEqualityABI()
    println("[float_bit_abi]")
    printBits(Int.MIN_VALUE)
    printBits(combine(Int.MIN_VALUE, 1))
    printBits(combine(0x7F80_0001, 0x0040_0000))
    for (bits in intArrayOf(0, Int.MIN_VALUE, 1, 0x3F80_0000, 0x7F80_0000, 0x7FC1_2345, Int.MIN_VALUE + 0x7F80_0001)) {
        val boxedFloat: Any = Float.fromBits(bits)
        println(boxedFloat.hashCode())
    }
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

private fun caseRepeatedObjectDispatch() {
    var sum = 0L
    var i = 0
    while (i < 2048) {
        val box = NullableScalarBox(i)
        sum += box.value
        i++
    }
    println("[wasm_repeated_object_dispatch] $sum")
}

private fun showNarrowBox(value: Any?) {
    println(value is Byte)
    println(value is Short)
    println(value is UInt)
    println(value is UByte)
    println(value is UShort)
    println(value is Byte?)
    println((value as? Byte)?.toInt())
    println((value as? Short)?.toInt())
    println((value as? UInt)?.toLong())
    println((value as? UByte)?.toInt())
    println((value as? UShort)?.toInt())
    if (value != null) {
        println(value.toString())
        println(value.hashCode())
    }
}

private fun narrowPeers(first: Any, second: Any) {
    println(first == second)
    println(first === second)
}

private fun invokeNarrow(value: Any, callback: (Any) -> Int) {
    try {
        println(callback(value))
    } catch (failure: ClassCastException) {
        println("wrong argument")
    }
}

@Suppress("UNCHECKED_CAST")
private fun caseNarrowIntegerBoxes() {
    println("[wasm_narrow_integer_boxes]")
    showNarrowBox(7.toByte())
    showNarrowBox(8.toShort())
    showNarrowBox(0u)
    showNarrowBox(7u.toUByte())
    showNarrowBox(8u.toUShort())
    showNarrowBox(7)
    showNarrowBox(8)
    showNarrowBox(null)
    showNarrowBox(Byte.MIN_VALUE)
    showNarrowBox(Short.MIN_VALUE)
    showNarrowBox(UInt.MAX_VALUE)
    showNarrowBox(UByte.MAX_VALUE)
    showNarrowBox(UShort.MAX_VALUE)
    val stored: Any = 7u
    narrowPeers(stored, stored)
    narrowPeers(stored, 7u)
    narrowPeers(stored, 7)
    narrowPeers(7.toByte(), 7.toShort())
    narrowPeers(7u.toUByte(), 7u.toUShort())
    narrowPeers(1, 1L)
    narrowPeers(1L, 1uL)
    narrowPeers(0L, 0L)
    narrowPeers(false, 0)
    narrowPeers('A', 65)
    val maybe: UInt? = optionalUInt(7u)
    println(maybe == 7u)
    println(7u != maybe)
    println(maybe?.toString())
    val unsigned: (UInt) -> Int = { it.toInt() + 1 }
    val signed: (Byte) -> Int = { it.toInt() + 2 }
    val erasedUnsigned = unsigned as (Any) -> Int
    val erasedSigned = signed as (Any) -> Int
    invokeNarrow(7u, erasedUnsigned)
    invokeNarrow(8u, erasedUnsigned)
    invokeNarrow(8, erasedUnsigned)
    invokeNarrow(7.toByte(), erasedSigned)
    invokeNarrow(8.toByte(), erasedSigned)
    invokeNarrow(7u.toUByte(), erasedSigned)
}

private fun caseNullableScalarLiteralEquality() {
    caseNarrowIntegerBoxes()
    println("[wasm_int_array_nullable_endpoints]")
    println(intArrayOf().firstOrNull() == null)
    println(intArrayOf().lastOrNull() == null)
    println(intArrayOf().singleOrNull() == null)
    println(intArrayOf(0).firstOrNull() == 0)
    println(intArrayOf(0).lastOrNull() == 0)
    println(intArrayOf(0).singleOrNull() == 0)
    println(intArrayOf(Int.MIN_VALUE).singleOrNull() == Int.MIN_VALUE)
    println(intArrayOf(0, Int.MAX_VALUE).firstOrNull() == 0)
    println(intArrayOf(0, Int.MAX_VALUE).lastOrNull() == Int.MAX_VALUE)
    println(intArrayOf(0, Int.MAX_VALUE).singleOrNull() == null)
    println(intArrayOf(0, Int.MIN_VALUE).lastOrNull() == Int.MIN_VALUE)

    println("[wasm_long_array_nullable_endpoints]")
    println(longArrayOf().firstOrNull() == null)
    println(longArrayOf().lastOrNull() == null)
    println(longArrayOf().singleOrNull() == null)
    println(longArrayOf(0L).firstOrNull() == 0L)
    println(longArrayOf(0L).lastOrNull() == 0L)
    println(longArrayOf(0L).singleOrNull() == 0L)
    val endpointMin = longArrayOf(Long.MIN_VALUE).singleOrNull()
    println(endpointMin != null && endpointMin == Long.MIN_VALUE)
    val firstMin = longArrayOf(Long.MIN_VALUE, 0L).firstOrNull()
    println(firstMin != null && firstMin == Long.MIN_VALUE)
    val lastMin = longArrayOf(0L, Long.MIN_VALUE).lastOrNull()
    println(lastMin != null && lastMin == Long.MIN_VALUE)
    println(longArrayOf(0L, Long.MAX_VALUE).lastOrNull() == Long.MAX_VALUE)
    println(longArrayOf(0L, Long.MAX_VALUE).singleOrNull() == null)
    println(longArrayOf(4294967296L, -4294967296L).firstOrNull() == 4294967296L)
    println(longArrayOf(4294967296L, -4294967296L).lastOrNull() == -4294967296L)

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

    println("[wasm_nullable_int_radix]")
    println("10".toIntOrNull(2) == 2)
    println("FF".toIntOrNull(16) == 255)
    println("z".toIntOrNull(36) == 35)
    println("Ａｆ".toIntOrNull(16) == 175)
    println("١٢".toIntOrNull(8) == 10)
    println("0".toIntOrNull(2) == 0)
    println("-80000000".toIntOrNull(16) == Int.MIN_VALUE)
    println("7fffffff".toIntOrNull(16) == Int.MAX_VALUE)
    println("80000000".toIntOrNull(16) == null)
    println("-80000001".toIntOrNull(16) == null)
    println("2".toIntOrNull(2) == null)
    println("+".toIntOrNull(16) == null)
    println("𝟙".toIntOrNull(16) == null)
    println("١٢".toIntOrNull() == 12)
    for (radix in intArrayOf(-1, 1, 37)) {
        try { println("".toIntOrNull(radix)) }
        catch (e: IllegalArgumentException) { println(e.message) }
    }

    println("[wasm_nullable_long_radix]")
    println("10".toLongOrNull(2) == 2L)
    println("FF".toLongOrNull(16) == 255L)
    println("z".toLongOrNull(36) == 35L)
    println("Ａｆ".toLongOrNull(16) == 175L)
    println("١٢".toLongOrNull(8) == 10L)
    println("0".toLongOrNull(2) == 0L)
    val radixMinimum = "-8000000000000000".toLongOrNull(16)
    println(radixMinimum == null)
    println(radixMinimum == Long.MIN_VALUE)
    println((radixMinimum ?: 42L) == Long.MIN_VALUE)
    println("7fffffffffffffff".toLongOrNull(16) == Long.MAX_VALUE)
    println("8000000000000000".toLongOrNull(16) == null)
    println("-8000000000000001".toLongOrNull(16) == null)
    println("2".toLongOrNull(2) == null)
    println("+".toLongOrNull(16) == null)
    println("𝟙".toLongOrNull(16) == null)
    for (radix in intArrayOf(-1, 1, 37)) {
        try { println("".toLongOrNull(radix)) }
        catch (e: IllegalArgumentException) { println(e.message) }
    }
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

    println("[wasm_int_array_nullable_extrema]")
    println(intArrayOf().minOrNull() == null)
    println(intArrayOf().maxOrNull() == null)
    println(intArrayOf(0).minOrNull() == 0)
    println(intArrayOf(0).maxOrNull() == 0)
    println(intArrayOf(0, Int.MIN_VALUE, Int.MAX_VALUE).minOrNull() == Int.MIN_VALUE)
    println(intArrayOf(0, Int.MIN_VALUE, Int.MAX_VALUE).maxOrNull() == Int.MAX_VALUE)
    println(intArrayOf(-3, -1, -7, -1).minOrNull() == -7)
    println(intArrayOf(-3, -1, -7, -1).maxOrNull() == -1)
    println(intArrayOf(0, 5, 5, 2).minOrNull() == 0)
    println(intArrayOf(0, 5, 5, 2).maxOrNull() == 5)

    println("[wasm_long_array_nullable_extrema]")
    println(longArrayOf().minOrNull() == null)
    println(longArrayOf().maxOrNull() == null)
    println(longArrayOf(0L).minOrNull() == 0L)
    println(longArrayOf(0L).maxOrNull() == 0L)
    val smallest = longArrayOf(0L, Long.MIN_VALUE, Long.MAX_VALUE).minOrNull()
    println(smallest != null && smallest == Long.MIN_VALUE)
    println(longArrayOf(0L, Long.MIN_VALUE, Long.MAX_VALUE).maxOrNull() == Long.MAX_VALUE)
    val onlySmallest = longArrayOf(Long.MIN_VALUE).maxOrNull()
    println(onlySmallest != null && onlySmallest == Long.MIN_VALUE)
    println(longArrayOf(0L, 4294967296L, -4294967296L).minOrNull() == -4294967296L)
    println(longArrayOf(0L, 4294967296L, -4294967296L).maxOrNull() == 4294967296L)
}

private fun caseHypot() {
    println("[floating_hypot]")
    for (a in doubleArrayOf(0.0, -0.0, 3.0, -3.0, 4.0, 1.0e300, 1.0e-300, Double.MIN_VALUE, Double.MAX_VALUE, Double.POSITIVE_INFINITY, Double.NaN)) {
        for (b in doubleArrayOf(0.0, 4.0, -4.0, 1.0e300, 1.0e-300, Double.MIN_VALUE, Double.MAX_VALUE, Double.POSITIVE_INFINITY, Double.NaN)) {
            println(hypot(a, b).toBits())
        }
    }
    for (a in floatArrayOf(0.0f, -0.0f, 3.0f, -3.0f, 4.0f, Float.MIN_VALUE, Float.MAX_VALUE, Float.POSITIVE_INFINITY, Float.NaN)) {
        for (b in floatArrayOf(0.0f, 4.0f, -4.0f, Float.MIN_VALUE, Float.MAX_VALUE, Float.POSITIVE_INFINITY, Float.NaN)) {
            println(hypot(a, b).toBits())
        }
    }
}

private fun printShifts(value: Int, count: Int) {
    println(value shl count)
    println(value shr count)
    println(value ushr count)
}

private fun printIntegerRounding(value: Double) {
    println(value.roundToInt())
    println(value.roundToLong())
}
private fun printIntegerRounding(value: Float) {
    println(value.roundToInt())
    println(value.roundToLong())
}
private fun printNaNFailure(value: Double) {
    try { println(value.roundToInt()) } catch (e: IllegalArgumentException) { println(e.message ?: "") }
    try { println(value.roundToLong()) } catch (e: IllegalArgumentException) { println(e.message ?: "") }
}
private fun printNaNFailure(value: Float) {
    try { println(value.roundToInt()) } catch (e: IllegalArgumentException) { println(e.message ?: "") }
    try { println(value.roundToLong()) } catch (e: IllegalArgumentException) { println(e.message ?: "") }
}
private fun caseIntegerRoundingABI() {
    println("[integer_rounding_abi]")
    printIntegerRounding(0.49999999999999994)
    printIntegerRounding(-0.5000000000000001)
    printIntegerRounding(2.5)
    printIntegerRounding(-2.5)
    printIntegerRounding(2147483647.5)
    printIntegerRounding(-2147483648.6)
    printIntegerRounding(9223372036854774784.0)
    printIntegerRounding(1.0 / 0.0)
    printIntegerRounding(-1.0 / 0.0)
    printIntegerRounding(-0.0)
    printIntegerRounding(0.49999997f)
    printIntegerRounding(2.5f)
    printIntegerRounding(-2.5f)
    printIntegerRounding(2147483648.0f)
    printIntegerRounding(-1.0f / 0.0f)
    printNaNFailure(0.0 / 0.0)
    printNaNFailure(0.0f / 0.0f)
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
    caseRepeatedObjectDispatch()

    println("[wasm_iterable_int_sum]")
    val emptyInts: Iterable<Int> = emptyList<Int>()
    println(emptyInts.sum() == 0)
    println(listOf(Int.MAX_VALUE, 1).sum() == Int.MIN_VALUE)
    println(listOf(Int.MIN_VALUE, -1).sum() == Int.MAX_VALUE)
    println(listOf(Int.MAX_VALUE, Int.MAX_VALUE, 2).sum() == 0)
    println(emptyList<Byte>().sum() == 0)
    println(listOf<Byte>(-128, 127, 1).sum() == 0)
    println(emptyList<Short>().sum() == 0)
    println(listOf<Short>(-32768, 32767, 1).sum() == 0)
    println(emptyList<Long>().sum() == 0L)
    println(listOf(Int.MAX_VALUE.toLong(), 1L).sum() == 2147483648L)
    val throwingInts: Iterable<Int> = object : Iterable<Int> {
        override fun iterator(): Iterator<Int> = object : Iterator<Int> {
            private var used = false
            override fun hasNext(): Boolean = !used
            override fun next(): Int {
                used = true
                throw IllegalStateException("int sum callback")
            }
        }
    }
    try { println(throwingInts.sum()) }
    catch (e: IllegalStateException) { println(e.message) }
}

private fun printShifts(value: Long, count: Int) {
    println(value shl count)
    println(value shr count)
    println(value ushr count)
}

private fun caseLongProgressionStepABI() {
    val uintRangeSum = (4294967294u..UInt.MAX_VALUE).sum()
    println(uintRangeSum == 4294967293u)
    println(uintRangeSum.toLong() == 4294967293L)
    println((2147483647u..2147483649u).sum() == 2147483648u)
    println(((4294967291u..UInt.MAX_VALUE) step 2).sum() == 4294967287u)
    println(((UInt.MAX_VALUE downTo 4294967291u) step 2).sum() == 4294967287u)
    println((UInt.MAX_VALUE..4294967294u).sum() == 0u)
    println((0u..3u).sum() == 6u)
    println((4L..12L).step)
    val boundedAscendingList = ((4L..12L) step 3L).toList()
    val boundedDescendingList = ((9L downTo 1L) step 4L).toList()
    println(boundedAscendingList.size)
    println(boundedAscendingList[0])
    println(boundedAscendingList[2])
    println(boundedDescendingList.size)
    println(boundedDescendingList[0])
    println(boundedDescendingList[2])
    println((4L..3L).toList().size)
    println(((4L..12L) step 3L).step)
    println(((12L downTo 4L) step 3L).step)
    val firstRange: Any = Long.MIN_VALUE..Long.MAX_VALUE
    val equalRange: Any = Long.MIN_VALUE..Long.MAX_VALUE
    val differentRange: Any = -4294967296L..Long.MAX_VALUE
    val emptyLongRange: Any = 3L..1L
    val otherEmptyLongRange: Any = 0L until Long.MIN_VALUE
    println(firstRange == equalRange)
    println(firstRange != differentRange)
    println(emptyLongRange == otherEmptyLongRange)
    println(emptyLongRange != firstRange)
    val smallLongRange: Any = 1L..3L
    println(smallLongRange == (1..3))
    println(smallLongRange == ((1L..3L) step 1L))
    println(firstRange.hashCode())
    println(equalRange.hashCode())
    println(differentRange.hashCode())
    println(emptyLongRange.hashCode())
    val largeRange: Any = 4294967297L..4294967299L
    println(largeRange.hashCode())
    println(listOf(firstRange).contains(equalRange))
    println(((0L..9000000000L) step 3000000000L).step)
    println(((9000000000L downTo 0L) step 3000000000L).step)
    val ascending = ((Long.MIN_VALUE..Long.MAX_VALUE) step Long.MAX_VALUE).toList()
    println(ascending.size)
    for (value in ascending) println(value)
    val descending = ((Long.MAX_VALUE downTo Long.MIN_VALUE) step Long.MAX_VALUE).toList()
    println(descending.size)
    for (value in descending) println(value)
}

private fun caseLongShiftABI() {
    caseLongProgressionStepABI()
    println("[long_shift_abi]")
    printShifts(-5L, 0)
    printShifts(-5L, 64)
    printShifts(-5L, 65)
    printShifts(1L, -1)
    printShifts(4294967296L, 32)
    printShifts(Long.MIN_VALUE, 1)
    printShifts(Long.MIN_VALUE, 63)
}

private fun printIntFloorPair(a: Int, b: Int) {
    println(a.floorDiv(b))
    println(a.mod(b))
}
private fun printLongFloorPair(a: Long, b: Long) {
    println(a.floorDiv(b))
    println(a.mod(b))
}
private fun catchFloorZero(zero: Int) {
    try {
        println((-7).floorDiv(zero))
    } catch (e: ArithmeticException) {
        println(e.message ?: "missing")
    }
    try {
        println((-4294967297L).mod(zero.toLong()))
    } catch (e: ArithmeticException) {
        println(e.message ?: "missing")
    }
}

private fun printLongDivRemPair(left: Long, right: Long) {
    println(left / right)
    println(left % right)
}

private fun caseSignedFloorDivModABI() {
    println("[signed_floor_divmod_abi]")
    printLongDivRemPair(Long.MIN_VALUE, -1L)
    printLongDivRemPair(Long.MIN_VALUE, 1L)
    printLongDivRemPair(Long.MIN_VALUE + 1L, -1L)
    printLongDivRemPair(-7L, 3L)
    printLongDivRemPair(7L, -3L)
    printIntFloorPair(-7, 3)
    printIntFloorPair(7, -3)
    printIntFloorPair(-7, -3)
    printIntFloorPair(6, -3)
    printIntFloorPair(-2147483647 - 1, -1)
    printLongFloorPair(-4294967297L, 2L)
    printLongFloorPair(4294967297L, -2L)
    printLongFloorPair(-4294967297L, -2L)
    printLongFloorPair(-9223372036854775807L - 1L, -1L)
    catchFloorZero(0)
    catchSignedDivRemZero(0)
}

private fun catchSignedDivRemZero(zero: Int) {
    try {
        println((-7L) / zero.toLong())
    } catch (e: ArithmeticException) {
        println(e.message ?: "missing")
    }
    try {
        println((-7L) % zero.toLong())
    } catch (e: ArithmeticException) {
        println(e.message ?: "missing")
    }
    try {
        println((-7) / zero)
    } catch (e: ArithmeticException) {
        println(e.message ?: "missing")
    }
    try {
        println((-7) % zero)
    } catch (e: ArithmeticException) {
        println(e.message ?: "missing")
    }
}

private fun printNeighbors(bits: Int) {
    val value = Float.fromBits(bits)
    println(value.nextUp().toRawBits())
    println(value.nextDown().toRawBits())
}

private fun sqrtDouble(value: Double): Long = kotlin.math.sqrt(value).toRawBits()
private fun sqrtFloat(value: Float): Int = kotlin.math.sqrt(value).toRawBits()

private fun caseSquareRootABI() {
    println("[square_root_abi]")
    println(sqrtDouble(2.0))
    println(sqrtDouble(81.0))
    println(sqrtDouble(4.9e-324))
    println(sqrtDouble(1.0 / 0.0))
    println(sqrtDouble(-0.0))
    println(kotlin.math.sqrt(-1.0).isNaN())
    println(kotlin.math.sqrt(0.0 / 0.0).isNaN())
    println(sqrtFloat(2.0f))
    println(sqrtFloat(1.4e-45f))
    println(sqrtFloat(-0.0f))
    println(kotlin.math.sqrt(-1.0f).isNaN())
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

    println("[wasm_iterable_float_sum]")
    val emptyFloats: Iterable<Float> = emptyList<Float>()
    println(emptyFloats.sum().toRawBits() == 0.0f.toRawBits())
    println(listOf(1.5f, 2.25f, -0.5f).sum().toRawBits() == 3.25f.toRawBits())
    println(listOf(16777216.0f, 1.0f, -16777216.0f).sum().toRawBits() == 0.0f.toRawBits())
    println(listOf(-0.0f).sum().toRawBits() == 0.0f.toRawBits())
    println(listOf(Float.MAX_VALUE, Float.MAX_VALUE).sum() == Float.POSITIVE_INFINITY)
    println(listOf(Float.MIN_VALUE, Float.MIN_VALUE).sum().toRawBits() == Float.fromBits(2).toRawBits())
    println(listOf(Float.NaN, 1.0f).sum().isNaN())
    val throwingFloats: Iterable<Float> = object : Iterable<Float> {
        override fun iterator(): Iterator<Float> = object : Iterator<Float> {
            private var used = false
            override fun hasNext(): Boolean = !used
            override fun next(): Float {
                used = true
                throw IllegalStateException("float sum callback")
            }
        }
    }
    try { println(throwingFloats.sum()) }
    catch (e: IllegalStateException) { println(e.message) }
}

private fun xorInt(left: Int, right: Int): Int = left xor right
private fun xorLong(left: Long, right: Long): Long = left xor right
private fun xorUInt(left: UInt, right: UInt): Long = (left xor right).toLong()
private fun xorULongHigh(left: ULong, right: ULong): Boolean =
    (left xor right) > 9223372036854775807UL
private fun xorBoolean(left: Boolean, right: Boolean): Boolean = left xor right

private fun caseBitwiseXorABI() {
    println("[bitwise_xor_abi]")
    println(xorInt(-1, 1))
    println(xorInt(-2147483647 - 1, 1))
    println(xorLong(4294967296L, 1L))
    println(xorLong(-9223372036854775807L - 1L, 1L))
    println(xorUInt(2147483648u, 1u))
    println(xorUInt(4294967295u, 4294967295u))
    val highUIntSum = uintArrayOf(2147483647u, 1u).sum()
    println(highUIntSum == 2147483648u)
    println(highUIntSum.toLong() == 2147483648L)
    println(uintArrayOf(UInt.MAX_VALUE, 1u).sum() == 0u)
    println(uintArrayOf(UInt.MAX_VALUE, UInt.MAX_VALUE).sum().toLong() == 4294967294L)
    println(uintArrayOf().sum() == 0u)
    println(uintArrayOf(0u, 1u, 2u).sum() == 3u)
    println(xorULongHigh(9223372036854775808UL, 1UL))
    println(xorULongHigh(9223372036854775808UL, 9223372036854775808UL))
    val highULongSum = ulongArrayOf(Long.MAX_VALUE.toULong(), 1uL).sum()
    println(highULongSum == 9223372036854775808uL)
    println(highULongSum.toLong() == Long.MIN_VALUE)
    println(ulongArrayOf(ULong.MAX_VALUE, 1uL).sum() == 0uL)
    println(ulongArrayOf(ULong.MAX_VALUE, ULong.MAX_VALUE).sum().toLong() == -2L)
    println(ulongArrayOf().sum() == 0uL)
    println(ulongArrayOf(0uL, 1uL, 2uL).sum() == 3uL)
    println(xorBoolean(false, false))
    println(xorBoolean(false, true))
    println(xorBoolean(true, false))
    println(xorBoolean(true, true))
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

private fun intInv(value: Int): Int = value.inv()
private fun longInv(value: Long): Long = value.inv()
private fun uintInv(value: UInt): Long = value.inv().toLong()
private fun ulongHighInv(value: ULong): Boolean = value.inv() > 9223372036854775807UL

private fun caseBitwiseComplementABI() {
    println("[bitwise_complement_abi]")
    println(intInv(0))
    println(intInv(-1))
    println(intInv(-2147483647 - 1))
    println(longInv(4294967296L))
    println(longInv(-9223372036854775807L - 1L))
    println(uintInv(0u))
    println(uintInv(2147483648u))
    println(ulongHighInv(0UL))
    println(ulongHighInv(18446744073709551615UL))
}

private fun caseDoubleAdjacentValues() {
    caseIntegerRoundingABI()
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

private fun invertMember(value: Boolean): Boolean = value.not()
private fun invertOperator(value: Boolean): Boolean = !value
private fun compareInverse(left: Int, right: Int): Boolean = !(left < right)
private fun doubleInverse(value: Boolean): Boolean = !value.not()

private fun caseBooleanNotABI() {
    println("[boolean_not_abi]")
    println(invertMember(false))
    println(invertMember(true))
    println(invertOperator(false))
    println(invertOperator(true))
    println(compareInverse(1, 2))
    println(compareInverse(2, 1))
    println(doubleInverse(false))
    println(doubleInverse(true))
    println(if (invertOperator(false)) 22 else 11)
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

private fun caseMathScalb() {
    println("[floating_scalb]")
    for (value in doubleArrayOf(0.0, -0.0, Double.MIN_VALUE, -Double.MIN_VALUE,
        Double.fromBits(3L), Double.fromBits(5L), Double.fromBits(0x0010_0000_0000_0000L),
        Double.fromBits(0x0010_0000_0000_0001L), 1.0, -1.5, Double.MAX_VALUE,
        -Double.MAX_VALUE, Double.POSITIVE_INFINITY, Double.NEGATIVE_INFINITY, Double.NaN)) {
        for (scale in intArrayOf(Int.MIN_VALUE, -2098, -1075, -1074, -1023, -1022, -54, -2, -1, 0, 1, 2, 52, 1023, 1024, 2098, Int.MAX_VALUE)) {
            println(java.lang.Math.scalb(value, scale).toBits())
        }
    }
    for (value in floatArrayOf(0.0f, -0.0f, Float.MIN_VALUE, -Float.MIN_VALUE,
        Float.fromBits(3), Float.fromBits(5), Float.fromBits(0x0080_0000),
        Float.fromBits(0x0080_0001), 1.0f, -1.5f, Float.MAX_VALUE,
        -Float.MAX_VALUE, Float.POSITIVE_INFINITY, Float.NEGATIVE_INFINITY, Float.NaN)) {
        for (scale in intArrayOf(Int.MIN_VALUE, -278, -150, -149, -127, -126, -25, -2, -1, 0, 1, 2, 23, 127, 128, 278, Int.MAX_VALUE)) {
            println(java.lang.Math.scalb(value, scale).toBits())
        }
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

private fun compareTypedChar(a: Char, b: Char): Int = a.compareTo(b)
private fun charCompareOperand(marker: Int, value: Char): Char { println(marker); return value }
private fun charCompareRow(a: Char) {
    println(compareTypedChar(a, Char.MIN_VALUE))
    println(compareTypedChar(a, 'a'))
    println(compareTypedChar(a, 'z'))
    println(compareTypedChar(a, '\u7FFF'))
    println(compareTypedChar(a, '\u8000'))
    println(compareTypedChar(a, '\uD800'))
    println(compareTypedChar(a, '\uDFFF'))
    println(compareTypedChar(a, Char.MAX_VALUE))
}
private fun caseStaticCharCompare() {
    println("[static_char_compare]")
    println(charCompareOperand(301, 'z').compareTo(charCompareOperand(302, 'a')))
    charCompareRow(Char.MIN_VALUE)
    charCompareRow('a')
    charCompareRow('z')
    charCompareRow('\u7FFF')
    charCompareRow('\u8000')
    charCompareRow('\uD800')
    charCompareRow('\uDFFF')
    charCompareRow(Char.MAX_VALUE)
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
    val renderedUInt = 8192u
    println(renderedUInt.toString())
    println("uint=$renderedUInt")
    println(UInt.MIN_VALUE.toString())
    println(2147483648u.toString())
    println(UInt.MAX_VALUE.toString())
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
    val fpA = Float.fromBits(0x8000_0000.toInt())
    val fpB = Float.fromBits(0)
    println(fpA == fpB)
    println(fpA != fpB)
    println(fpA < fpB)
    println(fpA <= fpB)
    println(fpA > fpB)
    println(fpA >= fpB)
    val dpA = Double.fromBits(0x7FF8_0000_0000_0001L)
    val dpB = Double.fromBits(0x3FF0_0000_0000_0000L)
    println(dpA == dpB)
    println(dpA != dpB)
    println(dpA < dpB)
    println(dpA <= dpB)
    println(dpA > dpB)
    println(dpA >= dpB)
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
    val rawShort = 8192.toShort()
    val rawUShort = 8192.toUShort()
    val rawChar = 8192.toChar()
    println(rawShort.toString())
    println("short=$rawShort")
    println(rawUShort.toString())
    println("ushort=$rawUShort")
    println(rawChar.toString()[0].code)
    println("char=$rawChar"[5].code)
    println(Short.MIN_VALUE.toString())
    println(UShort.MAX_VALUE.toString())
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

    fun signedUnsignedLexicalSame() {
        fun Int.toUInt(): UInt = 7u
        fun Int?.toUInt(): UInt = 9u
        fun Int.implicit(): UInt = toUInt()
        fun generic(x: Int): String {
            fun <T> Int.toUInt(): String = "generic-int"
            return x.toUInt<String>()
        }
        val x = -13
        val present: Int? = x
        val absent: Int? = null
        val reference: () -> UInt = x::toUInt
        println("${x.toUInt()}|${present?.toUInt()}|${absent?.toUInt()}|${x.implicit()}|${reference()}|${present.toUInt()}|${absent.toUInt()}|${generic(x)}")
    }
    fun signedUnsignedLexicalDifferent() {
        fun Long.toULong(): String = "long"
        fun Long?.toULong(): String = "nullable-long"
        fun Long.implicit(): String = toULong()
        fun generic(x: Long): String {
            fun <T> Long.toULong(): String = "generic-long"
            return x.toULong<String>()
        }
        val x = -13L
        val present: Long? = x
        val absent: Long? = null
        val reference: () -> String = x::toULong
        println("${x.toULong()}|${present?.toULong()}|${absent?.toULong()}|${x.implicit()}|${reference()}|${present.toULong()}|${absent.toULong()}|${generic(x)}")
    }
    println("[signed_unsigned_lexical_conversion]")
    signedUnsignedLexicalSame()
    signedUnsignedLexicalDifferent()
}

private fun caseNextTowards() {
    println("[floating_next_towards]")
    for (a in doubleArrayOf(0.0, -0.0, Double.MIN_VALUE, -Double.MIN_VALUE, 1.0, -1.0, Double.MAX_VALUE, -Double.MAX_VALUE, Double.POSITIVE_INFINITY, Double.NEGATIVE_INFINITY, Double.NaN)) {
        for (b in doubleArrayOf(-1.0, -0.0, 0.0, 1.0, Double.POSITIVE_INFINITY, Double.NaN)) {
            println(a.nextTowards(b).toBits())
        }
    }
    for (a in floatArrayOf(0.0f, -0.0f, Float.MIN_VALUE, -Float.MIN_VALUE, 1.0f, -1.0f, Float.MAX_VALUE, -Float.MAX_VALUE, Float.POSITIVE_INFINITY, Float.NEGATIVE_INFINITY, Float.NaN)) {
        for (b in floatArrayOf(-1.0f, -0.0f, 0.0f, 1.0f, Float.POSITIVE_INFINITY, Float.NaN)) {
            println(a.nextTowards(b).toBits())
        }
    }
}

private fun printBuilderChars(chars: CharArray) {
    for (character in chars) {
        println(when (character) {
            '\u0000' -> 0
            'β' -> 946
            'z' -> 122
            'x' -> 120
            else -> -1
        })
    }
}

private fun caseCheckedArrayGetBounds() {
    println("[wasm_checked_array_get_bounds]")
    val generic = arrayOf("a", "b")
    val ints = intArrayOf(11, 22)
    for (index in intArrayOf(-1, 2, Int.MAX_VALUE)) {
        try { println(generic[index]) } catch (e: ArrayIndexOutOfBoundsException) { println(e.message) }
        try { println(ints[index]) } catch (e: ArrayIndexOutOfBoundsException) { println(e.message) }
    }
    println(generic[0] == "a" && generic[1] == "b")
    println(ints[0] == 11 && ints[1] == 22)
    generic[1] = "ok"
    ints[1] = 33
    println(generic[1] == "ok")
    println(ints[1] == 33)
    val empty = IntArray(0)
    try { println(empty[0]) } catch (e: ArrayIndexOutOfBoundsException) { println(e.message) }
}

private fun caseCharArrayBulkCopyABI() {
    println("[chararray_bulk_copy_abi]")
    val builder = StringBuilder()
    builder.append('a')
    builder.append('β')
    builder.append('z')
    val target = CharArray(4)
    builder.toCharArray(target, 1, 1, 3)
    printBuilderChars(target)
    val insertion = CharArray(1)
    insertion[0] = 'x'
    builder.insertRange(1, insertion, 0, 1)
    builder.deleteAt(0)
    val overlapping = CharArray(3)
    builder.toCharArray(overlapping, 0, 0, 3)
    printBuilderChars(overlapping)
    builder.toCharArray(target, 4, 0, 0)
    printBuilderChars(target)

    println("[wasm_array_of_nulls_negative_size]")
    for (size in intArrayOf(-1, -2, Int.MIN_VALUE)) {
        try { println(arrayOfNulls<String>(size).size) }
        catch (e: NegativeArraySizeException) { println(e.message) }
    }
    println(arrayOfNulls<String>(0).size)
    val nullable = arrayOfNulls<String>(2)
    println(nullable.size == 2)
    println(nullable[0] == null && nullable[1] == null)
    nullable[0] = "ok"
    println(nullable[0] == "ok" && nullable[1] == null)
}

private fun mixedByteOperand(marker: Int, value: Byte): Byte { println(marker); return value }
private fun mixedShortOperand(marker: Int, value: Short): Short { println(marker); return value }
private fun mixedIntOperand(marker: Int, value: Int): Int { println(marker); return value }
private fun mixedLongOperand(marker: Int, value: Long): Long { println(marker); return value }
private fun mixedByteShortCompare(a: Byte, b: Short): Int = a.compareTo(b)
private fun mixedByteShortRow(a: Byte) {
    println(mixedByteShortCompare(a, Short.MIN_VALUE))
    println(mixedByteShortCompare(a, (-1).toShort()))
    println(mixedByteShortCompare(a, 0.toShort()))
    println(mixedByteShortCompare(a, 1.toShort()))
    println(mixedByteShortCompare(a, Short.MAX_VALUE))
}
private fun mixedByteIntCompare(a: Byte, b: Int): Int = a.compareTo(b)
private fun mixedByteIntRow(a: Byte) {
    println(mixedByteIntCompare(a, Int.MIN_VALUE))
    println(mixedByteIntCompare(a, (-1)))
    println(mixedByteIntCompare(a, 0))
    println(mixedByteIntCompare(a, 1))
    println(mixedByteIntCompare(a, Int.MAX_VALUE))
}
private fun mixedByteLongCompare(a: Byte, b: Long): Int = a.compareTo(b)
private fun mixedByteLongRow(a: Byte) {
    println(mixedByteLongCompare(a, Long.MIN_VALUE))
    println(mixedByteLongCompare(a, (-1).toLong()))
    println(mixedByteLongCompare(a, 0.toLong()))
    println(mixedByteLongCompare(a, 1.toLong()))
    println(mixedByteLongCompare(a, Long.MAX_VALUE))
}
private fun mixedShortByteCompare(a: Short, b: Byte): Int = a.compareTo(b)
private fun mixedShortByteRow(a: Short) {
    println(mixedShortByteCompare(a, Byte.MIN_VALUE))
    println(mixedShortByteCompare(a, (-1).toByte()))
    println(mixedShortByteCompare(a, 0.toByte()))
    println(mixedShortByteCompare(a, 1.toByte()))
    println(mixedShortByteCompare(a, Byte.MAX_VALUE))
}
private fun mixedShortIntCompare(a: Short, b: Int): Int = a.compareTo(b)
private fun mixedShortIntRow(a: Short) {
    println(mixedShortIntCompare(a, Int.MIN_VALUE))
    println(mixedShortIntCompare(a, (-1)))
    println(mixedShortIntCompare(a, 0))
    println(mixedShortIntCompare(a, 1))
    println(mixedShortIntCompare(a, Int.MAX_VALUE))
}
private fun mixedShortLongCompare(a: Short, b: Long): Int = a.compareTo(b)
private fun mixedShortLongRow(a: Short) {
    println(mixedShortLongCompare(a, Long.MIN_VALUE))
    println(mixedShortLongCompare(a, (-1).toLong()))
    println(mixedShortLongCompare(a, 0.toLong()))
    println(mixedShortLongCompare(a, 1.toLong()))
    println(mixedShortLongCompare(a, Long.MAX_VALUE))
}
private fun mixedIntByteCompare(a: Int, b: Byte): Int = a.compareTo(b)
private fun mixedIntByteRow(a: Int) {
    println(mixedIntByteCompare(a, Byte.MIN_VALUE))
    println(mixedIntByteCompare(a, (-1).toByte()))
    println(mixedIntByteCompare(a, 0.toByte()))
    println(mixedIntByteCompare(a, 1.toByte()))
    println(mixedIntByteCompare(a, Byte.MAX_VALUE))
}
private fun mixedIntShortCompare(a: Int, b: Short): Int = a.compareTo(b)
private fun mixedIntShortRow(a: Int) {
    println(mixedIntShortCompare(a, Short.MIN_VALUE))
    println(mixedIntShortCompare(a, (-1).toShort()))
    println(mixedIntShortCompare(a, 0.toShort()))
    println(mixedIntShortCompare(a, 1.toShort()))
    println(mixedIntShortCompare(a, Short.MAX_VALUE))
}
private fun mixedIntLongCompare(a: Int, b: Long): Int = a.compareTo(b)
private fun mixedIntLongRow(a: Int) {
    println(mixedIntLongCompare(a, Long.MIN_VALUE))
    println(mixedIntLongCompare(a, (-1).toLong()))
    println(mixedIntLongCompare(a, 0.toLong()))
    println(mixedIntLongCompare(a, 1.toLong()))
    println(mixedIntLongCompare(a, Long.MAX_VALUE))
}
private fun mixedLongByteCompare(a: Long, b: Byte): Int = a.compareTo(b)
private fun mixedLongByteRow(a: Long) {
    println(mixedLongByteCompare(a, Byte.MIN_VALUE))
    println(mixedLongByteCompare(a, (-1).toByte()))
    println(mixedLongByteCompare(a, 0.toByte()))
    println(mixedLongByteCompare(a, 1.toByte()))
    println(mixedLongByteCompare(a, Byte.MAX_VALUE))
}
private fun mixedLongShortCompare(a: Long, b: Short): Int = a.compareTo(b)
private fun mixedLongShortRow(a: Long) {
    println(mixedLongShortCompare(a, Short.MIN_VALUE))
    println(mixedLongShortCompare(a, (-1).toShort()))
    println(mixedLongShortCompare(a, 0.toShort()))
    println(mixedLongShortCompare(a, 1.toShort()))
    println(mixedLongShortCompare(a, Short.MAX_VALUE))
}
private fun mixedLongIntCompare(a: Long, b: Int): Int = a.compareTo(b)
private fun mixedLongIntRow(a: Long) {
    println(mixedLongIntCompare(a, Int.MIN_VALUE))
    println(mixedLongIntCompare(a, (-1)))
    println(mixedLongIntCompare(a, 0))
    println(mixedLongIntCompare(a, 1))
    println(mixedLongIntCompare(a, Int.MAX_VALUE))
}
private fun caseStaticMixedSignedCompare() {
    println("[static_mixed_signed_compare]")
    println(mixedByteOperand(401, Byte.MIN_VALUE).compareTo(mixedShortOperand(402, Short.MAX_VALUE)))
    mixedByteShortRow(Byte.MIN_VALUE)
    mixedByteShortRow((-1).toByte())
    mixedByteShortRow(0.toByte())
    mixedByteShortRow(1.toByte())
    mixedByteShortRow(Byte.MAX_VALUE)
    println(mixedByteOperand(403, Byte.MIN_VALUE).compareTo(mixedIntOperand(404, Int.MAX_VALUE)))
    mixedByteIntRow(Byte.MIN_VALUE)
    mixedByteIntRow((-1).toByte())
    mixedByteIntRow(0.toByte())
    mixedByteIntRow(1.toByte())
    mixedByteIntRow(Byte.MAX_VALUE)
    println(mixedByteOperand(405, Byte.MIN_VALUE).compareTo(mixedLongOperand(406, Long.MAX_VALUE)))
    mixedByteLongRow(Byte.MIN_VALUE)
    mixedByteLongRow((-1).toByte())
    mixedByteLongRow(0.toByte())
    mixedByteLongRow(1.toByte())
    mixedByteLongRow(Byte.MAX_VALUE)
    println(mixedShortOperand(407, Short.MIN_VALUE).compareTo(mixedByteOperand(408, Byte.MAX_VALUE)))
    mixedShortByteRow(Short.MIN_VALUE)
    mixedShortByteRow((-1).toShort())
    mixedShortByteRow(0.toShort())
    mixedShortByteRow(1.toShort())
    mixedShortByteRow(Short.MAX_VALUE)
    println(mixedShortOperand(409, Short.MIN_VALUE).compareTo(mixedIntOperand(410, Int.MAX_VALUE)))
    mixedShortIntRow(Short.MIN_VALUE)
    mixedShortIntRow((-1).toShort())
    mixedShortIntRow(0.toShort())
    mixedShortIntRow(1.toShort())
    mixedShortIntRow(Short.MAX_VALUE)
    println(mixedShortOperand(411, Short.MIN_VALUE).compareTo(mixedLongOperand(412, Long.MAX_VALUE)))
    mixedShortLongRow(Short.MIN_VALUE)
    mixedShortLongRow((-1).toShort())
    mixedShortLongRow(0.toShort())
    mixedShortLongRow(1.toShort())
    mixedShortLongRow(Short.MAX_VALUE)
    println(mixedIntOperand(413, Int.MIN_VALUE).compareTo(mixedByteOperand(414, Byte.MAX_VALUE)))
    mixedIntByteRow(Int.MIN_VALUE)
    mixedIntByteRow((-1))
    mixedIntByteRow(0)
    mixedIntByteRow(1)
    mixedIntByteRow(Int.MAX_VALUE)
    println(mixedIntOperand(415, Int.MIN_VALUE).compareTo(mixedShortOperand(416, Short.MAX_VALUE)))
    mixedIntShortRow(Int.MIN_VALUE)
    mixedIntShortRow((-1))
    mixedIntShortRow(0)
    mixedIntShortRow(1)
    mixedIntShortRow(Int.MAX_VALUE)
    println(mixedIntOperand(417, Int.MIN_VALUE).compareTo(mixedLongOperand(418, Long.MAX_VALUE)))
    mixedIntLongRow(Int.MIN_VALUE)
    mixedIntLongRow((-1))
    mixedIntLongRow(0)
    mixedIntLongRow(1)
    mixedIntLongRow(Int.MAX_VALUE)
    println(mixedLongOperand(419, Long.MIN_VALUE).compareTo(mixedByteOperand(420, Byte.MAX_VALUE)))
    mixedLongByteRow(Long.MIN_VALUE)
    mixedLongByteRow((-1).toLong())
    mixedLongByteRow(0.toLong())
    mixedLongByteRow(1.toLong())
    mixedLongByteRow(Long.MAX_VALUE)
    println(mixedLongOperand(421, Long.MIN_VALUE).compareTo(mixedShortOperand(422, Short.MAX_VALUE)))
    mixedLongShortRow(Long.MIN_VALUE)
    mixedLongShortRow((-1).toLong())
    mixedLongShortRow(0.toLong())
    mixedLongShortRow(1.toLong())
    mixedLongShortRow(Long.MAX_VALUE)
    println(mixedLongOperand(423, Long.MIN_VALUE).compareTo(mixedIntOperand(424, Int.MAX_VALUE)))
    mixedLongIntRow(Long.MIN_VALUE)
    mixedLongIntRow((-1).toLong())
    mixedLongIntRow(0.toLong())
    mixedLongIntRow(1.toLong())
    mixedLongIntRow(Long.MAX_VALUE)
}

private enum class OrdinalLight { RED, GREEN }
private enum class OrdinalMode { OFF, ON }

private fun values(): Array<OrdinalLight> =
    Array(2) { index -> OrdinalLight.valueOf(if (index == 0) "RED" else "GREEN") }

private fun caseBoxedEnumArrayOrdinals() {
    println("[wasm_checked_array_constructor_negative_size]")
    var initializerCalls = 0
    for (size in intArrayOf(-1, -2, Int.MIN_VALUE)) {
        try { println(IntArray(size).size) }
        catch (e: NegativeArraySizeException) { println(e.message) }
        try { println(IntArray(size) { initializerCalls++; 7 }.size) }
        catch (e: NegativeArraySizeException) { println(e.message) }
        try { println(Array(size) { initializerCalls++; "unexpected" }.size) }
        catch (e: NegativeArraySizeException) { println(e.message) }
    }
    println(initializerCalls)
    println(IntArray(0).size)
    val smallInts = IntArray(2) { index -> initializerCalls++; index + 1 }
    val smallStrings = Array(2) { index -> initializerCalls++; if (index == 0) "a" else "b" }
    println(smallInts[0] == 1 && smallInts[1] == 2)
    println(smallStrings[0] == "a" && smallStrings[1] == "b")
    println(initializerCalls)

    println("[boxed_enum_array_ordinals]")
    val generated = OrdinalLight.values()
    val generic = enumValues<OrdinalLight>()
    val rawConstructor = values()
    val nullableView: Array<out OrdinalLight?> = OrdinalLight.values()
    val nulls = arrayOfNulls<OrdinalLight>(1)
    val projected: Array<out OrdinalMode> = OrdinalMode.values()
    val integers = arrayOf(0, 1)
    println(OrdinalLight.RED.ordinal)
    println(OrdinalLight.valueOf("GREEN").ordinal)
    println(generated[0].ordinal)
    println(generic[1].ordinal)
    println(rawConstructor[0].ordinal)
    println(rawConstructor[1].ordinal)
    println(nullableView[1]?.ordinal ?: -1)
    println(nulls[0]?.ordinal ?: -1)
    println(projected[1].ordinal)
    println(integers[0])
    println(integers[1])
    println(if (generated[1].ordinal == integers[1]) "same one" else "wrong one")
    println(if (generic[0].ordinal == integers[0]) "same zero" else "wrong zero")
}

private fun caseUnicodeDecimalIntegerParsing() {
    println("[wasm_unicode_decimal_integer_parsing]")
    for (text in arrayOf(
        "١٢٣", "１２３", "+１٢३", "-٠", "-٢١٤٧٤٨٣٦٤٨",
        "٢١٤٧٤٨٣٦٤٨", "٩٢٢٣٣٧٢٠٣٦٨٥٤٧٧٥٨٠٧", "٩٢٢٣٣٧٢٠٣٦٨٥٤٧٧٥٨٠٨",
        "²", "Ⅳ", "Ａ", "𝟙"
    )) {
        println(text.toIntOrNull())
        println(text.toLongOrNull())
        try { println(text.toInt()) } catch (e: NumberFormatException) { println("invalid Int") }
        try { println(text.toLong()) } catch (e: NumberFormatException) { println("invalid Long") }
    }
}

private fun runExistingNumericABIDomain() {
    caseLiveMapEntryErasedOperations()
    caseSystemTiming()
    caseUnicodeDecimalIntegerParsing()
    caseBoxedEnumArrayOrdinals()
    println("[wasm_arraylist_get_bounds]")
    val list = arrayListOf(7, 8, 9)
    println(list[1])
    for (index in listOf(-1, list.size)) {
        try {
            println(list[index])
        } catch (e: IndexOutOfBoundsException) {
            println(e.message)
        }
    }
    println("[wasm_arraylist_mutation_bounds]")
    val mutable: MutableList<Int> = list
    for (index in listOf(Int.MIN_VALUE, -1, mutable.size, Int.MAX_VALUE)) {
        try {
            println(mutable.set(index, 42))
        } catch (e: IndexOutOfBoundsException) {
            println(e.message)
        }
        try {
            println(mutable.removeAt(index))
        } catch (e: IndexOutOfBoundsException) {
            println(e.message)
        }
    }
    println(list)
    println(mutable.set(1, 42))
    println(mutable.removeAt(0))
    println(mutable.size)
    println(list)
    caseBooleanNotABI()
    caseNextTowards()
    caseFloatFma()
    caseStaticCharCompare()
    caseStaticMixedSignedCompare()
    caseStaticNarrowCompare()
    val below = Long.MAX_VALUE.toULong() - 1uL
    val above = below + 4uL
    println(0uL in (0uL..ULong.MAX_VALUE))
    println(ULong.MAX_VALUE in (0uL..ULong.MAX_VALUE))
    println(0uL in (ULong.MAX_VALUE..0uL))
    println((below + 2uL) in (below..above))
    println(ULong.MAX_VALUE in (below..above))
    println((below + 2uL) in ((below..above) step 2L))
    println((below + 3uL) in ((below..above) step 2L))
    println((below + 2uL) in ((above downTo below) step 2L))
    println((below + 3uL) in ((above downTo below) step 2L))
    println(-1L in (-2L..2L))
    println(3L in (-2L..2L))
    caseStaticPrimitiveCompare()
    caseMathScalb()
    println(minOf(2.5f, -1.25f).toRawBits())
    println(maxOf(-1.25f, 2.5f).toRawBits())
    println(minOf(-0.0f, 0.0f).toRawBits())
    println(minOf(0.0f, -0.0f).toRawBits())
    println(maxOf(-0.0f, 0.0f).toRawBits())
    println(maxOf(0.0f, -0.0f).toRawBits())
    println(minOf(Float.NaN, 1.0f).isNaN() && minOf(1.0f, Float.NaN).isNaN())
    println(maxOf(Float.NaN, 1.0f).isNaN() && maxOf(1.0f, Float.NaN).isNaN())
    println(minOf(2.5, -1.25).toRawBits())
    println(maxOf(-1.25, 2.5).toRawBits())
    println(minOf(-0.0, 0.0).toRawBits())
    println(minOf(0.0, -0.0).toRawBits())
    println(maxOf(-0.0, 0.0).toRawBits())
    println(maxOf(0.0, -0.0).toRawBits())
    println(minOf(Double.NaN, 1.0).isNaN() && minOf(1.0, Double.NaN).isNaN())
    println(maxOf(Double.NaN, 1.0).isNaN() && maxOf(1.0, Double.NaN).isNaN())
    caseFloatingUlp()
    println("[wasm_nullable_double_negative_zero]")
    for (text in listOf("-0.0", "-0", "-1e-400")) {
        val parsedZero = text.toDoubleOrNull()
        println(parsedZero == null)
        println(parsedZero?.toRawBits() == Long.MIN_VALUE)
        println((parsedZero ?: 1.0).toRawBits() == Long.MIN_VALUE)
    }
    println("0.0".toDoubleOrNull()?.toRawBits() == 0L)
    println("invalid".toDoubleOrNull() == null)
    println("-0.0".toDouble().toRawBits() == Long.MIN_VALUE)
    caseFloatAdjacentValues()
    caseBitwiseXorABI()
    val wrappedIntSum = intArrayOf(Int.MAX_VALUE, 1).sum()
    println(wrappedIntSum == Int.MIN_VALUE)
    println(wrappedIntSum < 0)
    val wrappedNegativeIntSum = intArrayOf(Int.MIN_VALUE, -1).sum()
    println(wrappedNegativeIntSum == Int.MAX_VALUE)
    println(wrappedNegativeIntSum > 0)
    println(intArrayOf().sum() == 0)
    println(shortArrayOf(32767, -32768, 1).sum() == 0)
    println(byteArrayOf(-128, 127, 1).sum() == 0)
    println(longArrayOf(Int.MAX_VALUE.toLong(), 1L).sum() == 2147483648L)
    println(longArrayOf(Long.MAX_VALUE, 1L).sum() == Long.MIN_VALUE)
    caseFloatSignalingNaNPayload()
    caseCurrentKotlinVersionABI()
    caseNominalPairErasedOperations()
    caseDoubleAdjacentValues()
    caseFloatingRoundingABI()
    caseDoubleSignalingNaNPayload()
    caseBitwiseComplementABI()
    println("[wasm_nullable_long_parse_minimum]")
    val convertedMinimum = "-9223372036854775808".toLongOrNull()
    println(convertedMinimum == null)
    println(convertedMinimum == Long.MIN_VALUE)
    println((convertedMinimum ?: 42L) == Long.MIN_VALUE)
    println("-0009223372036854775808".toLongOrNull() == Long.MIN_VALUE)
    println("-9223372036854775809".toLongOrNull() == null)
    println("9223372036854775807".toLongOrNull() == Long.MAX_VALUE)
    println("-9223372036854775808".toLong() == Long.MIN_VALUE)
    caseFloatBitABI()
    caseHypot()
    caseSignedFloorDivModABI()
    caseIntShiftABI()
    println((0uL..ULong.MAX_VALUE).isEmpty())
    println((ULong.MAX_VALUE..0uL).isEmpty())
    println((Long.MAX_VALUE.toULong()..(Long.MAX_VALUE.toULong() + 1uL)).isEmpty())
    println(((Long.MAX_VALUE.toULong() + 1uL)..Long.MAX_VALUE.toULong()).isEmpty())
    println(((Long.MAX_VALUE.toULong() + 1uL) downTo Long.MAX_VALUE.toULong()).isEmpty())
    println((Long.MAX_VALUE.toULong() downTo (Long.MAX_VALUE.toULong() + 1uL)).isEmpty())
    println((Long.MIN_VALUE..Long.MAX_VALUE).isEmpty())
    println((Long.MAX_VALUE..Long.MIN_VALUE).isEmpty())
    caseSquareRootABI()
    println(floatArrayOf(1.0f, 2.0f).sum().toRawBits())
    println(floatArrayOf(16777216.0f, 1.0f, -16777216.0f).sum().toRawBits())
    println(floatArrayOf(-0.0f).sum().toRawBits())
    println(floatArrayOf(Float.MIN_VALUE, Float.MIN_VALUE).sum().toRawBits())
    println(floatArrayOf(Float.MAX_VALUE, Float.MAX_VALUE).sum().isInfinite())
    println(floatArrayOf(Float.POSITIVE_INFINITY, Float.NEGATIVE_INFINITY).sum().isNaN())
    println(floatArrayOf().sum().toRawBits())
    println(doubleArrayOf(1.0, 2.0).sum().toRawBits())
    caseLongShiftABI()
    caseCheckedArrayGetBounds()
    caseCharArrayBulkCopyABI()
    caseIEEEremainder()
    caseCollectionHashIntWidth()
}

private fun caseCollectionHashIntWidth() {
    println("[wasm_collection_hash_int_width]")
    val longFold: Any = listOf(1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12)
    val singleton: Any = listOf(Int.MAX_VALUE)
    val largeSet: Any = setOf(Int.MAX_VALUE, Int.MAX_VALUE - 1)
    val reversedSet: Any = setOf(Int.MAX_VALUE - 1, Int.MAX_VALUE)
    val largeMap: Any = mapOf(1 to Int.MAX_VALUE, 2 to Int.MAX_VALUE)
    println(longFold.hashCode().toLong())
    println(singleton.hashCode().toLong())
    println(largeSet.hashCode().toLong())
    println(reversedSet.hashCode().toLong())
    println(largeMap.hashCode().toLong())

    println("[wasm_live_list_view_structural_operations]")
    val root = mutableListOf(1, 7, 8, 9)
    val view: Any = root.subList(1, 3)
    val direct: Any = listOf(7, 8)
    val nested: Any = root.subList(1, 3).subList(1, 2)
    println(view == direct)
    println(direct == view)
    println(view.hashCode())
    println(nested.hashCode())
    root[2] = 9
    println(view == direct)
    println(view.hashCode())
}

private fun printDoubleRounding(value: Double) {
    println(kotlin.math.ceil(value).toRawBits())
    println(kotlin.math.floor(value).toRawBits())
    println(kotlin.math.round(value).toRawBits())
    println(kotlin.math.truncate(value).toRawBits())
}
private fun printFloatRounding(value: Float) {
    println(kotlin.math.ceil(value).toRawBits())
    println(kotlin.math.floor(value).toRawBits())
    println(kotlin.math.round(value).toRawBits())
    println(kotlin.math.truncate(value).toRawBits())
}
private fun checkRoundNaN(d: Double, f: Float) {
    println(kotlin.math.ceil(d).isNaN() && kotlin.math.floor(d).isNaN() &&
        kotlin.math.round(d).isNaN() && kotlin.math.truncate(d).isNaN())
    println(kotlin.math.ceil(f).isNaN() && kotlin.math.floor(f).isNaN() &&
        kotlin.math.round(f).isNaN() && kotlin.math.truncate(f).isNaN())
}
private fun caseFloatingRoundingABI() {
    println("[floating_rounding_abi]")
    printDoubleRounding(1.5)
    printDoubleRounding(2.5)
    printDoubleRounding(-1.5)
    printDoubleRounding(-0.4)
    printDoubleRounding(1.0 / 0.0)
    printDoubleRounding(-1.0 / 0.0)
    printDoubleRounding(9007199254740992.0)
    printFloatRounding(2.5f)
    printFloatRounding(-0.4f)
    printFloatRounding(-0.0f)
    checkRoundNaN(0.0 / 0.0, 0.0f / 0.0f)

    println("[wasm_floating_infinity_parsing]")
    for (text in arrayOf("Infinity", "+Infinity", "-Infinity")) {
        val expectedDouble = if (text == "-Infinity") Double.NEGATIVE_INFINITY else Double.POSITIVE_INFINITY
        val expectedFloat = if (text == "-Infinity") Float.NEGATIVE_INFINITY else Float.POSITIVE_INFINITY
        println(text.toDouble().toRawBits() == expectedDouble.toRawBits())
        println(text.toFloat().toRawBits() == expectedFloat.toRawBits())
        println(text.toDoubleOrNull()?.toRawBits() == expectedDouble.toRawBits())
        println(text.toFloatOrNull()?.toRawBits() == expectedFloat.toRawBits())
    }
    for (text in arrayOf("infinity", "Infinityx", "Infinityf", "+-Infinity")) {
        println(text.toDoubleOrNull() == null)
        println(text.toFloatOrNull() == null)
        try { text.toDouble(); println("valid Double") } catch (e: NumberFormatException) { println("invalid Double") }
        try { text.toFloat(); println("valid Float") } catch (e: NumberFormatException) { println("invalid Float") }
    }
    println("1.25".toDouble().toRawBits() == 1.25.toRawBits())
    println("1.25".toFloat().toRawBits() == 1.25f.toRawBits())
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
    val startPair = secondHalf.padStart(2, firstHalf[0])
    val endPair = firstHalf.padEnd(2, secondHalf[0])
    println(startPair == "😀")
    println(endPair == "😀")
    println(startPair.length)
    println(endPair.length)
    println(secondHalf.padStart(3, firstHalf[0]) == firstHalf + "😀")
    println(firstHalf.padEnd(3, secondHalf[0]) == "😀" + secondHalf)
    val repeatInput = secondHalf + firstHalf
    println(repeatInput.repeat(2) == secondHalf + "😀" + firstHalf)
    println(repeatInput.repeat(3) == secondHalf + "😀😀" + firstHalf)
    println(repeatInput.repeat(4).length)
    println("β\uDC00\uD800γ".reversed())
    println(original.startsWith("\uDE00", 3))
    println("é".replace("", "*"))
    println("😀".replace("", "*") == "*\uD83D*\uDE00*")
    println("😀".replace("", "\uDE00\uD83D", ignoreCase = true) == "\uDE00\uD83D😀😀\uDE00\uD83D")
    println("".replace("", "β"))
    println(original.replace("", "") == original)
    println("😀".replaceFirst('\uD83D', 'A') == "A\uDE00")
    println("😀".replaceFirst('\uDE00', 'A') == "\uD83DA")
    println("😀😀".replaceFirst('\uD83D', 'A') == "A\uDE00😀")
    println("\uD83DA".replaceFirst('A', '\uDE00') == "😀")
    println("A\uDE00".replaceFirst('A', '\uD83D') == "😀")
    println("\uD83Da".replaceFirst('A', '\uDE00', ignoreCase = true) == "😀")
    println("\uD83Da".replaceFirst('A', '\uDE00') == "\uD83Da")
    println("aA".replaceFirst('A', 'B', ignoreCase = true))
    println(original.substringAfter('\uD83D')[0].code)
    println("xéÉ".indexOf('É', ignoreCase = true))
    println("xéÉ".indexOf('É', startIndex = 2, ignoreCase = true))
    println("xΣς".lastIndexOf('σ', ignoreCase = true))
    println("xΣς".lastIndexOf('σ', startIndex = 1, ignoreCase = true))
    println("ı".contains('I', ignoreCase = true))
    println("é".startsWith('É', ignoreCase = true))
    println("Σς".endsWith('σ', ignoreCase = true))
    println("xéÉ".indexOf('É', ignoreCase = false))
    println("é".contains('E', ignoreCase = true))
    println(original.indexOf('\uDE00', ignoreCase = true))
    println(original.contains('\uD800', ignoreCase = true))
    val supplementarySearch = "x\uD801\uDC00\uD801\uDC28y"
    println(supplementarySearch.indexOf("\uD801\uDC28", ignoreCase = true))
    println(supplementarySearch.lastIndexOf("\uD801\uDC00", ignoreCase = true))
    println(supplementarySearch.indexOf("\uD801\uDC28", startIndex = 2, ignoreCase = true))
    println(supplementarySearch.lastIndexOf("\uD801\uDC28", startIndex = 2, ignoreCase = true))
    println(supplementarySearch.indexOf("\uD801\uDC28", ignoreCase = false))
    println(supplementarySearch.indexOf("\uD801", startIndex = 2, ignoreCase = true))
    println("x\uD801\uDC00\uD801".contains("\uD801\uDC28", ignoreCase = true))
    println(" x😀x ".trim())

    println("[wasm_string_split_positive_limit]")
    println("a,b,c".split(",", limit = 2))
    println(",a,,b,".split(",", limit = 3))
    println("a::b::c".split("::", limit = 2))
    println("β,😀,Z".split(",", limit = 2))
    println("abc".split(",", limit = 1))
    println("a,b,c".split(",", limit = 1))
    println("a,b,c".split(",", limit = 0))
    println("".split(",", limit = 2))
    println("aXbxc".split("x", ignoreCase = true))
    println("aXbxc".split("x", ignoreCase = false))
    println("aXbxc".split("x", ignoreCase = true, limit = 2))
    println("aXbxc".split("x", ignoreCase = true, limit = 1))
    try {
        "aXbxc".split("x", ignoreCase = true, limit = -1)
        println("missing limit validation")
    } catch (e: IllegalArgumentException) { println(e.message) }
    try {
        "aXbxc".split("x", limit = -2)
        println("missing limit validation")
    } catch (e: IllegalArgumentException) { println(e.message) }

    println("[wasm_utf16_public_chararray]")
    val words = charArrayOf('p', '\u0000', 'β', '\uD83D', '\uDE00', 's')
    println(words.concatToString(1, 5).length)
    println(words.concatToString(2, 5))
    println(words.concatToString(4, 5)[0].code)
    println(words.concatToString(6, 6).length)

    println("[wasm_string_split_empty_delimiter]")
    println("abc".split("", limit = 0))
    println("abc".split("", limit = 1))
    println("abc".split("", limit = 2))
    println("abc".split("", limit = 3))
    println("".split("", limit = 0).size)
    println("".split("", limit = 1).size)
    println("é".split("", ignoreCase = true, limit = 0))
    val emptySplit = "😀Z".split("", limit = 3)
    println(emptySplit.size)
    println(emptySplit[0].length)
    println(emptySplit[1][0].code)
    println(emptySplit[2][0].code)
    println(emptySplit[2].substring(1))
    val danglingSplit = "\uD800X".split("", limit = 0)
    println(danglingSplit[1][0].code)
    println(danglingSplit[2])
    println("😀".split("").size)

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

private fun caseLiveMapEntryErasedOperations() {
    println("[wasm_live_map_entry_erased_operations]")
    val left = mutableMapOf(7 to 11)
    val right = mutableMapOf(7 to 12)
    val entry: Any = left.entries.first()
    val other: Any = right.entries.first()
    println(entry == other)
    println(entry.hashCode())
    left[7] = 12
    println(entry == other)
    println(entry.hashCode())
    println(other.hashCode())
    println(entry == (7 to 12))
}

private fun printStringComparison(lhs: String, rhs: String) {
    println(lhs.compareTo(rhs))
    println(lhs < rhs)
    println(lhs > rhs)
}

private class RegionIndexedOnly(private val text: String) : CharSequence {
    var lengthReads = 0
    var unitReads = 0
    override val length: Int get() { lengthReads++; return text.length }
    override fun get(index: Int): Char { unitReads++; return text[index] }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = text.subSequence(startIndex, endIndex)
    override fun toString(): String = "not the indexed text"
}
private fun regionCompare(a: CharSequence, ao: Int, b: CharSequence, bo: Int, n: Int, fold: Boolean): Boolean =
    a.regionMatches(ao, b, bo, n, fold)

private fun runStringCompareUTF16Domain() {
    println("[wasm_triple_render]")
    val triple: Any = Triple(7, "two", 9)
    val nested: Any = Triple(Triple(1, 2, 3), "x", Pair(4, 5))
    println(triple.toString())
    println(nested.toString())
    println(listOf(triple, nested).toString())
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
    println("\uD801\uDC00".equals("\uD801\uDC28", ignoreCase = true))
    println("\uD801\uDCB0".equals("\uD801\uDCD8", ignoreCase = true))
    println("\uD801\uDC00".equals("\uD801\uDC28", ignoreCase = false))
    println("\uD801\uDC00".equals("\uD801\uDC29", ignoreCase = true))
    println("x\uD801\uDC00Y".equals("X\uD801\uDC28y", ignoreCase = true))
    println("\uD801".equals("\uD801", ignoreCase = true))
    println("\uDC00".equals("\uDC28", ignoreCase = true))
    println("ß".equals("SS", ignoreCase = true))
    val upper = "\uD801\uDC00"
    val lower = "\uD801\uDC28"
    val a = "x${upper}z"
    val b = "y${lower}z"
    println(regionCompare(a, 1, b, 1, 2, true))
    println(regionCompare(a, 1, b, 1, 2, false))
    println(regionCompare(a, 1, b, 1, 1, true))
    println(regionCompare(a, 2, b, 2, 1, true))
    println(regionCompare(a, 1, b, 1, 3, true))
    println(regionCompare(a, 0, b, 0, 4, true))
    println(regionCompare(a, 1, lower, 0, 2, true))
    println(regionCompare(lower, 0, a, 1, 2, true))
    println(regionCompare(RegionIndexedOnly(a), 1, b, 1, 2, true))
    println(regionCompare(a, 1, RegionIndexedOnly(b), 1, 2, true))
    println(regionCompare(RegionIndexedOnly(a), 1, RegionIndexedOnly(b), 1, 2, true))
    println(regionCompare(RegionIndexedOnly("xéZ"), 1, RegionIndexedOnly("yÉz"), 1, 2, true))
    println(regionCompare("abc", 3, "def", 3, 0, true))
    println(regionCompare("abc", -1, "abc", 0, 1, true))
    println(regionCompare("abc", 2, "abc", 2, 2, true))
    val left = RegionIndexedOnly("abc")
    val right = RegionIndexedOnly("xbc")
    println(regionCompare(left, -1, right, 0, 1, true))
    println("${left.lengthReads},${right.lengthReads},${left.unitReads},${right.unitReads}")
    println(regionCompare(left, 0, right, 0, 3, true))
    println("${left.lengthReads},${right.lengthReads},${left.unitReads},${right.unitReads}")
}

private fun printNullableStringOrder(lhs: String?, rhs: String?) {
    println(compareValues(lhs, rhs))
}

private fun printUuidBits(high: Long, low: Long) {
    val value = Uuid.fromLongs(high, low)
    val copy = Uuid.fromLongs(high, low)
    val parsed = Uuid.parse(value.toString())
    val erased: Any = value
    val erasedCopy: Any = copy
    println(value.toString())
    println(value.toLongs { most, least -> most == high && least == low })
    println(value == copy)
    println(value === copy)
    println(erased == erasedCopy)
    println(erased.hashCode() == erasedCopy.hashCode())
    println(value == parsed)
    println(parsed == value)
    println(Uuid.fromByteArray(value.toByteArray()) == value)
    println(Uuid.fromULongs(high.toULong(), low.toULong()) == value)
    println(value.hashCode())
    println(value.compareTo(Uuid.NIL))
}

private fun caseUuidFromLongs() {
    println("[wasm_uuid_from_longs]")
    val firstZero = Uuid.fromLongs(0L, 0L)
    println(Uuid.NIL.toString())
    println(Uuid.NIL == Uuid.fromLongs(0L, 0L))
    println(Uuid.parse(Uuid.NIL.toString()) == Uuid.NIL)
    println(firstZero === Uuid.NIL)
    println(Uuid.NIL === Uuid.NIL)
    println(firstZero === Uuid.fromLongs(0L, 0L))
    println(firstZero === Uuid.fromULongs(0uL, 0uL))
    printUuidBits(Long.MIN_VALUE, Long.MAX_VALUE)
    printUuidBits(Long.MAX_VALUE, Long.MIN_VALUE)
    printUuidBits(0x0123456789ABCDEFL, -0x0123456789ABCDF0L)
    println(Uuid.fromLongs(0L, -1L).compareTo(Uuid.fromLongs(0L, 1L)))
}

private fun orderingByScale(scale: Int): Comparator<Int> = compareBy { value -> value * scale }

private fun runGenericStringOrderingDomain() {
    println("[wasm_list_view_render]")
    val root = mutableListOf(1, 2, 3, 4)
    val live: Any = root.subList(1, 3)
    println(live.toString())
    root[2] = 9
    println(live.toString())
    val empty: Any = root.subList(2, 2)
    println(empty.toString())
    println(listOf(live, empty).toString())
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

    println("[wasm_generic_comparator_closures]")
    val a = Uuid.fromLongs(0L, 1L)
    val b = Uuid.fromLongs(0L, -1L)
    val high = Uuid.fromLongs(Long.MIN_VALUE, 0L)
    val uuidOrder = naturalOrder<Uuid>()
    println(a.compareTo(b))
    println(uuidOrder.compare(a, b))
    println(uuidOrder.compare(b, a))
    println(uuidOrder.compare(a, Uuid.fromLongs(0L, 1L)))
    println(uuidOrder.compare(high, a))
    println(reverseOrder<Uuid>().compare(a, b))
    println(reverseOrder<Uuid>().compare(b, a))
    println(compareBy<Uuid> { it }.compare(a, b))
    println(compareValues<Uuid>(null, a))
    println(naturalOrder<Int>().compare(2, 5))
    println(orderingByScale(3).compare(2, 5))
    println(orderingByScale(-3).compare(2, 5))
}

fun main() {
    runExistingNumericABIDomain()
    caseInstantDifferences()
    caseInstantArithmetic()
    val duplicatePairs = arrayOf(1 to 10, 2 to 20, 1 to 30)
    val readOnlyMap = mapOf(*duplicatePairs)
    println(readOnlyMap.size)
    println(readOnlyMap[1])
    println(readOnlyMap[2])
    val linkedMap = linkedMapOf(*duplicatePairs)
    println(linkedMap.size)
    println(linkedMap[1])
    val hashedMap = hashMapOf(*duplicatePairs)
    println(hashedMap.size)
    println(hashedMap[1])
    val directMap = mapOf(1 to 10, 2 to 20, 1 to 30)
    println(directMap.size)
    println(directMap[1])
    println(directMap[2])
    val directLinked = linkedMapOf(1 to 10, 2 to 20, 1 to 30)
    println(directLinked.size)
    println(directLinked[1])
    val directHashed = hashMapOf(1 to 10, 2 to 20, 1 to 30)
    println(directHashed.size)
    println(directHashed[1])
    runPublicTextUTF16Domain()
    runStringCompareUTF16Domain()
    runGenericStringOrderingDomain()
    caseUuidFromLongs()
    println(setOfNotNull<Int>(null).size)
    println(setOfNotNull<Any>(null, 0, Long.MIN_VALUE).size)
    println(setOf<Int?>(null, 0).size)
}
