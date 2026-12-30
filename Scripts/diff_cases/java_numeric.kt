// DIFF_EXPECT_STDERR_EMPTY
import java.lang.Math.*
import java.lang.Integer.valueOf as integerValueOf
import java.lang.Long.valueOf as longValueOf
import java.util.Random

private fun printDurationNegation(value: java.time.Duration, multiply: Boolean) {
    try {
        val result = if (multiply) value.multipliedBy(-1L) else value.negated()
        println(result.getSeconds())
        println(result.getNano())
        println(result.isZero())
    } catch (e: ArithmeticException) {
        println(e.message)
    }
}

private fun caseDurationNegationBounds() {
    for (seconds in longArrayOf(Long.MIN_VALUE, -1L, 0L, Long.MAX_VALUE)) {
        for (nano in longArrayOf(0L, 1L, 999_999_999L)) {
            val value = java.time.Duration.ofSeconds(seconds, nano)
            printDurationNegation(value, false)
            printDurationNegation(value, true)
        }
    }
}

private fun printDurationProduct(seconds: Long, nanos: Long, multiplicand: Long) {
    try {
        val product = java.time.Duration.ofSeconds(seconds, nanos).multipliedBy(multiplicand)
        println(product.getSeconds())
        println(product.getNano())
    } catch (_: ArithmeticException) {
        println("arithmetic")
    }
}

private fun caseDurationProductBounds() {
    printDurationProduct(-3_074_457_345_618_258_603L, 999_999_999L, 3L)
    printDurationProduct(0L, 999_999_999L, Long.MAX_VALUE)
    printDurationProduct(0L, 999_999_999L, Long.MIN_VALUE)
    printDurationProduct(-1L, 0L, Long.MIN_VALUE)
    printDurationProduct(-1L, 1L, Long.MIN_VALUE)
    printDurationProduct(-1L, 999_999_999L, Long.MIN_VALUE)
    printDurationProduct(Long.MIN_VALUE, 1L, 2L)
    printDurationProduct(Long.MAX_VALUE, 999_999_999L, 2L)
    printDurationProduct(-4_611_686_018_427_387_904L, 0L, 2L)
    printDurationProduct(-4_611_686_018_427_387_905L, 500_000_000L, 2L)
    printDurationProduct(-4_611_686_018_427_387_905L, 499_999_999L, 2L)
    printDurationProduct(4_611_686_018_427_387_903L, 500_000_000L, 2L)
    printDurationProduct(1L, 500_000_000L, -3L)
    printDurationProduct(-2L, 250_000_000L, 7L)
}

private fun caseJavaLangWrapperStaticSurface() {
    println("[java_lang_wrapper_static_surface]")
    println(java.lang.Float.parseFloat("1.5"))
    println(java.lang.Float.toHexString(1.5F))
    println(java.lang.Float.toHexString(Float.MIN_VALUE))
    println(java.lang.Float.toHexString(-0.0F))

    println(java.lang.Boolean.parseBoolean("TrUe"))
    println(java.lang.Boolean.parseBoolean("yes"))
    println(java.lang.Boolean.hashCode(true))

    println(java.lang.Byte.parseByte("5"))
    println(java.lang.Byte.parseByte("7f", 16))
    println(java.lang.Byte.toUnsignedInt((-1).toByte()))

    println(java.lang.Short.parseShort("5"))
    println(java.lang.Short.parseShort("7fff", 16))
    println(java.lang.Short.toUnsignedInt((-1).toShort()))

    println(java.lang.Integer.toHexString(255))
    println(java.lang.Integer.toHexString(-1))
    println(java.lang.Integer.toUnsignedLong(-1))
    println(java.lang.Integer.hashCode(-1))
    println(java.lang.Integer.sum(20, 22))

    // Signed primitive radix conversion: keep Int.MIN_VALUE and narrow signs.
    println(Int.MIN_VALUE.toString(2))
    println(Int.MIN_VALUE.toString(16))
    println(Int.MAX_VALUE.toString(36))
    println(0.toString(36))
    println(255.toString(16))
    println(Byte.MIN_VALUE.toString(16))
    println(Short.MIN_VALUE.toString(16))
    try { println(0.toString(1)) } catch (_: IllegalArgumentException) { println("radix1:rejected") }
    try { println(Int.MIN_VALUE.toString(37)) } catch (_: IllegalArgumentException) { println("radix37:rejected") }

    println(java.lang.Double.toHexString(1.5))
    println(java.lang.Double.toHexString(-0.0))
    println(java.lang.Double.hashCode(1.5))

    // Formatting extreme signed seconds must not negate Long.MIN_VALUE.
    println(java.time.Duration.ofSeconds(Long.MIN_VALUE).toString())
    println(java.time.Duration.ofSeconds(Long.MIN_VALUE, 1L).toString())
    println(java.time.Duration.ofSeconds(Long.MAX_VALUE).toString())
    println(java.time.Duration.ofSeconds(-1L, 500_000_000L).toString())

    println(java.lang.Long.toHexString(255L))
    println(java.lang.Long.toHexString(-1L))
    println(java.lang.Long.hashCode(-1L))

    println(java.lang.Integer.valueOf("-2147483648"))
    println(java.lang.Integer.valueOf("7fffffff", 16))
    println(java.lang.Integer.valueOf(-7))
    println(java.lang.Long.valueOf("-9223372036854775808"))
    println(java.lang.Long.valueOf("7fffffffffffffff", 16))
    println(java.lang.Long.valueOf(-7L))
    println(integerValueOf("42"))
    println(integerValueOf("-ff", 16))
    println(integerValueOf(7))
    println(longValueOf("42"))
    println(longValueOf("-ff", 16))
    println(longValueOf(7L))
    try { integerValueOf("2147483648"); println("int overflow accepted") }
    catch (_: NumberFormatException) { println("int overflow rejected") }
    try { longValueOf("9223372036854775808"); println("long overflow accepted") }
    catch (_: NumberFormatException) { println("long overflow rejected") }
}

private fun printDurationSecondShift(value: java.time.Duration, amount: Long, subtract: Boolean) {
    try {
        val shifted = if (subtract) value.minusSeconds(amount) else value.plusSeconds(amount)
        println(shifted.getSeconds())
        println(shifted.getNano())
        println(shifted.isZero())
    } catch (e: ArithmeticException) {
        println(e.message)
    }
}

private fun caseDurationSecondShifts() {
    val value = java.time.Duration.ofSeconds(0L, 1L)
    for (amount in longArrayOf(Long.MIN_VALUE, Long.MAX_VALUE, -1L, 0L, 1L)) {
        printDurationSecondShift(value, amount, false)
        printDurationSecondShift(value, amount, true)
    }
    val minimum = java.time.Duration.ofSeconds(Long.MIN_VALUE, 1L)
    val maximum = java.time.Duration.ofSeconds(Long.MAX_VALUE, 999_999_999L)
    printDurationSecondShift(minimum, Long.MIN_VALUE, true)
    printDurationSecondShift(maximum, Long.MIN_VALUE, false)
    printDurationSecondShift(minimum, -1L, false)
    printDurationSecondShift(minimum, 1L, true)
    printDurationSecondShift(maximum, 1L, false)
    printDurationSecondShift(maximum, Long.MIN_VALUE, true)
    printDurationSecondShift(java.time.Duration.ofSeconds(Long.MIN_VALUE), Long.MIN_VALUE, true)
    printDurationSecondShift(java.time.Duration.ZERO, 0L, false)
}

private fun caseJavaUtilRandomMembers() {
    println(Random().nextInt(100) in 0..99)
    val r = Random(42)
    println(r.nextInt(100))
    println(r.nextInt(100))
    println(Random(42).nextInt())
    println(Random(42L).nextLong())
    println(Random(42).nextDouble())
    println(Random(42).nextBoolean())
    println(Random(42).nextInt(5, 10))
}

private fun caseBigIntegerDivisionTrialProducts() {
    for (text in listOf("0", "5", "100000000000000000000001", "-100000000000000000000001", "987654321987654321")) {
        val value = java.math.BigInteger(text)
        for (divisorText in listOf("7", "-7", "1000000000000")) {
            val divisor = java.math.BigInteger(divisorText)
            val combined = value.divideAndRemainder(divisor)
            println("${value.divide(divisor)}:${value.remainder(divisor)}:${combined[0]}:${combined[1]}")
        }
    }
    try { println(java.math.BigInteger.ONE.divide(java.math.BigInteger.ZERO)) }
    catch (e: ArithmeticException) { println(e.message) }
}

private fun printClampFailure(block: () -> Unit) {
    try {
        block()
    } catch (e: IllegalArgumentException) {
        println(e.message)
    }
}

private fun caseMathExternalBridge() {
    println(Math.clamp(-0.0f, 0.0f, 1.0f).toRawBits())
    println(Math.clamp(0.0f, -1.0f, -0.0f).toRawBits())
    println(Math.clamp(-0.0f, -0.0f, 0.0f).toRawBits())
    println(Math.clamp(0.0f, -0.0f, 0.0f).toRawBits())
    println(Math.clamp(Float.fromBits(Int.MIN_VALUE or 0x7fc00123), -0.0f, 0.0f).toRawBits())
    try {
        println(Math.clamp(0.0f, 0.0f, -0.0f).toRawBits())
    } catch (e: IllegalArgumentException) {
        println(e.message)
    }
    println(Math.clamp(-0.0, 0.0, 1.0).toRawBits())
    println(Math.clamp(0.0, -1.0, -0.0).toRawBits())
    println(Math.clamp(-0.0, -0.0, 0.0).toRawBits())
    println(Math.clamp(0.0, -0.0, 0.0).toRawBits())
    println(Math.clamp(Double.fromBits(Long.MIN_VALUE or 0x7ff8000000000123L), -0.0, 0.0).toRawBits())
    try {
        println(Math.clamp(0.0, 0.0, -0.0).toRawBits())
    } catch (e: IllegalArgumentException) {
        println(e.message)
    }
    printClampFailure { Math.clamp(0.0f, 2.5f, 1.5f) }
    printClampFailure { Math.clamp(0.0f, 1.0E10f, 1.0E-5f) }
    printClampFailure { Math.clamp(0.0f, 0.0f, -0.0f) }
    printClampFailure { Math.clamp(0.0f, Float.NaN, 1.0f) }
    printClampFailure { Math.clamp(0.0f, 1.0f, Float.NaN) }
    printClampFailure { Math.clamp(0.0, 2.5, 1.5) }
    printClampFailure { Math.clamp(0.0, 1.0E10, 1.0E-5) }
    printClampFailure { Math.clamp(0.0, 0.0, -0.0) }
    printClampFailure { Math.clamp(0.0, Double.NaN, 1.0) }
    printClampFailure { Math.clamp(0.0, 1.0, Double.NaN) }
    println(Math.scalb(1.5, 3) == 12.0)
    println(Math.scalb(1.5f, 3) == 12.0f)
    println(Math.scalb(-0.0, 40).toRawBits() == (-0.0).toRawBits())
    println(Math.scalb(1.0, -1074) == Double.MIN_VALUE)
    println(Math.fma(2.0, 3.0, 4.0) == 10.0)
    println(Math.fma(2.0f, 3.0f, 4.0f) == 10.0f)
    println(Math.fma(1.0e16, 1.0000000000000002, -1.0e16) == 2.220446049250313)
    println(Math.fma(Double.POSITIVE_INFINITY, 0.0, 1.0).isNaN())
    println(Math.round(Float.NaN))
    println(Math.round(Double.NaN))
    println(Math.round(Float.fromBits(Int.MIN_VALUE or 0x7fc00001)))
    println(Math.round(Double.fromBits(Long.MIN_VALUE or 0x7ff8000000000001L)))
    println(Math.round(0.49999997f))
    println(Math.round(0.49999999999999994))
    println(Math.round(0.5f))
    println(Math.round(-0.5))
    println(Math.round(-1.5f))
    println(Math.round(2.5))
    println(Math.round(Float.POSITIVE_INFINITY))
    println(Math.round(Float.NEGATIVE_INFINITY))
    println(Math.round(Double.POSITIVE_INFINITY))
    println(Math.round(Double.NEGATIVE_INFINITY))
    println(Math.round(-0.0f))
    println(Math.round(-0.0))
    val list = ArrayList<Int>()
    list.add(12)
    println(list.size == 1 && list[0] == 12)

    // BigInteger lowest set bit: zero, odd/even, sign and large powers of two.
    for (text in listOf("0", "1", "-3", "2", "-12", "18446744073709551616",
        "-18446744073709551616", "100000000000000000000000000000000000000000001")) {
        val value = java.math.BigInteger(text)
        println("${value.getLowestSetBit()}:${value.lowestSetBit}")
    }
}

private fun caseMathStarImport() {
    println(sqrt(4.0) == 2.0 && pow(2.0, 3.0) == 8.0)
    println(asin(0.0) == 0.0 && atan2(1.0, 1.0) == PI / 4.0)
    println(floorDiv(7, 2) == 3 && toRadians(180.0) == PI)
    println(copySign(3.0, -1.0) == -3.0 && IEEEremainder(5.0, 3.0) == -1.0)
    println(PI > 3.14 && E > 2.71 && TAU == PI * 2.0)
    println(max(1, 2) == 2 && min(3L, 1L) == 1L)

    // BigInteger high bit index: sign extension without width overflow.
    for (text in listOf("0", "1", "-1", "12", "-12", "18446744073709551616",
        "-18446744073709551616")) {
        val value = java.math.BigInteger(text)
        println("${value.testBit(0)}:${value.testBit(3)}:${value.testBit(1024)}:${value.testBit(Int.MAX_VALUE - 1)}:${value.testBit(Int.MAX_VALUE)}")
    }
    try { println(java.math.BigInteger.ONE.testBit(-1)) }
    catch (e: ArithmeticException) { println(e.message) }
}

private fun caseJavaOffsetPatternPrecision() {
    val formatter = java.time.format.DateTimeFormatter.ofPattern("X XX XXX XXXX XXXXX x xx xxx xxxx xxxxx")
    for (seconds in intArrayOf(-64_800, -3_661, -60, -1, 0, 1, 60, 3_661, 19_800, 64_800)) {
        val offset = java.time.ZoneOffset.ofTotalSeconds(seconds)
        val value = java.time.OffsetDateTime.of(2024, 1, 1, 0, 0, 0, 0, offset)
        println(formatter.format(value))
    }
}

fun main() {
    println("[JavaOffsetPatternPrecision]")
    caseJavaOffsetPatternPrecision()
    caseJavaLangWrapperStaticSurface()
    println("[DurationNegationBounds]")
    caseDurationNegationBounds()
    println("[JavaUtilRandomMembers]")
    caseJavaUtilRandomMembers()
    println("[big_integer_division_trial_products]")
    caseBigIntegerDivisionTrialProducts()
    println("[java_math_external_bridge]")
    caseMathExternalBridge()
    println("[InstantFactoryNormalization]")
    caseInstantFactoryNormalization()
    println("[java_math_star_import]")
    caseMathStarImport()
    println("[DurationSecondShifts]")
    caseDurationSecondShifts()
    println("[DurationProductBounds]")
    caseDurationProductBounds()
}

private fun printInstantFactoryNormalization(seconds: Long, nanos: Long) {
    try {
        val value = java.time.Instant.ofEpochSecond(seconds, nanos)
        println(value.getEpochSecond())
        println(value.getNano())
    } catch (e: ArithmeticException) {
        println("Instant arithmetic rejection")
        println(e.message)
    } catch (e: java.time.DateTimeException) {
        println("Instant range rejection")
        println(e.message)
    }
}

private fun printInstantNanoShift(value: java.time.Instant, amount: Long, subtract: Boolean) {
    try {
        val shifted = if (subtract) value.minusNanos(amount) else value.plusNanos(amount)
        println(shifted.getEpochSecond())
        println(shifted.getNano())
    } catch (e: java.time.DateTimeException) {
        println(e.message)
    }
}

private fun caseInstantFactoryNormalization() {
    val minimum = -31_557_014_167_219_200L
    val maximum = 31_556_889_864_403_199L
    printInstantFactoryNormalization(0L, -1L)
    printInstantFactoryNormalization(0L, Long.MIN_VALUE)
    printInstantFactoryNormalization(0L, Long.MAX_VALUE)
    printInstantFactoryNormalization(minimum, 0L)
    printInstantFactoryNormalization(minimum, -1L)
    printInstantFactoryNormalization(minimum - 1L, 1_000_000_000L)
    printInstantFactoryNormalization(maximum, 999_999_999L)
    printInstantFactoryNormalization(maximum, 1_000_000_000L)
    printInstantFactoryNormalization(maximum + 1L, -1L)
    printInstantFactoryNormalization(Long.MIN_VALUE, -1L)
    printInstantFactoryNormalization(Long.MAX_VALUE, 1_000_000_000L)
    printInstantFactoryNormalization(Long.MAX_VALUE, 0L)

    println("[InstantNanoShifts]")
    val value = java.time.Instant.ofEpochSecond(0L, 1L)
    for (amount in longArrayOf(Long.MIN_VALUE, Long.MAX_VALUE, -1L, 0L, 1L)) {
        printInstantNanoShift(value, amount, false)
        printInstantNanoShift(value, amount, true)
    }
    val minInstant = java.time.Instant.ofEpochSecond(minimum, 0L)
    val maxInstant = java.time.Instant.ofEpochSecond(maximum, 999_999_999L)
    printInstantNanoShift(minInstant, -1L, false)
    printInstantNanoShift(minInstant, Long.MAX_VALUE, true)
    printInstantNanoShift(maxInstant, 1L, false)
    printInstantNanoShift(maxInstant, Long.MIN_VALUE, true)
}
