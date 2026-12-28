// DIFF_EXPECT_STDERR_EMPTY
import java.lang.Math.*
import java.util.Random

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

    println(java.lang.Double.toHexString(1.5))
    println(java.lang.Double.toHexString(-0.0))
    println(java.lang.Double.hashCode(1.5))

    println(java.lang.Long.toHexString(255L))
    println(java.lang.Long.toHexString(-1L))
    println(java.lang.Long.hashCode(-1L))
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

private fun caseMathExternalBridge() {
    println(Math.scalb(1.5, 3) == 12.0)
    println(Math.scalb(1.5f, 3) == 12.0f)
    println(Math.scalb(-0.0, 40).toRawBits() == (-0.0).toRawBits())
    println(Math.scalb(1.0, -1074) == Double.MIN_VALUE)
    println(Math.fma(2.0, 3.0, 4.0) == 10.0)
    println(Math.fma(2.0f, 3.0f, 4.0f) == 10.0f)
    println(Math.fma(1.0e16, 1.0000000000000002, -1.0e16) == 2.220446049250313)
    println(Math.fma(Double.POSITIVE_INFINITY, 0.0, 1.0).isNaN())
    val list = ArrayList<Int>()
    list.add(12)
    println(list.size == 1 && list[0] == 12)
}

private fun caseMathStarImport() {
    println(sqrt(4.0) == 2.0 && pow(2.0, 3.0) == 8.0)
    println(asin(0.0) == 0.0 && atan2(1.0, 1.0) == PI / 4.0)
    println(floorDiv(7, 2) == 3 && toRadians(180.0) == PI)
    println(copySign(3.0, -1.0) == -3.0 && IEEEremainder(5.0, 3.0) == -1.0)
    println(PI > 3.14 && E > 2.71 && TAU == PI * 2.0)
    println(max(1, 2) == 2 && min(3L, 1L) == 1L)
}

fun main() {
    caseJavaLangWrapperStaticSurface()
    println("[JavaUtilRandomMembers]")
    caseJavaUtilRandomMembers()
    println("[java_math_external_bridge]")
    caseMathExternalBridge()
    println("[java_math_star_import]")
    caseMathStarImport()
    println("[DurationSecondShifts]")
    caseDurationSecondShifts()
}
