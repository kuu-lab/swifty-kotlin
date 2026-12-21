// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the JVM official-runtime producer contract of runM11.
// DIFF_JVM_RUNTIME_PARITY: official-class

private val officialNumericResults = mutableListOf<String>()

private fun <T> observeNumericOfficial(actual: T) {
    val text = actual.toString()
    officialNumericResults.add(text)
    println(text)
}

fun read(c: Char, b: Byte, s: Short): Char { observeNumericOfficial(b); observeNumericOfficial(s); return c }
fun <T> same(x: T): T = x
private fun caseM17SignedNarrowTypesAndUnicode() {
    observeNumericOfficial(read('界', 127, -32768)); observeNumericOfficial('界'.code)
    observeNumericOfficial(255.toByte()); observeNumericOfficial(65535.toShort()); observeNumericOfficial(65535.toChar().code)
    val b: Byte = 100; val s: Short = 30000
    val number: Number = b; observeNumericOfficial(number.toByte()); observeNumericOfficial(number.toShort())
    observeNumericOfficial(b + b); observeNumericOfficial(s + s); observeNumericOfficial('Z' - 'A'); observeNumericOfficial('A' + 2)
    var byte: Byte = 127; byte++; observeNumericOfficial(byte); byte--; observeNumericOfficial(byte)
    var short: Short = 32767; short++; observeNumericOfficial(short)
    var char = '\uffff'; char++; observeNumericOfficial(char.code)
    val nullable: Char? = '界'; observeNumericOfficial(nullable); observeNumericOfficial(nullable!!.code)
    val empty: Char? = null; observeNumericOfficial(empty)
    val boxed: Any = b; observeNumericOfficial(boxed is Byte); observeNumericOfficial(same(s))
    for (c in 'x'..'z') { observeNumericOfficial(c) }
    val chars = charArrayOf('A', '\uffff'); chars[0] = '界'; observeNumericOfficial(chars[0]); observeNumericOfficial(chars[1].code)
    val bytes = ByteArray(2) { i -> (i + 127).toByte() }; observeNumericOfficial(bytes[1])
    val shorts = shortArrayOf(-32768, 32767); observeNumericOfficial(shorts[0]); observeNumericOfficial(shorts[1])
    observeNumericOfficial(Char(30028))
    try { Char(-1) } catch (e: IllegalArgumentException) { observeNumericOfficial(e.message) }
    try { Char(65536) } catch (e: IllegalArgumentException) { observeNumericOfficial(e.message) }
}

private fun caseM17UnsignedArithmeticConversionsAndBits() {
    val u = UInt.MAX_VALUE; val w = ULong.MAX_VALUE
    observeNumericOfficial(u); observeNumericOfficial(w); observeNumericOfficial(UByte.MAX_VALUE); observeNumericOfficial(UShort.MAX_VALUE)
    observeNumericOfficial(u + 1u); observeNumericOfficial(w + 1uL); observeNumericOfficial(u / 2u); observeNumericOfficial(u % 7u)
    observeNumericOfficial(w / 2uL); observeNumericOfficial(w % 7uL); observeNumericOfficial(u > 1u); observeNumericOfficial(w > 1uL)
    observeNumericOfficial(u.toLong()); observeNumericOfficial(u.toULong()); observeNumericOfficial((-1).toByte().toUInt()); observeNumericOfficial((-1).toLong().toULong())
    val b = 255u.toUByte(); val s = 65535u.toUShort()
    observeNumericOfficial(b.toInt()); observeNumericOfficial(s.toLong()); observeNumericOfficial(b + b); observeNumericOfficial(s * s)
    var n = b; n++; observeNumericOfficial(n); n--; observeNumericOfficial(n)
    observeNumericOfficial(u shr 1); observeNumericOfficial(w shr 63); observeNumericOfficial(1u shl 31); observeNumericOfficial(1uL shl 63)
    observeNumericOfficial(u and 255u); observeNumericOfficial(255u xor 15u); observeNumericOfficial(0u.inv())
    observeNumericOfficial((-1.0).toUInt()); observeNumericOfficial((0.0 / 0.0).toULong()); observeNumericOfficial((1.0 / 0.0).toUInt())
    observeNumericOfficial((1.0 / 0.0).toULong()); observeNumericOfficial(4294967296.0.toUInt()); observeNumericOfficial(42.9.toULong())
    observeNumericOfficial(u.toDouble()); observeNumericOfficial(w.toDouble()); observeNumericOfficial(b.hashCode()); observeNumericOfficial(s.hashCode())
    observeNumericOfficial(b.compareTo(1u.toUByte())); observeNumericOfficial(u.compareTo(1u)); observeNumericOfficial(w.compareTo(1uL))
    for (i in 4294967294u..4294967295u) { observeNumericOfficial(i) }
}

fun widenUint(value: UInt): Long = value.toLong()
fun uintFloat(value: UInt): Float = value.toFloat()
fun ulongFloat(value: ULong): Float = value.toFloat()
fun floatUInt(value: Float): UInt = value.toUInt()
fun floatULong(value: Float): ULong = value.toULong()
fun narrowByte(value: Double): Byte = value.toInt().toByte()
fun narrowChar(value: Long): Char = value.toInt().toChar()
private fun caseNumericConversionExecutesWithJVMCategoriesAndUnsignedHelpers() {
    observeNumericOfficial(widenUint(UInt.MAX_VALUE))
    observeNumericOfficial(UByte.MAX_VALUE.toInt())
    observeNumericOfficial(UShort.MAX_VALUE.toLong())
    observeNumericOfficial(uintFloat(UInt.MAX_VALUE).toLong())
    observeNumericOfficial(ulongFloat(ULong.MAX_VALUE) > Long.MAX_VALUE.toFloat())
    observeNumericOfficial(floatUInt(4294967296.0f))
    observeNumericOfficial(floatULong(42.9f))
    observeNumericOfficial(narrowByte(255.75))
    observeNumericOfficial(narrowChar(-1L).code)
}

fun main() {
    println("[m17SignedNarrowTypesAndUnicode]")
    officialNumericResults.clear()
    caseM17SignedNarrowTypesAndUnicode()
    check(officialNumericResults == listOf(
        "127", "-32768", "界", "30028", "-1", "-1",
        "65535", "100", "100", "200", "60000", "25",
        "C", "-128", "127", "-32768", "0", "界",
        "30028", "null", "true", "30000", "x", "y",
        "z", "界", "65535", "-128", "-32768", "32767",
        "界", "Invalid Char code: -1", "Invalid Char code: 65536"
    ))
    println("[m17UnsignedArithmeticConversionsAndBits]")
    officialNumericResults.clear()
    caseM17UnsignedArithmeticConversionsAndBits()
    check(officialNumericResults == listOf(
        "4294967295", "18446744073709551615", "255", "65535", "0", "0",
        "2147483647", "3", "9223372036854775807", "1", "true", "true",
        "4294967295", "4294967295", "4294967295", "18446744073709551615", "255", "65535",
        "510", "4294836225", "0", "255", "2147483647", "1",
        "2147483648", "9223372036854775808", "255", "240", "4294967295", "0",
        "0", "4294967295", "18446744073709551615", "4294967295", "42", "4.294967295E9",
        "1.8446744073709552E19", "-1", "-1", "1", "1", "1",
        "4294967294", "4294967295"
    ))
    println("[numericConversionExecutesWithJVMCategoriesAndUnsignedHelpers]")
    officialNumericResults.clear()
    caseNumericConversionExecutesWithJVMCategoriesAndUnsignedHelpers()
    check(officialNumericResults == listOf(
        "4294967295", "255", "65535", "4294967296", "true", "4294967295",
        "42", "-1", "65535"
    ))
}
