package kotlin.math

internal fun Double.doubleAdjacentValue(up: Boolean): Double {
    val bits = toRawBits()
    val magnitude = bits and Long.MAX_VALUE
    val negative = bits < 0L
    val infiniteMagnitude = 0x7FF0_0000_0000_0000L
    val quietBit = 0x0008_0000_0000_0000L
    val next = when {
        // Quiet signaling NaNs without changing their sign or payload. The
        // addition sets exactly one bit and cannot carry when the bit is unset.
        magnitude > infiniteMagnitude -> if ((bits and quietBit) == 0L) bits + quietBit else bits
        magnitude == 0L -> if (up) 1L else Long.MIN_VALUE + 1L
        magnitude == infiniteMagnitude && negative != up -> bits
        negative == up -> bits - 1L
        else -> bits + 1L
    }
    return Double.fromBits(next)
}
