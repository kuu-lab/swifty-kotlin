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

class Whole(private val number: Int) : Number() {
    override fun toByte(): Byte = number.toByte()
    override fun toDouble(): Double = number.toDouble()
    override fun toFloat(): Float = number.toFloat()
    override fun toInt(): Int = number
    override fun toLong(): Long = number.toLong()
    override fun toShort(): Short = number.toShort()
}

class CustomConversions : Number() {
    override fun toByte(): Byte = 1
    override fun toShort(): Short = 2
    override fun toInt(): Int = 3
    override fun toLong(): Long = 4L
    override fun toFloat(): Float = 5.0f
    override fun toDouble(): Double = 6.0
}

fun printConversions(value: Number) {
    observeNumericOfficial(value.toByte())
    observeNumericOfficial(value.toShort())
    observeNumericOfficial(value.toInt())
    observeNumericOfficial(value.toLong())
    observeNumericOfficial(value.toFloat())
    observeNumericOfficial(value.toDouble())
}

// Keep the shadowing Long/Int overload out of this unshadowed arithmetic case.
private fun Long.floorDiv(label: String): String = "$label:$this"

private class CustomFloorDiv {
    fun Long.floorDiv(value: Int): Int = value + 40
    fun run(): Int = 5L.floorDiv(3)
}

private fun leftOperand(): Long { print("L"); return -7L }
private fun rightOperand(): Int { print("R"); return 3 }

private fun caseFloorDivision() {
    val negative = -7L
    val three = 3
    val negativeThree = -3L
    val seven = 7
    val five = 5L
    val longByInt: Long = negative.floorDiv(three)
    val intByLong: Long = seven.floorDiv(negativeThree)
    println(longByInt)
    println(intByLong)
    println(negative.floorDiv(-3))
    println(negative / three)
    println(negative % three)
    println(five.floorDiv("user"))
    println(CustomFloorDiv().run())
    val intMinimum = Int.MIN_VALUE
    val longMinimum = Long.MIN_VALUE
    val negativeOne = -1
    println(intMinimum.floorDiv(negativeOne))
    println(longMinimum.floorDiv(negativeOne))
    try { println(five.floorDiv(0)) } catch (e: ArithmeticException) { println("zero divisor") }
    val byteValue: Byte = -7
    val shortValue: Short = -7
    val byteByInt: Int = byteValue.floorDiv(three)
    val shortByInt: Int = shortValue.floorDiv(three)
    println(byteByInt)
    println(shortByInt)
    println(leftOperand().floorDiv(rightOperand()))
}

private fun caseCustomNumberSubclassDispatchesJvmConversionOverrides() {
    observeNumericOfficial(Whole(7).toInt())
    printConversions(Whole(7))
    printConversions(CustomConversions())
    val primitive: Number = 7
    printConversions(primitive)
}

inline fun <reified T> matches(x: Any): Boolean = x is T
fun maybe(x: UInt?): UInt? = x
fun unsignedIdentity(x: UInt): UInt = x
fun arrayMaybe(x: UIntArray?): UIntArray? = x
private fun caseM17UnsignedArraysBoxingGenericsAndCapture() {
    val bytes = ubyteArrayOf(0u, 255u); bytes[0] = 254u; observeNumericOfficial(bytes[0]); observeNumericOfficial(bytes[1])
    val shorts = ushortArrayOf(65535u); observeNumericOfficial(shorts[0].toInt())
    val ints = UIntArray(2) { i -> i.toUInt() + 4294967294u }; observeNumericOfficial(ints[0]); observeNumericOfficial(ints[1])
    val longs = ulongArrayOf(18446744073709551615uL); observeNumericOfficial(longs[0] / 2uL)
    var total = 0u; for (item in bytes) { total += item }; observeNumericOfficial(total)
    observeNumericOfficial(ints.map { it.toLong() }); observeNumericOfficial(same(bytes)[1]); observeNumericOfficial(same(255u.toUByte()))
    val values = listOf(0u, 4294967295u); observeNumericOfficial(values); observeNumericOfficial(values[1] > values[0])
    observeNumericOfficial(maybe(null)); observeNumericOfficial(maybe(4294967295u)); observeNumericOfficial(maybe(2u)!! + 1u)
    observeNumericOfficial(arrayMaybe(null)); observeNumericOfficial(arrayMaybe(ints)!![1])
    val boxed: Any = 4294967295u; observeNumericOfficial(boxed is UInt); observeNumericOfficial(matches<UInt>(boxed)); observeNumericOfficial(matches<Int>(boxed))
    val c: Char = same('界'); val b: Byte = same(127.toByte()); observeNumericOfficial(c); observeNumericOfficial(b)
    var captured = 255u.toUByte(); val next = { captured++; captured }; observeNumericOfficial(next()); observeNumericOfficial(next())
    observeNumericOfficial(UInt::class.simpleName); observeNumericOfficial(Char::class.simpleName)
    val reference = ::unsignedIdentity; observeNumericOfficial(reference.name); observeNumericOfficial(reference(4294967295u))
}

private fun caseUnsignedArrayViewConversionsRunOnOfficialRuntime() {
    val bytes = byteArrayOf(1, -1)
    val ubytes = bytes.asUByteArray()
    bytes[0] = -2
    observeNumericOfficial(ubytes[0].toInt())
    observeNumericOfficial(ubytes[1].toInt())
    val signedBytes = ubytes.asByteArray()
    observeNumericOfficial(signedBytes[0].toInt())
    signedBytes[1] = 3
    observeNumericOfficial(bytes[1].toInt())

    val shorts = shortArrayOf(1, -1)
    val ushorts = shorts.asUShortArray()
    shorts[0] = -2
    observeNumericOfficial(ushorts[0].toInt())
    observeNumericOfficial(ushorts[1].toInt())
    val signedShorts = ushorts.asShortArray()
    observeNumericOfficial(signedShorts[0].toInt())
    signedShorts[1] = 3
    observeNumericOfficial(shorts[1].toInt())

    val ints = intArrayOf(1, -1)
    val uints = ints.asUIntArray()
    ints[0] = -2
    observeNumericOfficial(uints[0].toString())
    observeNumericOfficial(uints[1].toString())
    val signedInts = uints.asIntArray()
    observeNumericOfficial(signedInts[0].toString())
    signedInts[1] = 3
    observeNumericOfficial(ints[1].toString())

    val longs = longArrayOf(1L, -1L)
    val ulongs = longs.asULongArray()
    longs[0] = -2L
    observeNumericOfficial(ulongs[0].toString())
    observeNumericOfficial(ulongs[1].toString())
    val signedLongs = ulongs.asLongArray()
    observeNumericOfficial(signedLongs[0].toString())
    signedLongs[1] = 3
    observeNumericOfficial(longs[1].toString())

    with(shortArrayOf(1, -1)) {
        val implicitUnsigned = asUShortArray()
        this[0] = -2
        observeNumericOfficial(implicitUnsigned.asShortArray()[0].toInt())
    }
}

fun Double.isInfinite(): Boolean = false
fun Float.isFinite(): Boolean = false
class Custom { fun isInfinite(): Boolean = true }
private fun caseFloatingPredicateShadowing() {
    val doublePredicate = Double.POSITIVE_INFINITY.isInfinite()
    println(doublePredicate)
    val floatPredicate = 1.0f.isFinite()
    println(floatPredicate)
    val memberPredicate = Custom().isInfinite()
    println(memberPredicate)
    val value: Double? = Double.POSITIVE_INFINITY
    val nullablePredicate = value?.isInfinite()
    println(nullablePredicate)
}

private enum class OfficialOrderingEntry { A, B, C }

private fun caseEnumAndBooleanOrdering() {
    println(OfficialOrderingEntry.A < OfficialOrderingEntry.B)
    println(OfficialOrderingEntry.B <= OfficialOrderingEntry.B)
    println(OfficialOrderingEntry.C > OfficialOrderingEntry.A)
    println(OfficialOrderingEntry.C >= OfficialOrderingEntry.C)
    println(OfficialOrderingEntry.A > OfficialOrderingEntry.B)
    println(OfficialOrderingEntry.C <= OfficialOrderingEntry.A)
    println(OfficialOrderingEntry.A.compareTo(OfficialOrderingEntry.C))
    println(true < false)
    println(false < true)
    println(true > false)
}

fun main() {
    println("[enumAndBooleanOrdering]")
    caseEnumAndBooleanOrdering()
    println("[floating_predicate_shadowing]")
    caseFloatingPredicateShadowing()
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
    println("[floor_division]")
    caseFloorDivision()
    println("[customNumberSubclassDispatchesJvmConversionOverrides]")
    officialNumericResults.clear()
    caseCustomNumberSubclassDispatchesJvmConversionOverrides()
    check(officialNumericResults == listOf(
        "7", "7", "7", "7", "7", "7.0", "7.0", "1", "2", "3", "4", "5.0", "6.0", "7", "7", "7", "7", "7.0", "7.0"
    ))
    println("[m17UnsignedArraysBoxingGenericsAndCapture]")
    officialNumericResults.clear()
    caseM17UnsignedArraysBoxingGenericsAndCapture()
    check(officialNumericResults == listOf(
        "254", "255", "65535", "4294967294", "4294967295", "9223372036854775807", "509", "[4294967294, 4294967295]", "255", "255", "[0, 4294967295]", "true", "null", "4294967295", "3", "null", "4294967295", "true", "true", "false", "界", "127", "0", "1", "UInt", "Char", "unsignedIdentity", "4294967295"
    ))
    println("[unsignedArrayViewConversionsRunOnOfficialRuntime]")
    officialNumericResults.clear()
    caseUnsignedArrayViewConversionsRunOnOfficialRuntime()
    check(officialNumericResults == listOf(
        "254", "255", "-2", "3", "65534", "65535", "-2", "3", "4294967294", "4294967295", "-2", "3", "18446744073709551614", "18446744073709551615", "-2", "3", "-2"
    ))
}
