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
}
