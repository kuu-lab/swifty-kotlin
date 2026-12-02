fun signedSmall(byte: Byte, short: Short) {
    println(byte + 1)
    println(short + 1)
    println((byte + 1).toByte())
    println((short + 1).toShort())
}

fun unsignedSmall(byte: UByte, short: UShort) {
    println(byte.inv().toInt())
    println(short.inv().toInt())
    println((byte + 1u).toLong())
    println((short + 1u).toLong())
}

fun signedShifts(int: Int, long: Long, intWidth: Int, longWidth: Int) {
    println(int shl intWidth)
    println(int shr 1)
    println(int ushr 1)
    println(long shl longWidth)
    println(long shr 1)
    println(long ushr 1)
}

fun unsignedShifts(int: UInt, long: ULong, intWidth: Int, longWidth: Int) {
    println(int shl intWidth)
    println(int shr 1)
    println(long shl longWidth)
    println(long shr 1)
    println(int + 1u)
    println(long + 1uL)
}

fun charWrap(first: Char, last: Char) {
    println((last + 1).code)
    println((first - 1).code)
}

fun main() {
    signedSmall(127, 32767)
    unsignedSmall(128u, 32768u)
    signedShifts(-1, -1L, 32, 64)
    unsignedShifts(4294967295u, 18446744073709551615uL, 32, 64)
    charWrap(0.toChar(), 65535.toChar())
}
