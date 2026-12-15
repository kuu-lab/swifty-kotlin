// DIFF_WASM

import kotlin.math.ulp

private fun printUlps(vararg positiveMagnitudes: Int) {
    for (bits in positiveMagnitudes) {
        println(Float.fromBits(bits).ulp.toRawBits())
        println(Float.fromBits(Int.MIN_VALUE + bits).ulp.toRawBits())
    }
}

private fun caseZeroSubnormalsAndThresholds() {
    println("[zero_subnormal_and_thresholds]")
    printUlps(
        0, 1, 0x007F_FFFF, 0x0080_0000, 0x00FF_FFFF, 0x0100_0000,
        0x0B7F_FFFF, 0x0B80_0000, 0x0BFF_FFFF, 0x0C00_0000,
    )
}

private fun caseNormalAndExtremeValues() {
    println("[normal_and_extreme_values]")
    printUlps(
        0x3F7F_FFFF, 0x3F80_0000, 0x3FFF_FFFF, 0x4000_0000,
        0x7F00_0000, 0x7F7F_FFFF, 0x7F80_0000,
    )
}

private fun caseNaN() {
    println("[nan]")
    // NaN is the public contract; JVM can retain a non-canonical payload
    // whereas the Native ulp implementation canonicalizes it.
    for (bits in intArrayOf(
        0x7FC1_2345, Int.MIN_VALUE + 0x7FC5_4321,
        0x7F80_0001, Int.MIN_VALUE + 0x7F80_0001,
    )) {
        println(Float.fromBits(bits).ulp.isNaN())
    }
}

fun main() {
    caseZeroSubnormalsAndThresholds()
    caseNormalAndExtremeValues()
    caseNaN()
}
