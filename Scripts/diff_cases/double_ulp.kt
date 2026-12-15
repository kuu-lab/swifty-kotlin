// DIFF_WASM

import kotlin.math.ulp

private fun printUlps(vararg positiveMagnitudes: Long) {
    for (bits in positiveMagnitudes) {
        println(Double.fromBits(bits).ulp.toRawBits())
        println(Double.fromBits(Long.MIN_VALUE + bits).ulp.toRawBits())
    }
}

private fun caseZeroSubnormalsAndThresholds() {
    println("[zero_subnormal_and_thresholds]")
    printUlps(
        0L, 1L, 0x000F_FFFF_FFFF_FFFFL, 0x0010_0000_0000_0000L,
        0x001F_FFFF_FFFF_FFFFL, 0x0020_0000_0000_0000L,
        0x033F_FFFF_FFFF_FFFFL, 0x0340_0000_0000_0000L,
        0x034F_FFFF_FFFF_FFFFL, 0x0350_0000_0000_0000L,
    )
}

private fun caseNormalAndExtremeValues() {
    println("[normal_and_extreme_values]")
    printUlps(
        0x3FEF_FFFF_FFFF_FFFFL, 0x3FF0_0000_0000_0000L,
        0x3FFF_FFFF_FFFF_FFFFL, 0x4000_0000_0000_0000L,
        0x7FE0_0000_0000_0000L, 0x7FEF_FFFF_FFFF_FFFFL, 0x7FF0_0000_0000_0000L,
    )
}

private fun caseNaN() {
    println("[nan]")
    // JVM is allowed to preserve a NaN payload; Native ulp canonicalizes it.
    for (bits in longArrayOf(
        0x7FF8_1234_5678_9ABCL, Long.MIN_VALUE + 0x7FF8_1234_5678_9ABCL,
        0x7FF0_0000_0000_0001L, Long.MIN_VALUE + 0x7FF0_0000_0000_0001L,
    )) {
        println(Double.fromBits(bits).ulp.isNaN())
    }
}

fun main() {
    caseZeroSubnormalsAndThresholds()
    caseNormalAndExtremeValues()
    caseNaN()
}
