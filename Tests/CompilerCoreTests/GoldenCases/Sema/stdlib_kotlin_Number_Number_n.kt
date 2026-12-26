package golden.sema

@Suppress("DEPRECATION")
fun numberToChar(n: Number): Char = n.toChar()

fun numberToDouble(n: Number): Double = n.toDouble()
fun numberToFloat(n: Number): Float = n.toFloat()
fun numberToInt(n: Number): Int = n.toInt()
fun numberToLong(n: Number): Long = n.toLong()
fun numberToShort(n: Number): Short = n.toShort()
fun numberToByte(n: Number): Byte = n.toByte()

fun <T : Number> sumOf(a: T, b: T): Double = a.toDouble() + b.toDouble()
