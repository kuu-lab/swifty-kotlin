// DIFF_JVM

import java.util.Calendar
import java.util.GregorianCalendar
import java.util.Locale
import java.util.TimeZone
import kotlin.math.*


// KUU-3902: a value class stringified through an `Any`/nullable slot must
// print its synthesized rendering once — `IC(s=OK)` — not wrap the nominal
// box again (`IC(s=IC(s=…))`, which used to recurse through the erased
// `Any.toString` bridge). Every direct-call site — println, interpolation,
// concat, `.toString()`, data-class fields — must unbox the slot back to the
// payload the member ABI expects.
@JvmInline value class IC(val s: Any)
@JvmInline value class II(val i: Int)
@JvmInline value class S(val s: String)
@JvmInline value class N(val x: String?)
@JvmInline value class D(val d: Double)
class Holder(val name: String) { override fun toString() = "H($name)" }
@JvmInline value class R(val c: Holder)
@JvmInline value class W(val s: Any) { override fun toString() = "W<$s>" }
data class DC(val v: IC?)

private fun case_kuu3902_boxed_value_class_tostring() {
    // Erased `Any` slots: the nominal/tagged box reaches kk_any_to_string.
    val ic: Any = IC("OK")
    println(ic)
    val ii: Any = II(42)
    println(ii)
    val s: Any = S("str")
    println(s)
    val n: Any = N("nullable")
    println(n)
    val n2: Any = N(null)
    println(n2)
    val r: Any = R(Holder("h"))
    println(r)
    val d: Any = D(1.5)
    println(d)
    val w: Any = W("w")
    println(w)

    // Non-null `V` slots already carry the payload representation.
    println(IC("direct"))
    println(II(7))
    println(S("ds"))
    println(N("dn"))
    println(R(Holder("dh")))
    println(D(2.5))

    // `V?` slots store the tagged/nominal box; println, interpolation,
    // concat and member calls must unbox before dispatching to V's own
    // toString.
    val icn: IC? = IC("nullable-slot")
    println(icn)
    println("interp: $icn")
    println("concat: " + icn)
    println(icn.toString())
    val i2: II? = II(9)
    println(i2)
    println("i2: $i2")
    println(i2.toString())
    val s2: S? = S("ns")
    println(s2)
    val n3: N? = N("nn")
    println(n3)
    val n4: N? = N(null)
    println(n4)
    val r2: R? = R(Holder("rh"))
    println(r2)
    println(DC(icn))
    val d2: D? = D(3.5)
    println(d2)

    // Null slots still render "null" through the same paths.
    val icnull: IC? = null
    println(icnull)
    val inull: II? = null
    println(inull)

    // Runtime-rendered containers hit the same nominal Any.toString bridge.
    println(listOf(icn))
    println(arrayOf(IC("e")).contentToString())

    // Payload reads and nominal equality are unaffected by rendering.
    println((ic as IC).s)
    println(icn?.s)
    println(ic == IC("OK"))
}

private fun Byte.keepSignedByte(): Byte = toByte()
private fun Short.keepSignedShort(): Short = toShort()
private fun Byte?.keepNullableByte(): Byte? = this?.toByte()
private fun Short?.keepNullableShort(): Short? = this?.toShort()
private fun Byte?.widenByte(): Short? = this?.toShort()
private fun boxedNarrowSignedIdentity(value: Any): Any? = when (value) {
    is Byte -> value.toByte()
    is Short -> value.toShort()
    else -> null
}
private fun case_narrow_signed_identity_preserves_value_and_null() {
    val bMin: Byte = -128
    val bMax: Byte = 127
    val sMin: Short = -32768
    val sMax: Short = 32767
    println(bMin.toByte())
    println(sMax.toShort())
    println(bMax.keepSignedByte())
    println(sMin.keepSignedShort())
    println(bMin.keepNullableByte())
    println(sMin.keepNullableShort())
    println((null as Byte?).keepNullableByte())
    println((null as Short?).keepNullableShort())
    println(boxedNarrowSignedIdentity(bMin))
    println(boxedNarrowSignedIdentity(sMin))
    println(bMin.widenByte())
    println((null as Byte?).widenByte())
}

private fun UByte.keepUnsignedByte(): UByte = toUByte()
private fun UShort.keepUnsignedShort(): UShort = toUShort()
private fun UInt.keepUnsignedInt(): UInt = toUInt()
private fun ULong.keepUnsignedLong(): ULong = toULong()
private fun unsignedSafe(b: UByte?, s: UShort?, i: UInt?, l: ULong?): String =
    "${b?.toUByte()}:${s?.toUShort()}:${i?.toUInt()}:${l?.toULong()}"
private fun unsignedFromAny(v: Any): Any? = when (v) {
    is UByte -> v.toUByte()
    is UShort -> v.toUShort()
    is UInt -> v.toUInt()
    is ULong -> v.toULong()
    else -> null
}
private fun unsignedLongSafe(v: ULong?): ULong? = v?.toULong()
private fun unsignedLongRedundant(v: ULong): ULong? = v?.toULong()
private fun signedCompatibility(v: ULong?): Long? = v?.toLong()
private fun unsignedCompatibility(v: Long?): ULong? = v?.toULong()
private fun case_unsigned_identity_preserves_value_and_nullable_tag() {
    val b: UByte = 255u
    val s: UShort = 65535u
    val i: UInt = 4294967295u
    val l: ULong = 18446744073709551615uL
    val sentinel: ULong = 9223372036854775808uL
    println("${b.toUByte()}:${s.toUShort()}:${i.toUInt()}:${l.toULong()}")
    println("${b.keepUnsignedByte()}:${s.keepUnsignedShort()}:${i.keepUnsignedInt()}:${l.keepUnsignedLong()}")
    println(unsignedSafe(b,s,i,l))
    println(unsignedSafe(null,s,null,sentinel))
    println(unsignedSafe(null,null,null,null))
    println("${unsignedFromAny(b)}:${unsignedFromAny(s)}:${unsignedFromAny(i)}:${unsignedFromAny(sentinel)}")
    println(unsignedLongSafe(sentinel))
    println(unsignedLongRedundant(sentinel))
    println(signedCompatibility(sentinel))
    println(unsignedCompatibility(Long.MIN_VALUE))
    println(signedCompatibility(null))
    println(unsignedCompatibility(null))
}

private fun Int.keepSignedInt(): Int = toInt()
private fun Long.keepSignedLong(): Long = toLong()
private fun Int?.keepNullableInt(): Int? = this?.toInt()
private fun Long?.keepNullableLong(): Long? = this?.toLong()
private fun Long.keepRedundantLong(): Long? = this?.toLong()
private fun signedWideIdentityFromAny(value: Any): Any? = when (value) {
    is Int -> value.toInt()
    is Long -> value.toLong()
    else -> null
}
private fun stillWiden(x: Int?): Long? = x?.toLong()
private fun stillNarrow(x: Long?): Int? = x?.toInt()
private fun case_signed_wide_identity_preserves_value_and_nullable_tag() {
    val iMin = Int.MIN_VALUE
    val iMax = Int.MAX_VALUE
    val lMin = Long.MIN_VALUE
    val lMax = Long.MAX_VALUE
    println("${iMin.toInt()}:${iMax.toInt()}:${lMin.toLong()}:${lMax.toLong()}")
    println("${iMin.keepSignedInt()}:${iMax.keepSignedInt()}:${lMin.keepSignedLong()}:${lMax.keepSignedLong()}")
    println("${iMin.keepNullableInt()}:${lMin.keepNullableLong()}:${lMin.keepRedundantLong()}")
    println("${(null as Int?).keepNullableInt()}:${(null as Long?).keepNullableLong()}")
    println("${signedWideIdentityFromAny(iMin)}:${signedWideIdentityFromAny(lMin)}")
    println("${stillWiden(iMin)}:${stillNarrow(lMax)}:${stillWiden(null)}:${stillNarrow(null)}")
}

private fun case_boxed_long_to_u_long_preserves_unsigned_equality() {
    val zero: Any = 0L
    val two: Any = 2L
    val negative: Any = -1L
    val minimum: Any = Long.MIN_VALUE
    println((zero as Long).toULong() == 0uL)
    println((two as Long).toULong() == 2uL)
    println((negative as Long).toULong() == ULong.MAX_VALUE)
    println((minimum as Long).toULong() == 9223372036854775808uL)
    val nullable: Long? = 2L
    println(nullable?.toULong() == 2uL)
}

private fun case_number_typed_primitive_dispatches_all_conversions() {
    val n: Number = 42
    println(n.toDouble())
    println(n.toFloat())
    println(n.toLong())
    println(n.toInt())
    println(n.toShort())
    println(n.toByte())

    val d: Number = 3.75
    println(d.toDouble())
    println(d.toFloat())
    println(d.toLong())
    println(d.toInt())
    println(d.toShort())
    println(d.toByte())
}

private fun caseIntegralMaxOfByteThreeArg() {
    val a: Byte = 3
    val b: Byte = 7
    val c: Byte = 5
    println(maxOf(a, b, c))
}

private fun caseIntegralMinMaxOfIntTwoArg() {
    val a = 8
    val b = 4
    println(maxOf(a, b))
    println(minOf(a, b))
}

private fun caseIntegralMaxOfLongTwoArg() {
    println(maxOf(3L, 7L))
    val a = 100L
    val b = 400L
    println(maxOf(a, b))
}

private fun caseIntegralMinOfByteTwoArg() {
    val a: Byte = 3
    val b: Byte = 7
    println(minOf(a, b))
}

private fun case_is_check_distinguishes_int_and_long_through_any() {
    val i: Any = 42
    println(i is Int)
    println(i is Long)

    val l: Any = 42L
    println(l is Long)
    println(l is Int)
}

private fun case_when_is_branch_distinguishes_int_and_long_through_any() {
    val i: Any = 42
    when (i) {
        is Long -> println("long")
        is Int -> println("int")
        else -> println("other")
    }
}

private fun case_safe_cast_returns_null_for_mismatched_numeric_type() {
    val i: Any = 42
    val asLong: Long? = i as? Long
    println(asLong)
    val asInt: Int? = i as? Int
    println(asInt)
}

private fun case_cast_throws_class_cast_exception_for_mismatched_numeric_type() {
    val i: Any = 42
    try {
        val l = i as Long
        println("no exception: " + l)
    } catch (e: ClassCastException) {
        println("caught")
    }
}

fun caseUtf8StringRoundTrip(): String {
    val text = "A€"
    val bytes = text.encodeToByteArray()
    return "${bytes.size}|${bytes.decodeToString()}|${text.reversed()}"
}

fun caseIntegerOverflowAndFormatting(): String {
    val overflow = Int.MAX_VALUE + 1
    val values = listOf(overflow, -7, 12)
    return values.joinToString("|") { "%+d".format(it) }
}

fun <T : UByte> asUByte(value: T): String = "OK"
fun <T : UShort> asUShort(value: T): String = "OK"
fun box(): String {
    if (asUByte(1u) != "OK") return "Fail UByte"
    if (asUShort(1u) != "OK") return "Fail UShort"
    return "OK"
}
private fun caseGenericUnsignedUpperBound() { println(box()) }

fun <T : UByte> explicitUByte(value: T): String = "OK"
fun <T : UShort> explicitUShort(value: T): String = "OK"
fun <T : UInt> inferredUInt(value: T): String = "OK"
fun concreteUByte(value: UByte): String = "OK"
fun unsignedUpperBoundPositiveBox(): String {
    if (explicitUByte<UByte>(1u) != "OK") return "Fail explicit UByte"
    if (explicitUShort<UShort>(1u) != "OK") return "Fail explicit UShort"
    if (inferredUInt(1u) != "OK") return "Fail UInt"
    if (concreteUByte(1u) != "OK") return "Fail concrete UByte"
    return "OK"
}
private fun caseGenericUnsignedUpperBoundPositive() { println(unsignedUpperBoundPositiveBox()) }

private fun case_unsigned_scalar_narrowing_conversions() {
    println(UInt.MAX_VALUE.toByte())
    println(UInt.MAX_VALUE.toShort())
    println(ULong.MAX_VALUE.toByte())
    println(ULong.MAX_VALUE.toShort())
    println(UByte.MAX_VALUE.toByte())
    println(UByte.MAX_VALUE.toShort())
    println(UShort.MAX_VALUE.toByte())
    println(UShort.MAX_VALUE.toShort())
}

private fun case_signed_unsigned_scalar_reinterpretation() {
    val n: Long = -1L
    println(n.toUInt())
    println(n.toUInt() == 4294967295u)
    println((-1).toUInt())
    println((-1).toLong().toUInt())
    println((n and 0xffffffffL).toInt().toUInt())
    println(4294967295u.toInt())
    println(2147483648u.toInt())
    println(4294967296uL.toInt())
}

private fun case_uint_companion_and_type_boundary_values() {
    val directMax: UInt = UInt.MAX_VALUE
    val directMin: UInt = UInt.MIN_VALUE
    val receiverMax: UInt = UInt.Companion.MAX_VALUE
    val receiverMin: UInt = UInt.Companion.MIN_VALUE
    println(directMax)
    println(directMin)
    println(receiverMax)
    println(receiverMin)
    println(UInt.MAX_VALUE + 1u)
    println(UInt.MIN_VALUE - 1u)
}

private fun case_uint_add_subtract_multiply_wraps() {
    println(UInt.MAX_VALUE + 1u)
    println(0u - 1u)
    println(UInt.MAX_VALUE * 2u)
}

private fun case_ulong_to_uint_truncation_and_control() {
    println(ULong.MAX_VALUE.toUInt())
    println(ULong.MAX_VALUE.toUInt() == UInt.MAX_VALUE)
    println(4294967301uL.toUInt())
    println(100uL.toUInt())
}

fun caseUnsignedNarrowingRegression(): String {
    val maximum = ULong.MAX_VALUE.toUInt()
    val wrapped = 4_294_967_301uL.toUInt()
    return "$maximum|${maximum == UInt.MAX_VALUE}|$wrapped"
}

@JvmInline private value class AnyMemberToken(val bits: Long) {
    override fun toString(): String = "token"
}

private class AnyMemberCustom {
    override fun toString(): String = "custom"
    override fun hashCode(): Int = 123
    override fun equals(other: Any?): Boolean = other is AnyMemberCustom
}

private fun anyMemberShowFloat(x: Float?): String = x.toString()
private fun anyMemberShowDouble(x: Double?): String = x.toString()
private fun anyMemberShowUnsigned(x: ULong?): String = x.toString()
private fun anyMemberShowToken(x: AnyMemberToken?): String = x.toString()
private fun anyMemberShowAny(x: Any?): String = x.toString()
private fun anyMemberHashAny(x: Any?): Int = x.hashCode()
private fun <T> anyMemberShowGeneric(x: T): String = x.toString()
private fun <T : Any> anyMemberHashGeneric(x: T): Int = x.hashCode()
private fun <T : Any> anyMemberEqualGeneric(x: T, other: Any?): Boolean = x.equals(other)

private fun caseAnyMemberDispatchRepresentations() {
    println(anyMemberShowFloat(null))
    println(anyMemberShowDouble(null))
    println(anyMemberShowUnsigned(null))
    println(anyMemberShowFloat(-0.0f))
    println(anyMemberShowDouble(-0.0))
    println(anyMemberShowUnsigned(1UL shl 63))
    println(anyMemberShowToken(null))
    println(anyMemberShowAny(null))
    println(anyMemberHashAny(null))
    println(anyMemberShowToken(AnyMemberToken(Long.MIN_VALUE)))
    val erased: Any = AnyMemberCustom()
    println(anyMemberShowAny(erased))
    println(anyMemberHashAny(erased))
    println(erased.equals(AnyMemberCustom()))
    println(anyMemberShowGeneric(12))
    println(anyMemberHashGeneric(12))
    println(anyMemberEqualGeneric(12, 12))
    println(String::class.equals(String::class))
    println(String::class.toString().contains("String"))
    println("string".toString())
}

fun caseBoxedNumericSentinels(): String {
    val boxed: Any = -0.0
    val nullable: Double? = -0.0
    val nullableValues = listOf<Double?>(-0.0, null, 1.0)
    val nullLong: Long? = null
    val nullDouble: Double? = null
    val nullUnsigned: ULong? = null
    return listOf(
        boxed, nullable, nullableValues.joinToString(","), Long.MIN_VALUE.hashCode(),
        (-0.0).hashCode(), 9_223_372_036_854_775_808uL.hashCode(),
        nullLong.hashCode(), nullDouble.hashCode(), nullUnsigned.hashCode(),
    ).joinToString("|")
}

// padStart/padEnd reject negative lengths with IllegalArgumentException.
private fun case_string_api_contract_negative_pad() {
    try {
        println("abc".padStart(-1))
    } catch (e: IllegalArgumentException) {
        println(e.message)
    }
    try {
        println("abc".padEnd(-2, '*'))
    } catch (e: IllegalArgumentException) {
        println(e.message)
    }
    println("abc".padStart(0))
    println("abc".padStart(5, '*'))
    println("abc".padEnd(5, '*'))
}

fun printLength(cs: CharSequence) {
    println(cs.length)
}

fun caseCharSequenceMemberAccess() {
    printLength("hello")
    val cs: CharSequence = "world!"
    println(cs.length)
    println(cs.get(1))
    println(cs[2])
    println(cs.subSequence(1, 3))
    val sb: CharSequence = StringBuilder("abc")
    println(sb.length)
    println(sb.get(1))
    println(sb[2])
}

private fun case_string_builder() {
    // insert(index, value)
    println(StringBuilder("hello").insert(5, " world").toString())

    // delete(start, end)
    println(StringBuilder("hello world").delete(5, 11).toString())

    // reverse()
    println(StringBuilder("abc").reverse().toString())

    // setCharAt(index, char)
    val sb = StringBuilder("hello")
    sb.setCharAt(0, 'H')
    println(sb.toString())

    // get(index) — Kotlin uses get(index) or [index]; charAt does not exist in Kotlin
    val sb2 = StringBuilder("Kotlin")
    println(sb2.get(0))

    // replace(start, end, str)
    println(StringBuilder("hello world").replace(6, 11, "Kotlin").toString())

    // capacity() returns a value >= length
    val sb3 = StringBuilder("hi")
    println(sb3.capacity() >= sb3.length)

    // Reserving capacity must leave the contents unchanged.
    sb3.ensureCapacity(100)
    println(sb3.toString())

    // Trimming storage must leave the contents unchanged.
    sb3.trimToSize()
    println(sb3.toString())
}

private fun case_string_builder_capacity() {
    // KUU-1065: explicit capacity and ensureCapacity must reserve real storage.
    println(StringBuilder(100).capacity())
    val reserved = StringBuilder()
    reserved.ensureCapacity(200)
    println(reserved.capacity())
    println(reserved.length)

    println(StringBuilder().capacity())
    println(StringBuilder(0).capacity())
    println(StringBuilder(1).capacity())
    println(StringBuilder("abc").capacity())
    println(StringBuilder("a😀b").capacity())
    val sequence: CharSequence = StringBuilder("a😀b")
    println(StringBuilder(sequence).capacity())

    try {
        StringBuilder(-1)
        println("negative-missed")
    } catch (_: NegativeArraySizeException) {
        println("negative-caught")
    }

    reserved.append("abc")
    reserved.ensureCapacity(-1)
    reserved.ensureCapacity(0)
    reserved.ensureCapacity(100)
    reserved.ensureCapacity(200)
    println(reserved.capacity())
    println(reserved.toString())
    reserved.clear()
    println(reserved.capacity())
    println(reserved.length)

    val grown = StringBuilder()
    grown.ensureCapacity(17)
    println(grown.capacity())
    grown.append("abcdefghijklmnopqrst")
    println(grown.capacity())
    grown.delete(0, 19)
    println(grown.capacity())
    grown.trimToSize()
    println(grown.capacity())
    println(grown.toString())
    grown.append('x')
    println(grown.capacity())
    grown.clear()
    grown.trimToSize()
    println(grown.capacity())
    grown.append('a')
    println(grown.capacity())

    val appended = StringBuilder()
    appended.append("abcdefghijklmnopqrst")
    println(appended.capacity())

    val chars = StringBuilder(1)
    chars.append(charArrayOf('a', 'b', 'c'))
    println(chars.capacity())
    chars.insert(1, charArrayOf('x', 'y', 'z'))
    println(chars.capacity())
    println(chars.toString())

    val ranged = StringBuilder(0)
    ranged.appendRange("abcdef", 1, 5)
    println(ranged.capacity())
    ranged.insert(2, "12345")
    println(ranged.capacity())
    println(ranged.toString())

    val resized = StringBuilder(2).append("ab")
    resized.setLength(20)
    println(resized.capacity())
    println(resized.length)
    resized.setLength(1)
    println(resized.capacity())
    println(resized.toString())
    resized.trimToSize()
    println(resized.capacity())

    val replaced = StringBuilder(4).append("abcd")
    replaced.replace(1, 3, "0123456789")
    println(replaced.capacity())
    println(replaced.toString())
    replaced.deleteCharAt(0)
    replaced.reverse()
    println(replaced.capacity())
    println(replaced.toString())

    println(buildString(100) {
        println(capacity())
        ensureCapacity(200)
        println(capacity())
        append("ok")
    })
}

private fun case_string_builder_index_out_of_bounds() {
    try {
        StringBuilder("hello").insert(99, "x")
        println("insert: no exception")
    } catch (e: IndexOutOfBoundsException) {
        println("insert: caught")
    }

    try {
        StringBuilder("hello").insert(99, 'x')
        println("insertChar: no exception")
    } catch (e: IndexOutOfBoundsException) {
        println("insertChar: caught")
    }

    try {
        StringBuilder("hello").insert(99, true)
        println("insertBoolean: no exception")
    } catch (e: IndexOutOfBoundsException) {
        println("insertBoolean: caught")
    }

    try {
        StringBuilder("hello").insert(99, 3.14f)
        println("insertFloat: no exception")
    } catch (e: IndexOutOfBoundsException) {
        println("insertFloat: caught")
    }

    try {
        StringBuilder("hello").insert(99, 2.718)
        println("insertDouble: no exception")
    } catch (e: IndexOutOfBoundsException) {
        println("insertDouble: caught")
    }

    try {
        StringBuilder("hello").delete(99, 100)
        println("delete: no exception")
    } catch (e: IndexOutOfBoundsException) {
        println("delete: caught")
    }

    try {
        StringBuilder("hello").deleteCharAt(99)
        println("deleteCharAt: no exception")
    } catch (e: IndexOutOfBoundsException) {
        println("deleteCharAt: caught")
    }

    try {
        StringBuilder("hello").get(99)
        println("get: no exception")
    } catch (e: IndexOutOfBoundsException) {
        println("get: caught")
    }

    try {
        StringBuilder("hello").setCharAt(99, 'x')
        println("setCharAt: no exception")
    } catch (e: IndexOutOfBoundsException) {
        println("setCharAt: caught")
    }

    try {
        StringBuilder("hello").replace(99, 100, "x")
        println("replace: no exception")
    } catch (e: IndexOutOfBoundsException) {
        println("replace: caught")
    }
    val bounds = StringBuilder("hello")
    println(bounds.substring(5))
    println(bounds.substring(2, 4))
    println(bounds.replace(3, 99, "X"))
    try {
        bounds.substring(3, 2)
        println("substring: no exception")
    } catch (e: IndexOutOfBoundsException) {
        println("substring: caught")
    }
    try {
        bounds.insertRange(-1, "X", 0, 1)
        println("insertRange: no exception")
    } catch (e: IndexOutOfBoundsException) {
        println("insertRange: caught")
    }
}

private fun case_string_builder_insert_typed() {
    // insert(Int, Char)
    val sb1 = StringBuilder("hello")
    sb1.insert(0, '!')
    println(sb1.toString())

    // insert(Int, Boolean)
    val sb2 = StringBuilder("is ")
    sb2.insert(3, true)
    println(sb2.toString())

    // insert(Int, Int)
    val sb3 = StringBuilder("value: ")
    sb3.insert(7, 42)
    println(sb3.toString())

    // insert(Int, Long)
    val sb4 = StringBuilder("long: ")
    sb4.insert(6, 1234567890123L)
    println(sb4.toString())

    // insert(Int, Float)
    val sb5 = StringBuilder("pi: ")
    sb5.insert(4, 3.14f)
    println(sb5.toString())

    // insert(Int, Double)
    val sb6 = StringBuilder("e: ")
    sb6.insert(3, 2.718)
    println(sb6.toString())

    // insert(Int, String?)
    val sb7 = StringBuilder("ac")
    sb7.insert(1, "b")
    println(sb7.toString())

    // chained inserts
    val sb8 = StringBuilder("bd")
    sb8.insert(0, "a").insert(2, "c")
    println(sb8.toString())
}

private fun case_string_chunked_windowed() {
    // === String.chunked(size) ===
    // Basic chunked
    println("abcdef".chunked(2))
    println("abcdefg".chunked(3))
    println("abcde".chunked(1))
    println("abcde".chunked(5))
    println("abcde".chunked(10))

    // Empty string
    println("".chunked(3))

    // Single character chunks
    println("abc".chunked(1))

    // Chunk size equals string length
    println("hello".chunked(5))

    // Chunk size greater than string length
    println("hi".chunked(100))

    // Various sizes
    println("abcdefghij".chunked(3))
    println("abcdefghij".chunked(4))

    // Verify list type behavior
    val chunks = "abcdef".chunked(2)
    println(chunks.size)
    println(chunks[0])
    println(chunks[1])
    println(chunks[2])

    // Partial last chunk
    val partial = "abcde".chunked(2)
    println(partial)
    println(partial.size)
    println(partial.last())

    // CharSequence.chunkedSequence(size)
    val chars: CharSequence = "abcdef"
    println(chars.chunkedSequence(2).toList())
    println(chars.chunkedSequence(4).toList())
    println("".chunkedSequence(3).toList())
    println(chars.chunkedSequence(2) { "" + it + "!" }.toList())
    println("abcdef".chunkedSequence(3) { "" + it }.toList())
    println(chars.windowedSequence(3, 2, false).toList())
    println(chars.windowedSequence(3, 2, true).toList())
    println("ab".windowedSequence(5, 1, true).toList())
    println(chars.windowedSequence(3, 2, true) { it.length }.toList())
    println("ab".windowedSequence(5, 1, true) { it.length }.toList())


    // Large chunk size
    println("x".chunked(1))
    println("xy".chunked(5))

    // chunked with transform
    println("abcdef".chunked(2) { it.toString().uppercase() })
    println("abcdefg".chunked(3) { it.length })

    // === windowed: basic ===
    println("abcde".windowed(3, 1))
    println("abcde".windowed(3, 2))
    println("abcde".windowed(2, 1))
    println("abcde".windowed(5, 1))

    // windowed: step larger than size
    println("abcdef".windowed(2, 3))

    // windowed: partialWindows = false (default)
    println("abcde".windowed(3, 2, false))

    // windowed: partialWindows = true
    println("abcde".windowed(3, 2, true))
    println("abcdef".windowed(4, 3, true))
    println("abcdefg".windowed(3, 2, true))

    // windowed: size equals string length
    println("abc".windowed(3, 1))
    println("abc".windowed(3, 1, true))

    // windowed: size > string length, partialWindows false
    println("ab".windowed(5, 1))

    // windowed: size > string length, partialWindows true
    println("ab".windowed(5, 1, true))

    // windowed: step = 1 (sliding window)
    println("hello".windowed(2))
    println("hello".windowed(3))

    // windowed with transform
    println("abcde".windowed(3, 2, true) { it.length })

    // windowed: empty string
    println("".windowed(3, 1))
    println("".windowed(3, 1, true))

    // windowed: single char
    println("x".windowed(1, 1))
    println("x".windowed(1, 1, true))

    // windowed: large step
    println("abcdefghij".windowed(2, 5))
    println("abcdefghij".windowed(2, 5, true))

    // windowed: step equals size (non-overlapping)
    println("abcdef".windowed(2, 2))
    println("abcdefg".windowed(2, 2))
    println("abcdefg".windowed(2, 2, true))
}

private fun case_string_compareto() {
    println("abc".compareTo("abc"))
    println("abc".compareTo("def"))
    println("def".compareTo("abc"))
    println("abc".compareTo("ABC", true))
    println("abc".compareTo("ABC", false))
}

private fun case_string_contains() {
    val s = "Hello World Hello"
    println(s.contains("World"))
    println(s.contains("world"))
    println(s.contains("world", true))
    println(s.contains("world", false))
    println(s.contains(""))
    println(s.contains("", true))
    println(s.contains("xyz"))
    println("Hello" in s)
    println("xyz" in s)
    val cs: CharSequence = s
    println(cs.contains("World"))
    println(cs.contains("world", true))

    println("hello world".contains(""))
}


private var calls = 0
private fun nextChars(): CharArray? {
    calls++
    return charArrayOf('x')
}

private class Named {
    fun concatToString(): String = "custom"
}

fun caseKuu3702CharArrayConcatSafeCall() {
    val chars: CharArray? = charArrayOf('h', 'i')
    val missing: CharArray? = null
    println(chars?.concatToString())
    println(missing?.concatToString())
    println(charArrayOf('o', 'k').concatToString())
    val named: Named? = Named()
    val absent: Named? = null
    println(named?.concatToString())
    println(absent?.concatToString())
    println(nextChars()?.concatToString())
    println(calls)
    val unicode = CharArray(3)
    unicode[0] = '\uD83D'
    unicode[1] = '\uDE80'
    unicode[2] = '界'
    println(unicode.concatToString())
    println(CharArray(0).concatToString())
}

private fun case_string_conversions() {
    println("true".toBooleanStrictOrNull())   // true
    println("false".toBooleanStrictOrNull())  // false
    println("yes".toBooleanStrictOrNull())    // null
    println("True".toBooleanStrictOrNull())   // null (strict = case-sensitive)

    println("127".toByte())    // 127
    println("-128".toByte())   // -128
    println("200".toByteOrNull())  // null (out of range)

    println("32767".toShort())  // 32767
    println("32767".toShortOrNull())  // 32767
    println("99999".toShortOrNull())  // null (out of Short range)
    println("abc".toShortOrNull())  // null
}

private fun case_string_decode_to_string_jvm() {
    println(byteArrayOf(65, 66).decodeToString())
    println(byteArrayOf(0xE3.toByte(), 0x81.toByte(), 0x82.toByte()).decodeToString())
    println(byteArrayOf().decodeToString())

    val malformed = byteArrayOf(0xC3.toByte(), 0x28)
    println(malformed.decodeToString())
}

private fun case_string_equality_content() {
    val nullableNull: String? = null
    val nullableA: String? = "abc"
    val nullableUpper: String? = "ABC"

    println("abc".equals("abc"))
    println("abc".equals("ABC"))
    println("abc".equals("ABC", true))
    println("abc".equals("ABC", false))
    println("abc".equals(null))
    println(nullableNull.contentEquals(null))
    println(nullableNull.contentEquals(nullableA))
    println(nullableA.contentEquals(nullableUpper))
    println(nullableA.contentEquals(nullableUpper, true))
    println(nullableA.contentEquals(nullableUpper, false))

    val accented: CharSequence? = "é🌟"
    val same: CharSequence? = StringBuilder("é🌟")
    val other: CharSequence? = "É🌟"
    println(accented.contentEquals(same))
    println(accented.contentEquals(other))
    println(accented.contentEquals(other, true))
}

private fun case_string_find() {
    val text = "a1b2"
    println(text.find { it >= '0' && it <= '9' })
    println(text.findLast { it >= '0' && it <= '9' })
    println(text.find { it == 'z' })
    println("".find { true })

    val chars = "Kotlin"
    println(chars.find { it == 't' })
    println(chars.findLast { it == 'o' })
}

private fun case_string_fold() {
    val s = "Hello"

    println(s.fold(0) { acc, c -> acc + c.code })
    println(s.fold("") { acc, c -> acc + c.uppercaseChar() })
    println("".fold(42) { acc, c -> acc + c.code })

    println(s.foldIndexed(0) { index, acc, c -> acc + index * c.code })
    println(s.foldIndexed("") { index, acc, c -> "$acc$index:$c " })
    println("".foldIndexed(-1) { index, acc, c -> acc + index })

    println(s.foldRight(0) { c, acc -> acc + c.code })
    println(s.foldRight("") { c, acc -> acc + c.uppercaseChar() })
    println("".foldRight(42) { c, acc -> acc + c.code })

    println(s.foldRightIndexed(0) { index, c, acc -> acc + index * c.code })
    println(s.foldRightIndexed("") { index, c, acc -> "$acc$index:$c " })
    println("".foldRightIndexed(-1) { index, c, acc -> acc + index })
}

// JVM source/artifact routing regression.
private fun caseKuu1767BareHexFormatAssignment() {
    val format = HexFormat {
        bytes {
            bytesPerLine = 5
            bytesPerGroup = 2
            bytePrefix = "["
            byteSuffix = "]"
            var lineRejected = false
            try {
                bytesPerLine = 0
            } catch (failure: IllegalArgumentException) {
                lineRejected = true
            }
            println(lineRejected)
            println(bytesPerLine)
            var prefixRejected = false
            try {
                bytePrefix = "\n"
            } catch (failure: IllegalArgumentException) {
                prefixRejected = true
            }
            println(prefixRejected)
            println(bytePrefix)
        }
    }
    println(format.bytes.bytesPerLine)
    println(format.bytes.bytePrefix)
    println(byteArrayOf(1, 2).toHexString(format))
}

private fun case_string_format_boolean() {
    println("%b %B".format(true, false))
    println("%b %b".format("", 0))
}

// String.format is a companion member in the Kotlin stdlib. The real stdlib
// ships it @InlineOnly (no bytecode), so the compiler must still bind the
// companion overload and lower it to java/lang/String.format. Previously the
// call fell back to the String.format extension and coerced the companion
// object to String, crashing with a ClassCastException at runtime.
private fun case_string_format_companion() {
    println(String.format("%08x", 255))
    println(String.format("%s-%d", "ab", 7))
    println(String.format("%.2f", 3.14159))
    println(String.format("%s", null))
}

private fun case_string_format_decimal_rounding() {
    println("%.2f".format(1.005))
    println("%.1f".format(0.25))
    println("%.1f".format(0.35))
    println("%.0f".format(0.5))
    println("%.0f".format(2.5))
    println("%.2f".format(2.675))
    println("%.3f".format(1.0005))
    println("%.20f".format(0.1))
    println("%.2e".format(1.005))
    println("%.17g".format(0.1))
}

private fun escaped(value: String): String = value.replace("\r", "\\r").replace("\n", "\\n")

private fun getInt(builder: HexFormat.BytesHexFormat.Builder, name: String): Int =
    if (name == "bytesPerLine") builder.bytesPerLine else builder.bytesPerGroup

private fun setInt(builder: HexFormat.BytesHexFormat.Builder, name: String, value: Int) {
    if (name == "bytesPerLine") builder.bytesPerLine = value else builder.bytesPerGroup = value
}

private fun rejectInt(builder: HexFormat.BytesHexFormat.Builder, name: String, value: Int) {
    val previous = getInt(builder, name)
    var rejected = false
    try {
        setInt(builder, name, value)
    } catch (failure: IllegalArgumentException) {
        rejected = true
        check(failure.message == "Non-positive values are prohibited for $name, but was $value")
    }
    check(rejected)
    check(getInt(builder, name) == previous)
    println("$name=$value|IllegalArgumentException|unchanged")
}

private fun getToken(builder: HexFormat.BytesHexFormat.Builder, name: String): String = when (name) {
    "byteSeparator" -> builder.byteSeparator
    "bytePrefix" -> builder.bytePrefix
    else -> builder.byteSuffix
}

private fun setToken(builder: HexFormat.BytesHexFormat.Builder, name: String, value: String) {
    when (name) {
        "byteSeparator" -> builder.byteSeparator = value
        "bytePrefix" -> builder.bytePrefix = value
        else -> builder.byteSuffix = value
    }
}

private fun rejectToken(builder: HexFormat.BytesHexFormat.Builder, name: String, value: String) {
    val previous = getToken(builder, name)
    var rejected = false
    try {
        setToken(builder, name, value)
    } catch (failure: IllegalArgumentException) {
        rejected = true
        check(failure.message == "LF and CR characters are prohibited in $name, but was $value")
    }
    check(rejected)
    check(getToken(builder, name) == previous)
    println("$name=${escaped(value)}|IllegalArgumentException|unchanged")
}

private fun hexFormatEarlyReturn(): String {
    HexFormat { return "early" }
    return "late"
}

private fun caseKuu1767HexValidation() {
    val format = HexFormat {
        bytes {
            check(bytesPerLine == Int.MAX_VALUE && bytesPerGroup == Int.MAX_VALUE)
            check(groupSeparator == "  " && byteSeparator == "" && bytePrefix == "" && byteSuffix == "")
            println("defaults=ok")
            bytesPerLine = 1
            bytesPerGroup = 1
            bytesPerLine = Int.MAX_VALUE
            bytesPerGroup = Int.MAX_VALUE
            bytesPerLine = 5
            bytesPerGroup = 2
            println("positive=ok")

            // Explicit-receiver assignments in helpers complement bare-name DSL assignments.
            rejectInt(this, "bytesPerLine", 0)
            rejectInt(this, "bytesPerLine", -1)
            rejectInt(this, "bytesPerGroup", 0)
            rejectInt(this, "bytesPerGroup", -1)
            byteSeparator = ":"
            bytePrefix = "["
            byteSuffix = "]"
            for (name in arrayOf("byteSeparator", "bytePrefix", "byteSuffix")) {
                for (value in arrayOf("\r", "\n", "x\rY", "x\nY", "x\r\nY")) {
                    rejectToken(this, name, value)
                }
            }

            // Kotlin 2.3.10 deliberately has no CR/LF validation on this property.
            for (value in arrayOf("\r", "\n", "x\rY", "x\nY", "x\r\nY")) {
                groupSeparator = value
                check(groupSeparator == value)
                println("groupSeparator=${escaped(value)}|accepted")
            }
            groupSeparator = " | "
        }
    }
    check(format.bytes.bytesPerLine == 5 && format.bytes.bytesPerGroup == 2)
    check(format.bytes.byteSeparator == ":" && format.bytes.bytePrefix == "[" && format.bytes.byteSuffix == "]")
    val data = byteArrayOf(0, 1, 2, 3, 4, 5)
    check(hexFormatEarlyReturn() == "early")
    val encoded = data.toHexString(format)
    check(encoded == "[00]:[01] | [02]:[03] | [04]\n[05]")
    check(encoded.hexToByteArray(format).contentEquals(data))
    check(encoded.replace("\n", "\r").hexToByteArray(format).contentEquals(data))
    check(encoded.replace("\n", "\r\n").hexToByteArray(format).contentEquals(data))
    println("grouped=${escaped(encoded)}|LF-CR-CRLF-roundtrip")

    val newlineGroups = HexFormat { bytes { bytesPerGroup = 2; groupSeparator = "\r\n" } }
    val withNewlineGroups = data.toHexString(newlineGroups)
    check(withNewlineGroups == "0001\r\n0203\r\n0405")
    check(withNewlineGroups.hexToByteArray(newlineGroups).contentEquals(data))
    println("newlineGroups=${escaped(withNewlineGroups)}|roundtrip")

    val caseInsensitiveTokens = HexFormat {
        bytes {
            bytesPerGroup = 2
            groupSeparator = "r"
            byteSeparator = "q"
            bytePrefix = "a"
            byteSuffix = "b"
        }
    }
    check("A00BQA01BRA02BQA03BRA04BQA05B".hexToByteArray(caseInsensitiveTokens).contentEquals(data))

    val numberTokens = HexFormat { number { prefix = "0x"; suffix = "h" } }
    check("0XffH".hexToInt(numberTokens) == 255)
}

private fun case_string_format_integer_width() {
    println("%x".format(-1))
    println("%x".format(-1L))
    println("%X".format(-1))
    println("%o".format(-8))
    println("%o".format(-8L))
    println("%X".format(255))
    println("%o".format(8))
}

private fun case_string_format_java_compat() {
    println("%g".format(0.0001234))
    println("%f".format(Double.NaN))
    println("%.2f".format(Double.POSITIVE_INFINITY))
    println("%(d".format(-5))
    println("%a".format(1.0))
}

private fun case_string_format_null() {
    val x: Any? = null
    println("%s:%s".format(x, "ok"))
}

private fun case_string_format_positional() {
    println("%2\$s:%1\$d".format(7, "age"))
}

private fun case_string_format_spread() {
    val values = arrayOf("left", "right")
    println("%s %s".format(*values))

    val mixed = arrayOf("age", "7")
    println("%s:%s".format(*mixed))
}

private fun case_string_format_string_precision() {
    fun codes(value: String) = value.map { it.code }.joinToString(",")

    // U+10000 is two UTF-16 units; precision 3 cuts after the high surrogate.
    val supplementary = "ab\uD800\uDC00cd"
    println(codes("%.3s".format(supplementary)))
    println(codes("%.2s".format(supplementary)))
    println(codes("%.4s".format(supplementary)))

    // NFD "é" is e + combining acute (two UTF-16 units).
    val combining = "e\u0301abc"
    println(codes("%.3s".format(combining)))
    println(codes("%.1s".format(combining)))

    println("%.3s".format("hello"))
    println("%.0s".format("hello").length)
    println("%.10s".format("hi"))
    println("%.2S".format("abcd"))
}

private fun case_string_get() {
    val s = "hello"
    println(s.get(0))
    println(s.get(1))
    println(s.get(4))
    println(s[0])
    println(s[1])
    println(s[4])
}

private fun case_string_hof_scalars() {
    val text = "abca"
    val charSequence: CharSequence = text

    class MutablePredicateText(initial: String) : CharSequence {
        var value = initial
        val events = mutableListOf<String>()
        override val length: Int
            get() { events.add("length:${value.length}"); return value.length }
        override fun get(index: Int): Char {
            events.add("get:$index")
            return value[index]
        }
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = error("unexpected subsequence")
    }
    fun observePredicate(mode: String, initial: String, mutate: String?, match: Int, throws: Boolean = false) {
        val input = MutablePredicateText(initial)
        val visited = mutableListOf<Int>()
        val predicate = { c: Char ->
            visited.add(c.code)
            if (visited.size == 1 && mutate != null) input.value = mutate
            if (throws && c == 'b') throw IllegalStateException("predicate:$mode")
            if (mode == "all") c.code != match else c.code == match
        }
        try {
            when (mode) {
                "any" -> println(input.any(predicate))
                "all" -> println(input.all(predicate))
                else -> println(input.count(predicate))
            }
        } catch (_: IndexOutOfBoundsException) {
            println("index-error")
        } catch (error: IllegalStateException) {
            println(error.message)
        }
        println(visited)
        println(input.events)
    }
    for (mode in listOf("any", "all", "count")) {
        observePredicate(mode, "a", "ab", 'b'.code)
        observePredicate(mode, "abc", "a", if (mode == "count") 'a'.code else 'z'.code)
        observePredicate(mode, "abc", "abcd", 'a'.code)
        observePredicate(mode, "😀", null, 56832)
        observePredicate(mode, "", null, 'a'.code)
        observePredicate(mode, "abc", null, 'z'.code, true)
    }
    fun escapeAny(input: MutablePredicateText): Int {
        input.any { if (it == 'b') return it.code; false }
        return -1
    }
    fun escapeAll(input: MutablePredicateText): Int {
        input.all { if (it == 'b') return it.code; true }
        return -1
    }
    fun escapeCount(input: MutablePredicateText): Int {
        input.count { if (it == 'b') return it.code; false }
        return -1
    }
    val anyEscape = MutablePredicateText("abc")
    println(escapeAny(anyEscape))
    println(anyEscape.events)
    val allEscape = MutablePredicateText("abc")
    println(escapeAll(allEscape))
    println(allEscape.events)
    val countEscape = MutablePredicateText("abc")
    println(escapeCount(countEscape))
    println(countEscape.events)

    println(text.count { it == 'a' })
    println(charSequence.count { it > 'b' })
    println("".any { true })
    println(text.any { it == 'c' })
    println(charSequence.all { it >= 'a' && it <= 'z' })
    println(text.none { it == 'z' })
    class MutableNoneText(initial: String) : CharSequence {
        var value = initial
        val events = mutableListOf<String>()
        override val length: Int
            get() { events.add("length:${value.length}"); return value.length }
        override fun get(index: Int): Char {
            events.add("get:$index")
            return value[index]
        }
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = error("unexpected subsequence")
    }
    fun observeNone(initial: String, mutate: String?, match: Int) {
        val input = MutableNoneText(initial)
        val visited = mutableListOf<Int>()
        try {
            println(input.none { c ->
                visited.add(c.code)
                if (visited.size == 1 && mutate != null) input.value = mutate
                c.code == match
            })
        } catch (_: IndexOutOfBoundsException) {
            println("index-error")
        }
        println(visited)
        println(input.events)
    }
    observeNone("a", "ab", 'b'.code)
    observeNone("abc", "a", 'z'.code)
    observeNone("abc", "abcd", 'a'.code)
    observeNone("😀", null, 56832)
    observeNone("", null, 'a'.code)
    fun escapeNone(input: MutableNoneText): Int {
        input.none { if (it == 'b') return it.code; false }
        return -1
    }
    val escaped = MutableNoneText("abc")
    println(escapeNone(escaped))
    println(escaped.events)
    val throwing = MutableNoneText("abc")
    try {
        throwing.none { if (it == 'b') throw IllegalStateException("predicate"); false }
        println("unexpected")
    } catch (error: IllegalStateException) {
        println(error.message)
    }
    println(throwing.events)
    println(text.indexOfFirst { it == 'c' })
    println(charSequence.indexOfLast { it == 'a' })
}

private fun case_string_indent() {
    val text = "Hello\nWorld"
    val block = "\n    Hello\n      World\n"
    val margin = "\n    |Hello\n    |World\n"
    println(block.trimIndent())
    println(margin.trimMargin())
    println(margin.trimMargin("|"))
    println(text.prependIndent())
    println(text.prependIndent("  "))
    println(text.prependIndent(">>"))
    // Blank-line semantics (kotlin.stdlib): shorter blank → indent only;
    // blank already >= indent length is preserved unchanged.
    println("a\n\nb".prependIndent("  "))
    println("a\n  \nb".prependIndent(" "))
    println("  Hello\n  World".replaceIndent("    "))
    println("  Hello\n  World".replaceIndent())
    println(margin.replaceIndentByMargin("> ", "|"))
    println(margin.replaceIndentByMargin())
}

private fun case_string_index_out_of_bounds_exception() {
    try {
        "abc"[5]
    } catch (e: StringIndexOutOfBoundsException) {
        println("SIOOBE")
    } catch (e: IndexOutOfBoundsException) {
        println("IOOBE")
    }

    try {
        "abc"[-1]
    } catch (e: ArrayIndexOutOfBoundsException) {
        println("wrong array sibling")
    } catch (e: java.lang.StringIndexOutOfBoundsException) {
        println("qualified SIOOBE")
    }

    try {
        "abc"[3]
    } catch (e: IndexOutOfBoundsException) {
        println("parent")
    }

    try {
        throw ArrayIndexOutOfBoundsException("array")
    } catch (e: StringIndexOutOfBoundsException) {
        println("wrong string sibling")
    } catch (e: IndexOutOfBoundsException) {
        println("array parent")
    }

    println(StringIndexOutOfBoundsException().message)
    println(StringIndexOutOfBoundsException("explicit").message)
    println(StringIndexOutOfBoundsException(null).message)
    println(StringIndexOutOfBoundsException(-5).message)
    println(StringIndexOutOfBoundsException(Int.MIN_VALUE).message)
    println(StringIndexOutOfBoundsException(Int.MAX_VALUE).message)

    try {
        throw StringIndexOutOfBoundsException(5)
    } catch (e: StringIndexOutOfBoundsException) {
        println(e.message)
        println(e is IndexOutOfBoundsException)
    }

    val value: Throwable = StringIndexOutOfBoundsException("typed")
    println(value is StringIndexOutOfBoundsException)
    println(value is IndexOutOfBoundsException)
    println(value is ArrayIndexOutOfBoundsException)
    println((value as java.lang.StringIndexOutOfBoundsException).message)
    try {
        throw StringIndexOutOfBoundsException("thrown")
    } catch (e: IllegalArgumentException) {
        println("wrong unrelated sibling")
    } catch (e: StringIndexOutOfBoundsException) {
        println(e.message)
    }
}

private fun case_string_indexof_advanced() {
    val s = "hello world hello"
    println(s.indexOf("hello"))
    println(s.lastIndexOf("hello"))
    println(s.indexOf("hello", 1))
    println(s.indexOf("xyz"))
    println(s.indexOfFirst { it == 'o' })
    println(s.indexOfLast { it == 'o' })
    println(s.indexOfFirst { it == 'z' })
}

private fun case_string_indexof_char() {
    val text: CharSequence = "Kotlin"
    println(text.indexOf('o', 0, false))
    println(text.indexOf('k', 0, true))
    println("hello".indexOf('l', 0, false))
    println("hello".indexOf('l', 3, false))
    println("hello".indexOf('l', 4, false))
    println("hello".indexOf('x', 0, false))
    println("hello".indexOf('H', 0, true))
    println("".indexOf('a', 0, false))
    println("abc".indexOf('a', -1, false))
    println("abc".indexOf('a', 5, false))
    println("abc".indexOf('a'))
}

private fun case_string_indexoffirst_indexoflast() {
    val s = "banana"
    println(s.indexOfFirst { it == 'a' })
    println(s.indexOfLast { it == 'a' })
    println(s.indexOfFirst { it == 'z' })
    println(s.indexOfLast { it == 'z' })
    println("".indexOfFirst { it == 'a' })
    println("".indexOfLast { it == 'a' })
    val cs: CharSequence = s
    println(cs.indexOfFirst { it == 'n' })
    println(cs.indexOfLast { it == 'n' })
    println(s.indexOfFirst { it.isUpperCase() })
}

// SLOP-007: `CharSequence.isBlank` in the bundled stdlib used an ASCII-only
// private whitespace helper (space/tab/LF/CR), so vertical tab (U+000B), the
// 0x1C-0x1F separators, and NBSP (U+00A0, SPACE_SEPARATOR category) were not
// treated as blank, unlike kotlinc. This case pins the Unicode-aware behavior
// after delegating to Char.isWhitespace() (CharPredicates.kt).

private fun case_string_is_blank_unicode() {
    println("\u000B".isBlank())
    println("\u00A0 ".isBlank())
    println("\u001C".isBlank())
    println(" \t\r\n".isBlank())
    println("".isBlank())
    println("x ".isBlank())
    println("\u000B".isNotBlank())
    val blankOnly: String? = "\u00A0\u000B "
    println(blankOnly.isNullOrBlank())
    val absent: String? = null
    println(absent.isNullOrBlank())
}

private fun case_string_is_char_sequence_runtime_built() {
    val concatenated = "he" + "llo"
    println(concatenated is CharSequence)
    println(StringBuilder("x").toString() is CharSequence)
    println(buildString { append("y") } is CharSequence)
    println(concatenated is Comparable<*>)
    val erased: Any = concatenated
    println(erased is CharSequence)
    println(erased is List<*>)
    println("literal" is CharSequence)
}

private fun case_string_is_empty_blank() {
    println(if ("".isEmpty()) "true" else "false")
    println(if ("x".isEmpty()) "true" else "false")
    println(if ("  ".isBlank()) "true" else "false")
    println(if ("x".isBlank()) "true" else "false")
    println(if ("".isNotEmpty()) "true" else "false")
    println(if ("x".isNotBlank()) "true" else "false")
}

private fun case_string_lastindexof_char() {
    val text: CharSequence = "Kotlin"
    println(text.lastIndexOf('o', 5, false))
    println(text.lastIndexOf('k', 5, true))
    println("hello".lastIndexOf('l', 4, false))
    println("hello".lastIndexOf('l', 2, false))
    println("hello".lastIndexOf('l', 1, false))
    println("hello".lastIndexOf('x', 4, false))
    println("hello".lastIndexOf('H', 4, true))
    println("".lastIndexOf('a', 0, false))
    println("abc".lastIndexOf('a', -1, false))
}

private fun case_string_lastindexof_defaults() {
    println("abc".lastIndexOf(""))
    println("".lastIndexOf(""))
    println("abc".lastIndexOf("bc"))
    println("abc".lastIndexOf('c'))
    println("".lastIndexOf('c'))
    println("abcabc".lastIndexOf("bc"))
    println("hello".lastIndexOf('l'))
}

private fun case_string_literal_line_breaks() {
    println("  indented\n  text")
    println("line\r\ntext")
    println("""  indented
  text""")
    println("value ${
        1 + 2
    }")
    println($$"  indented\n  text")
    println($$"""  indented
  text""")
    println($$"value $${
        1 + 2
    }")
}

private fun case_string_lookup_ignorecase() {
    val s = "Hello World Hello"

    println(s.contains("world", true))
    println(s.contains("world", false))
    println(s.indexOf("world", 0, true))
    println(s.indexOf("world", 0, false))
    println(s.indexOf("Hello", 1, false))
    println(s.indexOf("HELLO", 1, true))
    println(s.lastIndexOf("hello", s.length, true))
    println(s.lastIndexOf("Hello", 11, false))
    println(s.lastIndexOf("HELLO", 11, true))
    println("Hello".indexOf("", 99))
    println("Hello".indexOf("", 99, false))
    println("Hello".indexOf("", 99, true))
    println("Hello".lastIndexOf("", 99, false))
    println("Hello".lastIndexOf("", 99, true))
}

// KUU-2331: String.map returns a numeric List that can be summed.
private fun case_string_map_then_sum() {
    println("1234".map { it - '0' }.sum())
}

private fun case_string_numeric_parse() {
    println("42".toByte())
    println("-42".toByte())
    println("127".toByteOrNull())
    println("128".toByteOrNull())
    println("abc".toByteOrNull())

    println("1000".toShort())
    println("-1000".toShort())
    println("32767".toShortOrNull())
    println("32768".toShortOrNull())

    println("9999999999".toLong())
    println("-9999999999".toLong())
    println("abc".toLongOrNull())

    println("0.5".toFloat())
    println("-2.0".toFloat())
    println("NaN".toFloat())
    println("Infinity".toFloat())
    println("abc".toFloatOrNull())
    println("3.5".toDouble())
    println("abc".toDoubleOrNull())
    println("4.5".toDoubleOrNull())
    println("5.5".toFloatOrNull())

    case_string_numeric_shadowed_extensions()

    println("true".toBoolean())
    println("TRUE".toBoolean())
    println("yes".toBoolean())
    println("true".toBooleanStrict())
    println("false".toBooleanStrict())
    println("True".toBooleanStrictOrNull())
    println("false".toBooleanStrictOrNull())
}

// Local extensions shadow the stdlib parsers, and may return another type.
private fun case_string_numeric_shadowed_extensions() {
    fun String.toDouble(): String = "double:$this"
    fun String.toDoubleOrNull(): String = "nullable-double:$this"
    fun String.toFloatOrNull(): String = "nullable-float:$this"
    println("3".toDouble())
    println("4".toDoubleOrNull())
    println("5".toFloatOrNull())
}

private fun case_string_oneach() {
    val result = "abc".onEach { print("$it ") }
    println()
    println(result)
    class MutableVisitText(initial: String) : CharSequence {
        var value = initial
        val events = mutableListOf<String>()
        override val length: Int
            get() { events.add("length:${value.length}"); return value.length }
        override fun get(index: Int): Char {
            events.add("get:$index")
            return value[index]
        }
        override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = error("unexpected subsequence")
    }
    fun observeVisit(initial: String, indexed: Boolean, mutate: String?) {
        val input = MutableVisitText(initial)
        val visited = mutableListOf<String>()
        try {
            val result = if (indexed) {
                input.onEachIndexed { index, c ->
                    visited.add("$index:${c.code}")
                    if (visited.size == 1 && mutate != null) input.value = mutate
                }
            } else {
                input.onEach { c ->
                    visited.add(c.code.toString())
                    if (visited.size == 1 && mutate != null) input.value = mutate
                }
            }
            println(result === input)
        } catch (_: IndexOutOfBoundsException) {
            println("index-error")
        }
        println(visited)
        println(input.events)
    }
    observeVisit("a", false, "ab")
    observeVisit("abc", false, "a")
    observeVisit("a", true, "ab")
    observeVisit("abc", true, "a")
    observeVisit("😀", false, null)
    observeVisit("😀", true, null)
    observeVisit("", false, null)
    observeVisit("", true, null)
    fun escapePlain(input: MutableVisitText): Int {
        input.onEach { if (it == 'b') return it.code }
        return -1
    }
    fun escapeIndexed(input: MutableVisitText): Int {
        input.onEachIndexed { index, c -> if (c == 'b') return index }
        return -1
    }
    val plainEscape = MutableVisitText("abc")
    println(escapePlain(plainEscape))
    println(plainEscape.events)
    val indexedEscape = MutableVisitText("abc")
    println(escapeIndexed(indexedEscape))
    println(indexedEscape.events)
    val plainThrow = MutableVisitText("abc")
    try {
        plainThrow.onEach { if (it == 'b') throw IllegalStateException("plain") }
        println("unexpected")
    } catch (error: IllegalStateException) {
        println(error.message)
    }
    println(plainThrow.events)
    val indexedThrow = MutableVisitText("abc")
    try {
        indexedThrow.onEachIndexed { index, _ -> if (index == 1) throw IllegalStateException("indexed") }
        println("unexpected")
    } catch (error: IllegalStateException) {
        println(error.message)
    }
    println(indexedThrow.events)
}

private fun case_string_oneachindexed() {
    val result = "abc".onEachIndexed { index, c -> print("$index:$c ") }
    println()
    println(result)
}

// KUU-625: String == / != must compare UTF-16 code units, not Swift's
// Unicode-canonical-equivalent String equality.
private fun case_string_operator_utf16_equality() {
    val composed = "\u00E9"      // U+00E9
    val decomposed = "e\u0301"   // U+0065 U+0301
    val decomposedLiteral = "é" // U+0065 U+0301 written directly

    println(composed == decomposed)
    println(composed != decomposed)
    println(composed.equals(decomposed))
    println(composed == decomposedLiteral)
}

private fun case_string_orempty() {
    val nullStr: String? = null
    val emptyStr: String? = ""
    val nonEmptyStr: String? = "hello"

    // orEmpty on null returns ""
    println(nullStr.orEmpty())
    println(nullStr.orEmpty().length)

    // orEmpty on empty string returns ""
    println(emptyStr.orEmpty())
    println(emptyStr.orEmpty().length)

    // orEmpty on non-empty string returns the string itself
    println(nonEmptyStr.orEmpty())
    println(nonEmptyStr.orEmpty().length)

    // orEmpty chained with other string operations
    println(nullStr.orEmpty().isEmpty())
    println(nonEmptyStr.orEmpty().isEmpty())

    // orEmpty on literal null
    val result: String = (null as String?).orEmpty()
    println(result)
    println(result.length)

    // orEmpty on non-null String? assigned from non-null value
    val definitelyNotNull: String? = "world"
    println(definitelyNotNull.orEmpty())
}

private fun case_string_remove_prefix_suffix_surrounding() {
    // removePrefix basic cases
    println("hello".removePrefix("he"))
    println("hello".removePrefix("world"))
    println("hello".removePrefix("hello"))
    println("hello".removePrefix(""))
    println("".removePrefix("he"))
    println("".removePrefix(""))

    // removePrefix edge cases
    println("aaa".removePrefix("a"))
    println("abcabc".removePrefix("abc"))
    println("hello".removePrefix("hello world"))

    // removeSuffix basic cases
    println("hello".removeSuffix("lo"))
    println("hello".removeSuffix("world"))
    println("hello".removeSuffix("hello"))
    println("hello".removeSuffix(""))
    println("".removeSuffix("lo"))
    println("".removeSuffix(""))

    // removeSuffix edge cases
    println("aaa".removeSuffix("a"))
    println("abcabc".removeSuffix("abc"))
    println("hello".removeSuffix("say hello"))

    // removeSurrounding with prefix and suffix
    println("[hello]".removeSurrounding("[", "]"))
    println("[hello]".removeSurrounding("(", ")"))
    println("<<hello>>".removeSurrounding("<<", ">>"))
    println("hello".removeSurrounding("", ""))
    println("".removeSurrounding("[", "]"))
    println("[]".removeSurrounding("[", "]"))

    // removeSurrounding with single delimiter
    println("**foo**".removeSurrounding("*"))
    println("\"hello\"".removeSurrounding("\""))
    println("hello".removeSurrounding("*"))
    println("*hello".removeSurrounding("*"))
    println("hello*".removeSurrounding("*"))
    println("".removeSurrounding("*"))
    println("**".removeSurrounding("*"))

    // chaining
    println("<<hello>>".removePrefix("<<").removeSuffix(">>"))
    println("prefix_hello_suffix".removePrefix("prefix_").removeSuffix("_suffix"))

    // removePrefix/removeSuffix with special characters
    println("hello\nworld".removePrefix("hello\n"))
    println("hello\tworld".removeSuffix("\tworld"))

    val unicode = "é🌟z"
    println(unicode.removePrefix("é"))
    println(unicode.removeSuffix("z"))
    println(unicode.removeSurrounding("é", "z"))
    val sequence: CharSequence = StringBuilder("[é🌟]")
    println(sequence.removePrefix("[").toString())
    println(sequence.removeSuffix("]").toString())
    println(sequence.removeSurrounding("[", "]").toString())
}

private fun case_string_remove_suffix() {
    // Basic removeSuffix
    println("hello world".removeSuffix("world"))
    println("hello world".removeSuffix("hello"))
    println("hello".removeSuffix(""))
    println("".removeSuffix("abc"))
    println("".removeSuffix(""))

    // Suffix equals the whole string
    println("abc".removeSuffix("abc"))
    println("a".removeSuffix("a"))

    // Suffix longer than the string
    println("hi".removeSuffix("hello"))

    // Case sensitivity
    println("HelloWorld".removeSuffix("world"))
    println("HelloWorld".removeSuffix("World"))

    // Special characters
    println("foo.bar.kt".removeSuffix(".kt"))
    println("path/to/file".removeSuffix("/file"))
    println("data\n".removeSuffix("\n"))
    println("tab\there".removeSuffix("\there"))

    // Unicode
    println("こんにちは世界".removeSuffix("世界"))
    println("café".removeSuffix("é"))

    // Repeated suffix pattern
    println("aaa".removeSuffix("a"))
    println("abcabc".removeSuffix("abc"))

    // Chain calls
    println("file.tar.gz".removeSuffix(".gz").removeSuffix(".tar"))

    // Result type check – still a String
    val result: String = "test.txt".removeSuffix(".txt")
    println(result)
    println(result.length)
}

private fun case_string_remove_surrounding() {
    // 1-arg overload: removeSurrounding(delimiter)
    // Removes delimiter from both start and end if present
    println("**hello**".removeSurrounding("**"))
    println("*hello*".removeSurrounding("*"))
    println("\"quoted\"".removeSurrounding("\""))

    // 1-arg: delimiter not present on both sides -> unchanged
    println("**hello".removeSurrounding("**"))
    println("hello**".removeSurrounding("**"))
    println("hello".removeSurrounding("**"))

    // 1-arg: empty delimiter -> unchanged
    println("hello".removeSurrounding(""))

    // 1-arg: empty string with empty delimiter
    println("".removeSurrounding(""))

    // 1-arg: string equals delimiter twice (prefix+suffix)
    println("****".removeSurrounding("**"))

    // 1-arg: string equals single delimiter (too short)
    println("**".removeSurrounding("**"))

    // 1-arg: delimiter longer than string
    println("hi".removeSurrounding("hello"))

    // 2-arg overload: removeSurrounding(prefix, suffix)
    println("[hello]".removeSurrounding("[", "]"))
    println("<tag>".removeSurrounding("<", ">"))
    println("(wrapped)".removeSurrounding("(", ")"))

    // 2-arg: prefix present but suffix missing -> unchanged
    println("[hello".removeSurrounding("[", "]"))

    // 2-arg: suffix present but prefix missing -> unchanged
    println("hello]".removeSurrounding("[", "]"))

    // 2-arg: neither present -> unchanged
    println("hello".removeSurrounding("[", "]"))

    // 2-arg: empty prefix and suffix
    println("hello".removeSurrounding("", ""))

    // 2-arg: multi-char prefix and suffix
    println("<<hello>>".removeSurrounding("<<", ">>"))
    println("ABChelloXYZ".removeSurrounding("ABC", "XYZ"))

    // 2-arg: prefix/suffix overlap region (string just = prefix + suffix)
    println("[]".removeSurrounding("[", "]"))
    println("<<>>".removeSurrounding("<<", ">>"))

    // 2-arg: prefix longer than string
    println("hi".removeSurrounding("hello", "]"))

    // 2-arg: suffix longer than string
    println("hi".removeSurrounding("[", "hello"))

    // Chain calls
    println("[[hello]]".removeSurrounding("[", "]").removeSurrounding("[", "]"))

    // With string templates
    val delim = "*"
    println("*test*".removeSurrounding(delim))

    // Unicode content
    println("*\u3053\u3093\u306B\u3061\u306F*".removeSurrounding("*"))

    // Return type is String
    val result: String = "xhellox".removeSurrounding("x")
    println(result)
}

private fun case_string_replace_first_char() {
    println("hello".replaceFirstChar { 'H' })
    println("Hello".replaceFirstChar { 'h' })
    println("".replaceFirstChar { 'X' })
}

private fun case_string_replaceafter() {
    println("a:b:c".replaceAfter(":", "X", "MISS"))
    println("abc".replaceAfter(":", "X", "MISS"))
    println("abc".replaceAfter(":", "X"))
    println("abc".replaceAfter("", "X", "MISS"))
    println("abc".replaceAfter("abc", "X", "MISS"))
    println("abc".replaceAfter("c", "X", "MISS"))
    println("a:b:c".replaceAfter(':', "X", "MISS"))
    println("abc".replaceAfter(':', "X", "MISS"))
    println("abc".replaceAfter(':', "X"))
    println("abc".replaceAfter(delimiter = ':', replacement = "X"))
    println("abc".replaceAfter('a', "X", "MISS"))
    val replaceAfter: (String, String, String) -> String = String::replaceAfter
    println(replaceAfter("abc", ":", "X"))
}

private fun case_string_replaceafterlast() {
    println("a:b:c".replaceAfterLast(":", "X", "MISS"))
    println("abc".replaceAfterLast(":", "X", "MISS"))
    println("abc".replaceAfterLast(":", "X"))
    println("abc".replaceAfterLast("", "X", "MISS"))
    println("".replaceAfterLast("", "X", "MISS"))
    println("abc".replaceAfterLast("abc", "X", "MISS"))
    println("abc".replaceAfterLast("c", "X", "MISS"))
    println("a:b:c".replaceAfterLast(':', "X", "MISS"))
    println("abc".replaceAfterLast(':', "X", "MISS"))
    println("abc".replaceAfterLast(':', "X"))
    println("abc".replaceAfterLast('a', "X", "MISS"))
}

private fun case_string_replacebefore() {
    println("a:b:c".replaceBefore(":", "X", "MISS"))
    println("abc".replaceBefore(":", "X", "MISS"))
    println("abc".replaceBefore(":", "X"))
    println("abc".replaceBefore("", "X", "MISS"))
    println("".replaceBefore("", "X", "MISS"))
    println("abc".replaceBefore("abc", "X", "MISS"))
    println("abc".replaceBefore("a", "X", "MISS"))
    println("a:b:c".replaceBefore(':', "X", "MISS"))
    println("abc".replaceBefore(':', "X", "MISS"))
    println("abc".replaceBefore(':', "X"))
    println("abc".replaceBefore('c', "X", "MISS"))
}

private fun case_string_replacebeforelast() {
    println("a:b:c".replaceBeforeLast(":", "X", "MISS"))
    println("abc".replaceBeforeLast(":", "X", "MISS"))
    println("abc".replaceBeforeLast(":", "X"))
    println("abc".replaceBeforeLast("", "X", "MISS"))
    println("".replaceBeforeLast("", "X", "MISS"))
    println("abc".replaceBeforeLast("abc", "X", "MISS"))
    println("abc".replaceBeforeLast("a", "X", "MISS"))
    println("a:b:c".replaceBeforeLast(':', "X", "MISS"))
    println("abc".replaceBeforeLast(':', "X", "MISS"))
    println("abc".replaceBeforeLast(':', "X"))
    println("abc".replaceBeforeLast('c', "X", "MISS"))
    println("abc".replaceBeforeLast('a', "X", "MISS"))
}

private fun case_string_replaceindent() {
    println("a\n b".replaceIndent("&gt;"))
    println("---")
    println("\n    alpha\n      beta\n   gamma\n".replaceIndent(">>"))
    println("  alpha\n\n    beta\n".replaceIndent("x"))
    println("  first\n    \n  last".replaceIndent("|").replace(" ", "_"))
    println(" \n   \n".replaceIndent("!").replace(" ", "_"))
    println("<" + "".replaceIndent(">") + ">")
    println("  default\n  value".replaceIndent())
    println("plain\n  indented\n".replaceIndent(">"))
    println("  first\r\n    second\r third\n".replaceIndent("|").replace("\n", "/"))
}

private fun case_string_search_non_ascii() {
    val s = "こんにちは世界こんにちは"
    println(s.contains("世界"))
    println(s.contains("せかい"))
    println(s.indexOf("世界"))
    println(s.indexOf("こんにちは"))
    println(s.indexOf("こんにちは", 1))
    println(s.lastIndexOf("こんにちは"))
    println(s.lastIndexOf('ち'))
    println(s.indexOfAny(charArrayOf('世', '界')))
    println(s.lastIndexOfAny(charArrayOf('世', '界')))
    println(s.indexOfAny(listOf("世界", "こんにちは")))
    println(s.findAnyOf(listOf("世界", "こんにちは")))
    println(s.findLastAnyOf(listOf("世界", "こんにちは")))
    println(s.indexOfFirst { it == '世' })
    println(s.indexOfLast { it == 'こ' })

    val accented = "café résumé café"
    println(accented.contains("résumé"))
    println(accented.indexOf("café", 1))
    println(accented.lastIndexOf("café"))
    println(accented.indexOf('é'))
    println(accented.lastIndexOf('é'))
}

private fun case_string_slice() {
    val s = "hello world"
    println(s.slice(0..4))          // hello
    println(s.slice(6..10))         // world
    println(s.slice(0 until 5))     // hello
    println(s.slice(listOf(0, 1, 4)))   // heo

    val r = 0..4
    println(s.slice(r))             // hello

    println("abcde".slice(1..3))    // bcd
    println("abcde".slice(listOf(4, 2, 0))) // eca
    println("".slice(0 until 0))     // (empty via empty range)
}

private fun case_string_split_limit_ignorecase() {
    println("a,b,c,d".split(",", limit = 2))
    println("aXbXc".split("x", ignoreCase = true))
    println("aXbXcXd".split("x", ignoreCase = true, limit = 2))
    println("one::two::three".split("::", limit = 2))
}

private fun case_string_starts_ends_with() {
    println("hello".startsWith("he"))
    println("hello".startsWith("lo"))
    println("hello".startsWith(""))
    println("".startsWith(""))
    println("".startsWith("x"))
    println("hello".startsWith("hello"))
    println("hello".startsWith("hello world"))

    println("Hello".startsWith("hell", true))
    println("Hello".startsWith("hell", false))
    println("Hello".startsWith("HELLO", true))

    println("hello".startsWith("ll", 2))
    println("hello".startsWith("lo", 3))
    println("hello".startsWith("LO", 3, true))
    println("hello".startsWith("x", 10))

    println("hello".startsWith('h'))
    println("hello".startsWith('H'))
    println("hello".startsWith('H', true))
    println("".startsWith('h'))

    println("hello".endsWith("lo"))
    println("hello".endsWith("he"))
    println("hello".endsWith(""))
    println("hello".endsWith("hello"))
    println("hello".endsWith("say hello"))

    println("Hello".endsWith("LLO", true))
    println("Hello".endsWith("LLO", false))

    println("hello".endsWith('o'))
    println("hello".endsWith('O'))
    println("hello".endsWith('O', true))
    println("".endsWith('o'))

    println("hello world".startsWith("hello") && "hello world".endsWith("world"))
    println("こんにちは".startsWith("こん"))
    println("こんにちは".endsWith("にちは"))
    println("こんにちは".startsWith("にちは"))
}

private fun case_string_substring_before_after() {
    println("hello.world.kt".substringBefore("."))
    println("hello.world.kt".substringAfter("."))
    println("hello.world.kt".substringBeforeLast("."))
    println("hello.world.kt".substringAfterLast("."))

    // String delimiter, not found: default missingDelimiterValue = this.
    println("nodelimiter".substringBefore("."))
    println("nodelimiter".substringAfter("."))
    println("nodelimiter".substringBeforeLast("."))
    println("nodelimiter".substringAfterLast("."))

    // String delimiter, not found: explicit missingDelimiterValue.
    println("nodelimiter".substringBefore(".", "MISS"))
    println("nodelimiter".substringAfter(".", "MISS"))
    println("nodelimiter".substringBeforeLast(".", "MISS"))
    println("nodelimiter".substringAfterLast(".", "MISS"))

    // Char delimiter, found and not found.
    println("hello.world.kt".substringBefore('.'))
    println("hello.world.kt".substringAfter('.'))
    println("hello.world.kt".substringBeforeLast('.'))
    println("hello.world.kt".substringAfterLast('.'))
    println("nodelimiter".substringBefore('.', "MISS"))
    println("nodelimiter".substringAfter('.', "MISS"))
    println("nodelimiter".substringBeforeLast('.', "MISS"))
    println("nodelimiter".substringAfterLast('.', "MISS"))

    // Multiple occurrences: before/after pick the first, beforeLast/afterLast the last.
    println("a.b.c.d".substringBefore("."))
    println("a.b.c.d".substringAfter("."))
    println("a.b.c.d".substringBeforeLast("."))
    println("a.b.c.d".substringAfterLast("."))

    // Multi-character String delimiter.
    println("key::value::extra".substringBefore("::"))
    println("key::value::extra".substringAfter("::"))
    println("key::value::extra".substringBeforeLast("::"))
    println("key::value::extra".substringAfterLast("::"))

    // Empty String delimiter.
    println("abc".substringBefore(""))
    println("abc".substringAfter(""))
    println("abc".substringBeforeLast(""))
    println("abc".substringAfterLast(""))
    println("".substringBefore(""))
    println("".substringAfter(""))
    println("".substringBeforeLast(""))
    println("".substringAfterLast(""))
}

private fun case_string_take_drop() {
    // take basic cases
    println("hello".take(2))
    println("hello".take(0))
    println("hello".take(5))
    println("hello".take(100))
    println("".take(3))

    // takeLast basic cases
    println("hello".takeLast(2))
    println("hello".takeLast(0))
    println("hello".takeLast(5))
    println("hello".takeLast(100))
    println("".takeLast(3))

    // drop basic cases
    println("hello".drop(2) + "|")
    println("hello".drop(0) + "|")
    println("hello".drop(5) + "|")
    println("hello".drop(100) + "|")
    println("".drop(3) + "|")

    // dropLast basic cases
    println("hello".dropLast(2) + "|")
    println("hello".dropLast(0) + "|")
    println("hello".dropLast(5) + "|")
    println("hello".dropLast(100) + "|")
    println("".dropLast(3) + "|")

    // negative count throws IllegalArgumentException
    try {
        "hello".take(-1)
    } catch (e: IllegalArgumentException) {
        println("take negative iae")
    }
    try {
        "hello".takeLast(-1)
    } catch (e: IllegalArgumentException) {
        println("takeLast negative iae")
    }
    try {
        "hello".drop(-1)
    } catch (e: IllegalArgumentException) {
        println("drop negative iae")
    }
    try {
        "hello".dropLast(-1)
    } catch (e: IllegalArgumentException) {
        println("dropLast negative iae")
    }

    // BMP Unicode (each character is a single UTF-16 code unit)
    val u = "こんにちは"
    println(u.take(2))
    println(u.takeLast(2))
    println(u.drop(2) + "|")
    println(u.dropLast(2) + "|")

    // takeWhile: all / none / partial
    println("aaabbb".takeWhile { it == 'a' } + "|")
    println("aaabbb".takeWhile { it == 'z' } + "|")
    println("aaaaaa".takeWhile { it == 'a' } + "|")
    println("".takeWhile { it == 'a' } + "|")

    // dropWhile: all / none / partial
    println("aaabbb".dropWhile { it == 'a' } + "|")
    println("aaabbb".dropWhile { it == 'z' } + "|")
    println("aaaaaa".dropWhile { it == 'a' } + "|")
    println("".dropWhile { it == 'a' } + "|")

    // takeLastWhile: all / none / partial
    println("aaabbb".takeLastWhile { it == 'b' } + "|")
    println("aaabbb".takeLastWhile { it == 'z' } + "|")
    println("bbbbbb".takeLastWhile { it == 'b' } + "|")
    println("".takeLastWhile { it == 'b' } + "|")

    // dropLastWhile: all / none / partial, String-typed result
    println("aaabbb".dropLastWhile { it == 'b' } + "|")
    println("aaabbb".dropLastWhile { it == 'z' } + "|")
    println("bbbbbb".dropLastWhile { it == 'b' } + "|")
    println("".dropLastWhile { it == 'b' } + "|")
    val droppedLast: String = "123abc".dropLastWhile { it.isDigit() }
    println(droppedLast + "|")

    // chaining
    println("hello world".drop(6).take(3))
    println("  trimmed  ".takeWhile { it == ' ' }.length)

    val unicode = "é\uD83D\uDF1Fz"
    println(unicode.take(2).map { it.code })
    println(unicode.takeLast(2).map { it.code })
    println(unicode.drop(2).map { it.code })
    println(unicode.dropLast(2).map { it.code })
    println(unicode.take(4) == unicode)
    println(unicode.drop(4).isEmpty())
}

private fun case_string_template_complex() {
    val x = 42
    println("x = $x")
    println("x + 1 = ${x + 1}")
    println("length of hello = ${"hello".length}")
    val list = listOf(1, 2, 3)
    println("list = $list, size = ${list.size}")
    println("condition: ${if (x > 0) "positive" else "non-positive"}")
    println("\$literal dollar")
}

private fun case_string_toInt_radix() {
    println("ff".toInt(16))
    println("1010".toInt(2))
    println("77".toInt(8))
    println("42".toInt(10))
    println(255.toString(16))
}

private fun case_string_toboolean() {
    println("true".toBoolean())
    println("false".toBoolean())
    println("True".toBoolean())
    println("yes".toBoolean())
    println("".toBoolean())
    println("true".toBooleanStrict())
    println("false".toBooleanStrict())
    try {
        "yes".toBooleanStrict()
    } catch (e: IllegalArgumentException) {
        println(e.message)
    }
}

private class TrimResult(val value: String)

private fun caseStringVarargTrimReturnTypes() {
    val start = "0x".trimStart('0')
    val both = "[x]".trim('[', ']')
    val end = "x0".trimEnd('0')
    println(TrimResult(start).value)
    println(TrimResult(both).value)
    println(TrimResult(end).value)
}

private fun case_string_trimstart_trimend() {
    println("  hello  ".trimStart())
    println("  hello  ".trimEnd())
    println("hello".trimStart())
    println("hello".trimEnd())
    println("  ".trimStart())
    println("  ".trimEnd())
}

// KUU-589: Kotlin strings compare and index UTF-16 code units without
// applying Unicode canonical-equivalence normalization.
private fun case_string_utf16_normalization() {
    val composed = 0x00E9.toChar().toString()
    val decomposed = "e" + 0x0301.toChar()

    println("equal=${composed == decomposed}")
    println("length=${decomposed.length}")
    println("first=${decomposed.first().code}")
    println("units=${decomposed.toList().map { it.code }}")
    println("hash=${composed.hashCode()}/${decomposed.hashCode()}")
    println("map=${mapOf(composed to 1)[decomposed]}")
    println("index=${decomposed.indexOf(0x0301.toChar())}")
    println("replace=${decomposed.replace("e", "a")}")
    println("angstrom=${0x00C5.toChar().toString() == 0x212B.toChar().toString()}")
    println("distinct=${listOf(composed, decomposed).distinct().size}")

    val emoji = "😀"
    val reversedEmoji: String = emoji.reversed()
    println("emojiHash=${emoji.hashCode()}")
    println("compare=${emoji.compareTo(0xE000.toChar().toString())}")
    println("reversedUnits=${reversedEmoji.toList().map { it.code }}")
    val nonString: CharSequence = StringBuilder("a😀é")
    println(nonString.reversed().toString().toList().map { it.code })
    println("a😀é".reversed().toList().map { it.code })
    println(nonString.toString())
}

private fun case_string_zip() {
    // Basic zip: same length
    println("abc".zip("XYZ"))

    // Different lengths (shorter truncates)
    println("ab".zip("XYZ").size)
    println("XYZ".zip("ab").size)

    // Empty source
    println("".zip("XYZ").size)

    // Pair access
    val pairs = "abc".zip("XYZ")
    for (p in pairs) {
        println("${p.first}+${p.second}")
    }

    // Transform variant
    val joined = "abc".zip("XYZ") { a, b -> "$a$b" }
    println(joined)

    // CharSequence receiver
    val cs: CharSequence = "hello"
    println(cs.zip("HI").size)
    println(cs.zip("HI") { a, b -> "$a$b" })
}

private fun printIntShifts(value: Int, amount: Int) {
    println(value shl amount)
    println(value shr amount)
    println(value ushr amount)
}

private fun printLongShifts(value: Long, amount: Int) {
    println(value shl amount)
    println(value shr amount)
    println(value ushr amount)
}

private fun caseCodegenCompilesMinOfLongEdgeCases() {
    println(minOf(3L, 7L))
    println(minOf(-10L, -3L))
    println(minOf(0L, 0L))
    println(minOf(Long.MIN_VALUE, Long.MAX_VALUE))
}

private fun minLong(a: Long, b: Long): Long = minOf(a, b)

private fun caseCodegenMinOfLongReturnsCorrectType() {
    val result: Long = minLong(100L, 200L)
    println(result)
}

private fun case_shift_amount_masking() {
    var one = 1
    println(one shl 32)
    println(one shl 33)
    println(one shl 31)
    println(one shl 30)
    var neg = Int.MIN_VALUE
    println(neg shr 1)
    println(neg ushr 1)
    println(neg shr 32)
    println(neg ushr 32)
    println(one shl -1)
    println(1 shl 32)
    println(-1 ushr 1)
    var lone = 1L
    println(lone shl 64)
    println(lone shl 65)
    var lneg = Long.MIN_VALUE
    println(lneg shr 64)
    printIntShifts(neg, -1)
    printIntShifts(neg, 32)
    printIntShifts(neg, 33)
    printIntShifts(1, -1)
    printLongShifts(lneg, -1)
    printLongShifts(lneg, 64)
    printLongShifts(lneg, 65)
    printLongShifts(1L, -1)
}

private fun caseI18NCommonEdgeCases() {
    println("%s:%d".format("age", 7))
    println("%.1f".format(3.5))

    println("Hello".uppercase())
    println("Hello".lowercase())
    println("I".lowercase(Locale("tr")))
    println("i".uppercase(Locale("tr")))

    val locale = Locale("en", "US")
    println("HELLO".lowercase(locale))
    println("hello".uppercase(locale))
}

private fun case_java_util_locale_calendar_timezone() {
    println(Locale.US)
    println(Locale.JAPAN)
    println(Locale.ENGLISH)

    val japanese = Locale.forLanguageTag("ja-JP")
    println(japanese)
    println(japanese.toLanguageTag())
    println(Locale.US.getLanguage())
    println(Locale.US.getCountry())
    println(Locale.US.getDisplayName(Locale.ENGLISH))
    println(String.format(Locale.US, "%,.2f", 1234.5))
    println(Locale.getDefault().getLanguage().isNotEmpty())

    val utc = TimeZone.getTimeZone("UTC")
    println(utc.getID())
    println(utc.getRawOffset())

    val calendar = Calendar.getInstance(utc)
    calendar.setTimeInMillis(0L)
    println(calendar.get(Calendar.YEAR))
    println(calendar.get(Calendar.MONTH))
    println(calendar.get(Calendar.DAY_OF_MONTH))
    println(calendar.get(Calendar.DAY_OF_WEEK))
    println(calendar.getTimeZone().getID())
    calendar.add(Calendar.DAY_OF_MONTH, 1)
    println(calendar.getTimeInMillis())
}

private fun case_java_util_calendar_timezone_property() {
    // KUU-4075: bundled java.util Calendar/GregorianCalendar/TimeZone —
    // isLeapYear, field constants, and the `timeZone` property view of
    // getTimeZone/setTimeZone used by Rosetta date tasks.
    println(GregorianCalendar().isLeapYear(2000))
    println(GregorianCalendar().isLeapYear(1900))
    println(GregorianCalendar().isLeapYear(2100))
    println(Calendar.FRIDAY)
    println(Calendar.SUNDAY)
    println(Calendar.SATURDAY)
    println(Calendar.JANUARY)
    println(Calendar.DECEMBER)
    println(Calendar.DAY_OF_WEEK)
    println(Calendar.MILLISECOND)

    val mst = TimeZone.getTimeZone("MST")
    println(mst.id)
    println(mst.rawOffset)
    println(mst.getOffset(0L))

    val cal = GregorianCalendar()
    cal.timeZone = mst
    println(cal.timeZone.id)
    println(cal.getTimeZone().id)
    cal.setTimeZone(TimeZone.getTimeZone("UTC"))
    println(cal.timeZone.id)

    val utcCal = GregorianCalendar(TimeZone.getTimeZone("UTC"))
    utcCal.setTimeInMillis(0L)
    println(utcCal.get(Calendar.YEAR))
    println(utcCal.get(Calendar.MONTH))
    println(utcCal.get(Calendar.DAY_OF_MONTH))
    println(utcCal.get(Calendar.DAY_OF_WEEK))
    println(utcCal.timeZone.id)
}

private fun case_ulong_decimal_formatting_high_bit() {
    val big: ULong = 17663719463477156090uL
    println(big.toString())
    println(ULong.MAX_VALUE.toString())
    // 2^63 shares its raw bit pattern with the compiler's null
    // sentinel (Int.min); toString() must still render the real
    // unsigned value rather than the literal string "null".
    val boundary: ULong = 9223372036854775808uL
    println(boundary.toString())
}

private fun case_ulong_string_templates_high_bit_and_nullable() {
    val big: ULong = 17663719463477156090uL
    println("value=$big")
    println("concat=" + big)

    val nullableBig: ULong? = big
    println("nullable=$nullableBig")
    val nullableNone: ULong? = null
    println("isNull=$nullableNone")
}

// Preserves source regression unsigned_toString_radix.kt.
fun case_codegen_unsigned_tostring_radix() {
    println(0u.toString(2))
    println(0uL.toString(36))
    println(255uL.toString(16))
    println(255u.toString(16))
    println(UInt.MAX_VALUE.toString(16))
    println(9223372036854775808uL.toString(16))
    println(ULong.MAX_VALUE.toString(2))
    println(255.toUByte().toString(2))
    println(255.toUShort().toString(8))
    println(65535.toUShort().toString(36))

    try {
        println(1u.toString(1))
    } catch (e: IllegalArgumentException) {
        println("invalid")
    }
    try {
        println(1uL.toString(37))
    } catch (e: IllegalArgumentException) {
        println("invalid")
    }
    try {
        println(1.toUByte().toString(0))
    } catch (e: IllegalArgumentException) {
        println("invalid")
    }
    try {
        println(1.toUShort().toString(1))
    } catch (e: IllegalArgumentException) {
        println("invalid")
    }
}

private fun caseEdgeCompilesMathEdgeCases() {
    println(sqrt(16.0))
    println(sqrt(-1.0).isNaN())

    println(abs(-42))
    println(abs(Double.NEGATIVE_INFINITY).isInfinite())

    println(round(2.4))
    println(round(-2.4))

    println(ceil(2.1))
    println(floor(-2.1))

    println(ceil(Double.NaN).isNaN())
    println(floor(Double.POSITIVE_INFINITY).isInfinite())

    // DEBT-DIFF-006 regression: keep List<Double> iteration in the
    // same test method so SwiftPM does not grow the generated
    // Swift Testing discovery expression with another entry.
    val values = listOf(3.2, 3.7, -2.3)
    for (value in values) {
        println(round(value))
        println(value.roundToInt())
    }
}

private fun caseEdgeMathFloatPureKotlinOverloads() {
    println(sqrt(4.0f))
    println(ceil(2.3f))
    println(floor(2.7f))
    println(round(2.7f))
    println(truncate(2.7f))
    println(sin(0.0f))
    println(cos(0.0f))
    println(tan(0.0f))
    println(exp(0.0f))
    println(ln(1.0f))
    println(log10(100.0f))
    println(log2(8.0f))
    println(hypot(3.0f, 4.0f))
    println(2.0f.pow(3.0f))
    println(2.0f.pow(3))
    println(7.0f.IEEErem(3.0f))
    println(sinh(0.0f))
    println(cosh(0.0f))
    println(tanh(0.0f))
    println(cbrt(27.0f))
}

private fun caseEdgeCompilesMathPowIntSpecialCases() {
    println((0.0).pow(-1) == Double.POSITIVE_INFINITY)
    println((0.0f).pow(-1) == Float.POSITIVE_INFINITY)

    println((-0.0).pow(-1) == Double.NEGATIVE_INFINITY)
    println((-0.0f).pow(-1) == Float.NEGATIVE_INFINITY)

    val positiveZero = Double.POSITIVE_INFINITY.pow(-1)
    println(positiveZero == 0.0)
    println(1.0 / positiveZero == Double.POSITIVE_INFINITY)

    val positiveZeroF = Float.POSITIVE_INFINITY.pow(-1)
    println(positiveZeroF == 0.0f)
    println(1.0f / positiveZeroF == Float.POSITIVE_INFINITY)
}

private fun caseEdgeCompilesNaNRelationalOperators() {
    val doubleNaN = Double.NaN
    println(doubleNaN < 1.0)
    println(1.0 < doubleNaN)
    println(doubleNaN > 1.0)
    println(1.0 > doubleNaN)
    println(doubleNaN <= 1.0)
    println(doubleNaN >= 1.0)
    println(doubleNaN == doubleNaN)
    println(doubleNaN != doubleNaN)

    val floatNaN = Float.NaN
    println(floatNaN < 1.0f)
    println(1.0f < floatNaN)
    println(floatNaN > 1.0f)
    println(1.0f > floatNaN)
    println(floatNaN <= 1.0f)
    println(floatNaN >= 1.0f)
    println(floatNaN == floatNaN)
    println(floatNaN != floatNaN)
}

private fun caseEdgeCompilesMinOfFloatEdgeCases() {
    println(minOf(3.5f, 1.2f))
    println(minOf(-0.5f, 0.5f))
    println(minOf(2.0f, 2.0f))
}

private fun caseEdgeCompilesMinOfFloat3Args() {
    println(minOf(3.5f, 1.2f, 2.8f))
    println(minOf(-0.5f, 0.5f, -1.0f))
    println(minOf(2.0f, 2.0f, 2.0f))
}

private fun caseEdgeCompilesMinOfFloatNaNAndSignedZero() {
    println(minOf(1.0f, Float.NaN))
    println(minOf(Float.NaN, 1.0f))
    println(minOf(0.0f, -0.0f))
    println(minOf(-0.0f, 0.0f))
}

private fun caseEdgeCompilesMinOfDoubleNaNAndSignedZero() {
    println(minOf(1.0, Double.NaN))
    println(minOf(Double.NaN, 1.0))
    println(minOf(0.0, -0.0))
    println(minOf(-0.0, 0.0))
}

private fun caseEdgeCompilesMaxOfFloatEdgeCases() {
    println(maxOf(3.5f, 1.2f))
    println(maxOf(-0.5f, 0.5f))
    println(maxOf(2.0f, 2.0f))
}

private fun caseEdgeCompilesMaxOfFloat3Args() {
    println(maxOf(1.5f, 3.5f, 2.0f))
    println(maxOf(-1.0f, -2.0f, -0.5f))
    println(maxOf(4.0f, 4.0f, 4.0f))
}

private fun caseEdgeCompilesMaxOfFloatingPointNaNAndSignedZero() {
    println(maxOf(1.0f, Float.NaN))
    println(maxOf(Float.NaN, 1.0f))
    println(maxOf(0.0f, -0.0f))
    println(maxOf(-0.0f, 0.0f))
    println(maxOf(1.0, Double.NaN))
    println(maxOf(Double.NaN, 1.0))
    println(maxOf(0.0, -0.0))
    println(maxOf(-0.0, 0.0))
}

private fun casePrimitiveComparisonMinOfIntVararg() {
    println(minOf(5, 2, 8, 1))
    val a = 7
    val b = 4
    val c = 11
    val d = 2
    println(minOf(a, b, c, d, -9))
}

private fun casePrimitiveComparisonMinMaxOfDoubleThreeArg() {
    val a: Double = 1.5
    val b: Double = 7.25
    val c: Double = 3.5
    println(maxOf(a, b, c))
    println(minOf(a, b, c))
}

private fun casePrimitiveComparisonMaxOfShortThreeArg() {
    val a: Short = 1
    val b: Short = 7
    val c: Short = 3
    println(maxOf(a, b, c))
}

private fun casePrimitiveComparisonMinOfFloatThreeArg() {
    val a: Float = 1.5f
    val b: Float = 7.25f
    val c: Float = 3.5f
    println(minOf(a, b, c))
}

private fun casePrimitiveComparisonMinMaxOfDoubleTwoArg() {
    val a: Double = 1.5
    val b: Double = 7.25
    println(maxOf(a, b))
    println(minOf(a, b))
}

private fun caseOrderedComparisonUnsignedComparisonMaxOf() {
    println(maxOf(1u, 4000000000u) == 4000000000u)
    println(maxOf(1u, 3u, 4000000000u) == 4000000000u)
}

private fun caseOrderedComparisonUnsignedComparisonMinOf() {
    println(minOf(1u, 4000000000u) == 1u)
    println(minOf(1u, 3u, 4000000000u) == 1u)
}

private fun caseIntegralVarargMinMaxOfLongVararg() {
    println(maxOf(5L, 2L, 8L, 1L))
    println(minOf(5L, 2L, 8L, 1L))
    val a = 100L
    val b = 400L
    val c = 200L
    val d = 300L
    println(maxOf(a, b, c, d, 50L))
    println(minOf(a, b, c, d, 50L))
}

private fun caseIntegralVarargMinOfByteVararg() {
    val a: Byte = 5
    val b: Byte = 2
    val c: Byte = 8
    val d: Byte = 1
    println(minOf(a, b, c, d))
    var n = 10
    println(minOf(n, 30, if (n == 10) { n = 20; 15 } else 0, 40))
    println(n)
    n = 30
    println(maxOf(n, 5, if (n == 30) { n = 10; 15 } else 0, 20))
    println(n)
    var f = 1.0f
    println(minOf(f, 4.0f, if (f == 1.0f) { f = 2.0f; 1.5f } else 0.0f, 3.0f))
    println(f)
    println(minOf(f, 4.0f, 3.0f, 5.0f))
}

private fun case_raw_string_simple_name_templates() {
    val x = 5
    println("""$x""")
    println("""a$x b""")
    println("""${x}""")
}

private fun case_int_conversion_float_byte_short() {
    println(42.toFloat())
    println(300.toByte())
    println(32768.toShort())
}

private fun case_int_literal_min_max_top_level() {
    println(maxOf(3, 7))
    println(minOf(3, 7))
}

private fun <T> chooseGreaterComparableForNaN(a: T, b: T): T where T : Comparable<T> = if (a > b) a else b

private fun case_comparable_nan_orders_after_finite() {
    val nan = "NaN".toDouble()
    println(chooseGreaterComparableForNaN(nan, 1.0))
    println(chooseGreaterComparableForNaN(1.0, nan))
}

private fun <T : Double> squareGenericDouble(value: T) = value * value

private fun <T : Double> scaleGenericDouble(value: T): Double = value * 1.0

private fun caseGenericDoubleUpperBoundArithmetic() {
    println("[generic_double_upper_bound_arithmetic]")
    println(squareGenericDouble(2.0))
    println(scaleGenericDouble(2.0))
}

private fun caseGenericStringEmptyBlankExtensions() {
    var calls = 0
    val empty = ""
    val nonempty = "ok"
    val absent: String? = null
    val present: String? = ""
    val space: CharSequence = " "
    val occupied: CharSequence = "word"
    val fromEmpty: Any = empty.ifEmpty { calls++; 41 }
    val fromNonempty: Any = nonempty.ifEmpty { calls++; 42 }
    val fromPresent: Any? = present?.ifEmpty { calls++; 43 }
    val fromAbsent: Any? = absent?.ifEmpty { calls++; 44 }
    val fromSpace: Any = space.ifBlank { calls++; 45 }
    val fromOccupied: Any = occupied.ifBlank { calls++; 46 }
    println(fromEmpty)
    println(fromNonempty)
    println(fromPresent)
    println(fromAbsent)
    println(fromSpace)
    println(fromOccupied)
    println(fromNonempty is String)
    println(fromOccupied is String)
    println(calls)
}

private fun Byte.addFloatForPrimitivePromotion(other: Float): Float = plus(other = other)
private fun Float.addDoubleForPrimitivePromotion(other: Double): Double = plus(other = other)
private fun Double.addIntForPrimitivePromotion(other: Int): Double = plus(other = other)

private fun safeAddFloatForPrimitivePromotion(value: Int?, other: Float): Float? =
    value?.plus(other = other)

private fun case_implicit_numeric_addition_promotes_both_operands() {
    println(3.toByte().addFloatForPrimitivePromotion(1.25f))
    println(16777216.0f.addDoubleForPrimitivePromotion(1.0))
    println(1.5.addIntForPrimitivePromotion(4))
    println(safeAddFloatForPrimitivePromotion(1, 2.5f))
    println(safeAddFloatForPrimitivePromotion(null, 2.5f))
}

private fun Byte.subtractFloatForPrimitivePromotion(other: Float): Float = minus(other = other)
private fun Float.subtractDoubleForPrimitivePromotion(other: Double): Double = minus(other = other)
private fun Double.subtractIntForPrimitivePromotion(other: Int): Double = minus(other = other)

private fun safeSubtractDoubleForPrimitivePromotion(value: Float?, other: Double): Double? =
    value?.minus(other = other)

private fun case_implicit_numeric_subtraction_promotes_both_operands() {
    println(3.toByte().subtractFloatForPrimitivePromotion(1.25f))
    println(16777216.0f.subtractDoubleForPrimitivePromotion(1.0))
    println(1.5.subtractIntForPrimitivePromotion(4))
    println(safeSubtractDoubleForPrimitivePromotion(1.0f, 2.5))
    println(safeSubtractDoubleForPrimitivePromotion(null, 2.5))
}

private fun Byte.multiplyFloatForPrimitivePromotion(other: Float): Float = times(other = other)
private fun Float.multiplyDoubleForPrimitivePromotion(other: Double): Double = times(other = other)
private fun Double.multiplyIntForPrimitivePromotion(other: Int): Double = times(other = other)

private fun safeMultiplyFloatForPrimitivePromotion(value: Int?, other: Float): Float? =
    value?.times(other = other)

private fun case_implicit_numeric_multiplication_promotes_both_operands() {
    println(3.toByte().multiplyFloatForPrimitivePromotion(1.25f))
    println(16777216.0f.multiplyDoubleForPrimitivePromotion(1.000000059604644775390625))
    println(1.5.multiplyIntForPrimitivePromotion(4))
    println(safeMultiplyFloatForPrimitivePromotion(2, 2.5f))
    println(safeMultiplyFloatForPrimitivePromotion(null, 2.5f))
}

private fun Byte.divideFloatForPrimitivePromotion(other: Float): Float = div(other = other)
private fun Float.divideDoubleForPrimitivePromotion(other: Double): Double = div(other = other)

private fun safeDivideFloatForPrimitivePromotion(value: Int?, other: Float): Float? =
    value?.div(other = other)

private fun Int.catchesPrimitiveDivisionByZero(other: Int): String =
    try { "value:" + div(other = other) } catch (e: ArithmeticException) { "caught" }

private fun case_implicit_numeric_division_promotes_and_preserves_exceptions() {
    println(2.toByte().divideFloatForPrimitivePromotion(0.5f))
    println(8.0f.divideDoubleForPrimitivePromotion(0.5))
    println(safeDivideFloatForPrimitivePromotion(3, 0.5f))
    println(safeDivideFloatForPrimitivePromotion(null, 0.5f))
    println(7.catchesPrimitiveDivisionByZero(0))
    println((-2147483647 - 1).catchesPrimitiveDivisionByZero(-1))
}

private fun Byte.remainderFloatForPrimitivePromotion(other: Float): Float = rem(other = other)
private fun Float.remainderDoubleForPrimitivePromotion(other: Double): Double = rem(other = other)

private fun safeRemainderFloatForPrimitivePromotion(value: Int?, other: Float): Float? =
    value?.rem(other = other)

private fun Long.catchesPrimitiveRemainderByZero(other: Int): String =
    try { "value:" + rem(other = other) } catch (e: ArithmeticException) { "caught" }

private fun case_implicit_numeric_remainder_promotes_and_preserves_exceptions() {
    println(3.toByte().remainderFloatForPrimitivePromotion(1.25f))
    println((-7.5f).remainderDoubleForPrimitivePromotion(2.0))
    println(safeRemainderFloatForPrimitivePromotion(3, 2.5f))
    println(safeRemainderFloatForPrimitivePromotion(null, 2.5f))
    println((-7L).catchesPrimitiveRemainderByZero(0))
    println((-9223372036854775807L - 1L).catchesPrimitiveRemainderByZero(-1))
}

private fun ULong.implicitUnsignedAddition(other: UInt): ULong = plus(other = other)

private fun case_unsigned_addition_promotes_and_wraps_at_the_result_width() {
    val low: UInt = 4294967295u
    val high: ULong = 18446744073709551615uL
    val safe: UInt? = low
    val absent: UInt? = null
    println(low.plus(other = 2u.toUShort()))
    println(high.plus(other = 2u))
    println(high.implicitUnsignedAddition(2u))
    println(low.plus(other = 2uL))
    println(safe?.plus(other = 2u.toUByte()))
    println(absent?.plus(other = 2u.toUByte()))
}

private fun ULong.implicitUnsignedMultiplication(other: UInt): ULong = times(other = other)

private fun case_unsigned_subtraction_and_multiplication_wrap_at_the_result_width() {
    val low: UInt = 4294967295u
    val high: ULong = 18446744073709551615uL
    val safe: UInt? = 0u
    val absent: ULong? = null
    println(0u.minus(other = 2u.toUShort()))
    println(low.times(other = 2u.toUByte()))
    println(high.minus(other = 2u))
    println(high.implicitUnsignedMultiplication(2u))
    println(safe?.minus(other = 2u.toUByte()))
    println(absent?.times(other = 2u.toUByte()))
}

private fun ULong.checkedUnsignedDivision(other: UInt): String =
    try { "${div(other = other)}" } catch (e: ArithmeticException) { "caught-div" }

private fun ULong?.checkedUnsignedRemainder(other: () -> UInt): String =
    try { "${this?.rem(other = other())}" } catch (e: ArithmeticException) { "caught-rem" }

private fun case_unsigned_division_and_remainder_use_checked_arithmetic() {
    val high: ULong = 18446744073709551615uL
    val absent: ULong? = null
    var evaluations = 0
    val zero: () -> UInt = { evaluations += 1; 0u }
    println(high.checkedUnsignedDivision(2u))
    println(high.checkedUnsignedDivision(0u))
    println(high.checkedUnsignedRemainder({ 2u }))
    println(high.checkedUnsignedRemainder(zero))
    println(absent.checkedUnsignedRemainder(zero))
    println(evaluations)
}

private fun unsignedFlooringFloorDirect(a: ULong, b: UInt): String =
    try { "${a.floorDiv(other = b)}" } catch (e: ArithmeticException) { "caught-floor-direct" }
private fun ULong.unsignedFlooringFloorImplicit(b: UInt): String =
    try { "${floorDiv(other = b)}" } catch (e: ArithmeticException) { "caught-floor-implicit" }
private fun unsignedFlooringFloorSafe(a: ULong?, rhs: () -> UInt): String =
    try { "${a?.floorDiv(other = rhs())}" } catch (e: ArithmeticException) { "caught-floor-safe" }
private fun unsignedFlooringModDirect(a: ULong, b: UShort): String =
    try { "${a.mod(other = b)}" } catch (e: ArithmeticException) { "caught-mod-direct" }
private fun ULong.unsignedFlooringModImplicit(b: UShort): String =
    try { "${mod(other = b)}" } catch (e: ArithmeticException) { "caught-mod-implicit" }
private fun unsignedFlooringModSafe(a: ULong?, rhs: () -> UShort): String =
    try { "${a?.mod(other = rhs())}" } catch (e: ArithmeticException) { "caught-mod-safe" }
private fun case_unsigned_flooring_uses_kotlin_extension_declarations() {
    val high = 18446744073709551615uL
    var calls = 0
    val floorZero: () -> UInt = { calls += 1; 0u }
    val modZero: () -> UShort = { calls += 1; 0u.toUShort() }
    println(unsignedFlooringFloorDirect(high, 0u))
    println(high.unsignedFlooringFloorImplicit(0u))
    println(unsignedFlooringFloorSafe(high, floorZero))
    println(unsignedFlooringFloorSafe(null, floorZero))
    println(unsignedFlooringFloorDirect(high, 2u))
    println(unsignedFlooringModDirect(high, 0u.toUShort()))
    println(high.unsignedFlooringModImplicit(0u.toUShort()))
    println(unsignedFlooringModSafe(high, modZero))
    println(unsignedFlooringModSafe(null, modZero))
    println(unsignedFlooringModDirect(high, 2u.toUShort()))
    println(calls)
}

private fun signedFlooringFloorDirect(a: Int, b: Byte): String =
    try { "${a.floorDiv(other = b)}" } catch (e: ArithmeticException) { "caught-floor-direct" }
private fun Long.signedFlooringFloorImplicit(b: Int): String =
    try { "${floorDiv(other = b)}" } catch (e: ArithmeticException) { "caught-floor-implicit" }
private fun signedFlooringFloorSafe(a: Long?, rhs: () -> Int): String =
    try { "${a?.floorDiv(other = rhs())}" } catch (e: ArithmeticException) { "caught-floor-safe" }
private fun signedFlooringModDirect(a: Int, b: Byte): String =
    try { "${a.mod(other = b)}" } catch (e: ArithmeticException) { "caught-mod-direct" }
private fun Long.signedFlooringModImplicit(b: Short): String =
    try { "${mod(other = b)}" } catch (e: ArithmeticException) { "caught-mod-implicit" }
private fun signedFlooringModSafe(a: Long?, rhs: () -> Short): String =
    try { "${a?.mod(other = rhs())}" } catch (e: ArithmeticException) { "caught-mod-safe" }
private fun case_signed_flooring_uses_kotlin_extension_declarations() {
    var calls = 0
    val floorZero: () -> Int = { calls += 1; 0 }
    val modZero: () -> Short = { calls += 1; 0.toShort() }
    println(signedFlooringFloorDirect(-7, 0.toByte()))
    println((-7L).signedFlooringFloorImplicit(0))
    println(signedFlooringFloorSafe(-7L, floorZero))
    println(signedFlooringFloorSafe(null, floorZero))
    println(signedFlooringFloorDirect(-7, 3.toByte()))
    println(signedFlooringModDirect(-7, 0.toByte()))
    println((-7L).signedFlooringModImplicit(0.toShort()))
    println(signedFlooringModSafe(-7L, modZero))
    println(signedFlooringModSafe(null, modZero))
    println(signedFlooringModDirect(7, (-3).toByte()))
    println(calls)
    val small: Short = (-7).mod(other = 3.toShort())
    println(small)
    println((-2147483647 - 1).floorDiv(other = -1))
    println((-9223372036854775807L - 1L).floorDiv(other = -1L))
    println((-9223372036854775807L - 1L).mod(other = -1L))
}

private fun Float.truncatedThroughImplicitReceiver(): Long = toLong()
private fun Double.truncatedThroughImplicitReceiver(): Int = toInt()

private fun case_floating_integral_members_truncate_and_saturate() {
    val floatValue: Float = -3.75f
    val doubleValue: Double = 6.75
    val safeFloat: Float? = Float.POSITIVE_INFINITY
    val safeDouble: Double? = Double.NEGATIVE_INFINITY
    val absentFloat: Float? = null
    val absentDouble: Double? = null
    println(floatValue.toInt())
    println(doubleValue.toLong())
    println(floatValue.truncatedThroughImplicitReceiver())
    println(doubleValue.truncatedThroughImplicitReceiver())
    println(safeFloat?.toInt())
    println(safeDouble?.toLong())
    println(Float.NaN.toLong())
    println(Double.NaN.toInt())
    println(absentFloat?.toLong())
    println(absentDouble?.toInt())
}

private fun Float.widenThroughImplicitReceiver(): Double = toDouble()
private fun Double.narrowThroughImplicitReceiver(): Float = toFloat()

private fun case_floating_width_members_preserve_ieee_values() {
    fun report(x: Float, y: Double) {
        println("${x.toDouble().toRawBits()}:${x.widenThroughImplicitReceiver().toRawBits()}:${y.toFloat().toRawBits()}:${y.narrowThroughImplicitReceiver().toRawBits()}")
    }
    fun reportSafe(x: Float?, y: Double?) {
        println("${x?.toDouble()?.toRawBits()}:${y?.toFloat()?.toRawBits()}")
    }
    report(-0.0f, -0.0)
    report(1.0000001f, 1.0000001)
    report(Float.MIN_VALUE, 1.0e-60)
    report(Float.POSITIVE_INFINITY, 1.0e60)
    report(Float.NEGATIVE_INFINITY, -1.0e60)
    report(Float.NaN, Double.NaN)
    reportSafe(null, null)
    reportSafe(-0.0f, -0.0)
}

private var primitiveSafeCallArgumentCount: Int = 0
private fun nextPrimitiveSafeCallArgument(): Int { primitiveSafeCallArgumentCount += 1; return primitiveSafeCallArgumentCount }
private fun Long.safeCallMarker(x: Int): String = "${this}:${x}"
private fun ULong.safeCallMarker(x: Int): String = "${this}:${x}"
private fun Double.safeCallMarker(x: Int): String = "${this.toRawBits()}:${x}"
private fun safePlainLong(v: Long): String? = v?.safeCallMarker(nextPrimitiveSafeCallArgument())
private fun safePlainULong(v: ULong): String? = v?.safeCallMarker(nextPrimitiveSafeCallArgument())
private fun safePlainDouble(v: Double): String? = v?.safeCallMarker(nextPrimitiveSafeCallArgument())
private fun safeNullableLong(v: Long?): String? = v?.safeCallMarker(nextPrimitiveSafeCallArgument())
private fun safeNullableULong(v: ULong?): String? = v?.safeCallMarker(nextPrimitiveSafeCallArgument())
private fun safeNullableDouble(v: Double?): String? = v?.safeCallMarker(nextPrimitiveSafeCallArgument())
private fun safePlainNarrow(v: Double): Float? = v?.toFloat()
private fun safeNullableNarrow(v: Double?): Float? = v?.toFloat()
private fun case_proven_primitive_safe_receiver_preserves_sentinel_values() {
    primitiveSafeCallArgumentCount = 0
    val signed = Long.MIN_VALUE
    val unsigned = 9223372036854775808uL
    println(safePlainLong(signed))
    println(safePlainULong(unsigned))
    println(safePlainDouble(-0.0))
    println(safeNullableLong(signed))
    println(safeNullableULong(unsigned))
    println(safeNullableDouble(-0.0))
    println(safeNullableLong(null))
    println(safeNullableULong(null))
    println(safeNullableDouble(null))
    println(safePlainNarrow(-0.0)?.toRawBits())
    println(safeNullableNarrow(-0.0)?.toRawBits())
    println(safeNullableNarrow(null))
    println(primitiveSafeCallArgumentCount)
}

private fun Byte.narrowSignedImplicitFloat(): Float = toFloat()
private fun Byte.narrowSignedImplicitDouble(): Double = toDouble()
private fun Short.narrowSignedImplicitFloat(): Float = toFloat()
private fun Short.narrowSignedImplicitDouble(): Double = toDouble()
private fun narrowSignedFloatingRow(value: Byte): String =
    "${value.toFloat()}:${value.toDouble()}:${value.narrowSignedImplicitFloat()}:${value.narrowSignedImplicitDouble()}"
private fun narrowSignedFloatingRow(value: Short): String =
    "${value.toFloat()}:${value.toDouble()}:${value.narrowSignedImplicitFloat()}:${value.narrowSignedImplicitDouble()}"
private fun narrowSignedFloatingSafe(b: Byte?, s: Short?): String =
    "${b?.toFloat()}:${b?.toDouble()}:${s?.toFloat()}:${s?.toDouble()}"
private fun narrowSignedFloatingFromAny(value: Any): String = when (value) {
    is Byte -> "${value.toFloat()}:${value.toDouble()}"
    is Short -> "${value.toFloat()}:${value.toDouble()}"
    else -> "other"
}
private fun narrowSignedFloatingFromNumber(value: Number): String = "${value.toFloat()}:${value.toDouble()}"
private fun case_narrow_signed_members_widen_without_losing_sign() {
    val bMin: Byte = -128
    val bMax: Byte = 127
    val sMin: Short = -32768
    val sMax: Short = 32767
    println(narrowSignedFloatingRow(bMin))
    println(narrowSignedFloatingRow(bMax))
    println(narrowSignedFloatingRow(sMin))
    println(narrowSignedFloatingRow(sMax))
    println(narrowSignedFloatingSafe(bMin, sMin))
    println(narrowSignedFloatingSafe(null, sMax))
    println(narrowSignedFloatingSafe(bMax, null))
    println(narrowSignedFloatingSafe(null, null))
    println(narrowSignedFloatingFromAny(bMin))
    println(narrowSignedFloatingFromAny(sMax))
    println(narrowSignedFloatingFromNumber(bMin))
    println(narrowSignedFloatingFromNumber(sMin))
}

private fun Float.implicitFloatingIdentity(): Float = toFloat()
private fun Double.implicitFloatingIdentity(): Double = toDouble()
private fun floatIdentityRow(v: Float): String = "${v.toFloat().toRawBits()}:${v.implicitFloatingIdentity().toRawBits()}"
private fun doubleIdentityRow(v: Double): String = "${v.toDouble().toRawBits()}:${v.implicitFloatingIdentity().toRawBits()}"
private fun floatSafeIdentity(v: Float?): Int? = v?.toFloat()?.toRawBits()
private fun doubleSafeIdentity(v: Double?): Long? = v?.toDouble()?.toRawBits()
private fun doubleNonNullSafeIdentity(v: Double): Long? = v?.toDouble()?.toRawBits()
private fun floatingIdentityFromAny(v: Any): String = when (v) {
    is Float -> v.toFloat().toRawBits().toString()
    is Double -> v.toDouble().toRawBits().toString()
    else -> "other"
}
private fun case_floating_identity_preserves_raw_payload_bits() {
    println(floatIdentityRow(-0.0f))
    println(doubleIdentityRow(-0.0))
    println(floatIdentityRow(Float.fromBits(0x7fc01234)))
    println(doubleIdentityRow(Double.fromBits(0x7ff8000000001234L)))
    println(floatSafeIdentity(-0.0f))
    println(doubleSafeIdentity(-0.0))
    println(doubleNonNullSafeIdentity(-0.0))
    println(floatSafeIdentity(null))
    println(doubleSafeIdentity(null))
    println(floatingIdentityFromAny(-0.0f))
    println(floatingIdentityFromAny(-0.0))
}

private fun Int.jvmImplicitSignedFloat(): Float = toFloat()
private fun Long.jvmImplicitSignedFloat(): Float = toFloat()
private fun Long.jvmImplicitSignedDouble(): Double = toDouble()
private fun Int.toFloat(marker: String): String = marker
private fun Int.jvmImplicitNumericUser(marker: String): String = toFloat(marker = marker)
private fun Int.jvmImplicitNumericLocal(): Float {
    fun toFloat(): Float = 73.25f
    return toFloat()
}
private fun Int?.jvmImplicitSafeSignedFloat(): Float? = this?.jvmImplicitSignedFloat()
private fun Long?.jvmImplicitSafeSignedDouble(): Double? = this?.jvmImplicitSignedDouble()
private fun case_implicit_signed_floating_conversions_use_selected_declarations() {
    val signed: Int = -129
    val rounded: Long = 16_777_217L
    val beyondExact: Long = 9_007_199_254_740_993L
    val min: Long = Long.MIN_VALUE
    println(signed.jvmImplicitSignedFloat())
    println(rounded.jvmImplicitSignedFloat())
    println(rounded.jvmImplicitSignedDouble())
    println(beyondExact.jvmImplicitSignedDouble().toRawBits())
    println(min.jvmImplicitSignedDouble().toRawBits())
    println(signed.jvmImplicitNumericUser("user"))
    println(signed.jvmImplicitNumericLocal())
    println((null as Int?).jvmImplicitSafeSignedFloat())
    println((null as Long?).jvmImplicitSafeSignedDouble())
    println(signed.jvmImplicitSafeSignedFloat())
    println(rounded.jvmImplicitSafeSignedDouble())
}

private fun case_floating_mod_uses_kotlin_extension_declarations() {
    val f = -7.0f
    val d = -7.0
    val nullable: Float? = f
    val absent: Double? = null
    val ff: Float = f.mod(other = 3.0f)
    val fd: Double = nullable?.mod(other = 3.0) ?: -1.0
    val df: Double = d.mod(other = 3.0f)
    val dd: Double = 7.0.mod(other = -3.0)
    println("$ff,$fd,$df,$dd")
    println(absent?.mod(other = 3.0f))
    println((-0.0f).mod(other = 3.0f).toBits())
    println((-0.0).mod(other = 3.0).toBits())
    println((-1.0f).mod(other = Double.POSITIVE_INFINITY))
    println(1.0.mod(other = Float.NEGATIVE_INFINITY))
    println(7.0f.mod(other = 0.0f).isNaN())
    println(Double.POSITIVE_INFINITY.mod(other = 2.0).isNaN())
}

private fun charPlusAsMember(c: Char, other: String): String = c.plus(other = other)
private fun charPlusAsOperator(c: Char, other: String): String = c + other
private fun Char.charPlusImplicit(other: String): String = plus(other = other)
private fun charPlusSafely(c: Char?, other: String): String? = c?.plus(other = other)

private fun Char.keepCharThroughImplicitReceiver(): Char = toChar()
private fun Char?.keepNullableChar(): Char? = this?.toChar()
private fun charIdentityFromAny(value: Any): Char? = if (value is Char) value.toChar() else null
private fun printCharIdentity(c: Char) {
    println("${c.toChar().code}:${c.keepCharThroughImplicitReceiver().code}:${c.keepNullableChar()?.code}:${charIdentityFromAny(c)?.code}")
}
private fun case_char_identity_preserves_code_units() {
    printCharIdentity('\u0000')
    printCharIdentity('A')
    printCharIdentity('\u00E9')
    printCharIdentity('\uD800')
    printCharIdentity('\uFFFF')
    println((null as Char?).keepNullableChar())
    println(charIdentityFromAny(65))
}

private fun case_char_plus_string_uses_declared_operator() {
    println(charPlusAsMember('a', "b"))
    println(charPlusAsOperator('日', "本"))
    println(charPlusSafely('x', "yz"))
    println(charPlusSafely(null, "never"))
    println('q'.charPlusImplicit("w"))
    println(charPlusAsOperator('あ', ""))
    println('a' + 1)
    println('d' - 'b')
}

private fun mixedPrimitiveAdd(value: Float, other: Int): Float = value.plus(other = other)
private fun mixedPrimitiveSafeSubtract(value: Float?, other: Double): Double? = value?.minus(other = other)
private fun mixedPrimitiveSafeMultiply(value: Long?, other: Float): Float? = value?.times(other = other)
private fun mixedPrimitiveDivide(value: Float, other: Double): Double = value.div(other = other)
private fun mixedPrimitiveRemainder(value: Int, other: Float): Float = value.rem(other = other)
private fun Char.implicitPrimitiveShift(other: Int): Char = plus(other = other)
private fun Char.implicitPrimitiveDistance(other: Char): Int = minus(other = other)
private fun safePrimitiveDistance(value: Char?, other: Char): Int? = value?.minus(other = other)

private fun case_declared_primitive_arithmetic_uses_promoted_operands() {
    println(mixedPrimitiveAdd(0.25f, -2))
    println(mixedPrimitiveSafeSubtract(0.5f, 2.5))
    println(mixedPrimitiveSafeSubtract(null, 2.5))
    println(mixedPrimitiveSafeMultiply(-8L, 0.5f))
    println(mixedPrimitiveDivide(7.0f, 2.0))
    println(mixedPrimitiveDivide(1.0f, 0.0))
    println(mixedPrimitiveRemainder(-15, 4.5f))
    println('h'.implicitPrimitiveShift(7))
    println('a'.implicitPrimitiveDistance('d'))
    println(safePrimitiveDistance('a', 'd'))
    println(safePrimitiveDistance(null, 'd'))
}

// KUU-2899: Any smartcasts must use IEEE primitive comparison semantics.
fun eq5(a: Any?, b: Any?): Boolean? = if (a is Double && b is Double) a == b else null
fun lt5(a: Any?, b: Any?): Boolean? = if (a is Double && b is Double) a < b else null

fun doubleComparisons(a: Any?, b: Any?) {
    if (a is Double && b is Double) {
        println(a == b)
        println(a != b)
        println(a < b)
        println(a > b)
        println(a <= b)
        println(a >= b)
    } else {
        println("not-double")
    }
}

fun floatComparisons(a: Any?, b: Any?) {
    if (a is Float && b is Float) {
        println(a == b)
        println(a != b)
        println(a < b)
        println(a > b)
        println(a <= b)
        println(a >= b)
    } else {
        println("not-float")
    }
}

fun whenDouble(value: Any?): String = if (value is Double) when (value) {
    -0.0 -> "zero"
    Double.NaN -> "nan"
    else -> "other"
} else "not-double"

fun whenFloat(value: Any?): String = if (value is Float) when (value) {
    -0.0f -> "zero"
    Float.NaN -> "nan"
    else -> "other"
} else "not-float"

fun declaredDoubleEquals(a: Double?, b: Double?): Boolean = a!! == b!!
fun boxedEquals(a: Any?, b: Any?): Boolean = a == b

private fun caseAnySmartcastIEEEComparisons() {
    println(eq5(-0.0, 0.0))
    println(lt5(-0.0, 0.0))
    doubleComparisons(-0.0, 0.0)
    doubleComparisons(Double.NaN, Double.NaN)
    doubleComparisons(Double.NaN, 0.0)
    doubleComparisons(null, 0.0)
    floatComparisons(-0.0f, 0.0f)
    floatComparisons(Float.NaN, Float.NaN)
    floatComparisons(Float.NaN, 0.0f)
    floatComparisons(null, 0.0f)
    println(whenDouble(-0.0))
    println(whenDouble(0.0))
    println(whenDouble(Double.NaN))
    println(whenDouble(null))
    println(whenFloat(-0.0f))
    println(whenFloat(0.0f))
    println(whenFloat(Float.NaN))
    println(whenFloat(null))
    println(declaredDoubleEquals(-0.0, 0.0))
    println(declaredDoubleEquals(Double.NaN, Double.NaN))
    println(boxedEquals(-0.0, 0.0))
    println(boxedEquals(Double.NaN, Double.NaN))
}

fun main() {
    println("[any_smartcast_ieee_comparisons]")
    caseAnySmartcastIEEEComparisons()
    println("[generic_string_empty_blank_extensions]")
    caseGenericStringEmptyBlankExtensions()
    println("[edge_compiles_math_edge_cases]")
    caseEdgeCompilesMathEdgeCases()
    println("[edge_math_float_pure_kotlin_overloads]")
    caseEdgeMathFloatPureKotlinOverloads()
    println("[edge_compiles_math_pow_int_special_cases]")
    caseEdgeCompilesMathPowIntSpecialCases()
    println("[edge_compiles_na_nrelational_operators]")
    caseEdgeCompilesNaNRelationalOperators()
    println("[edge_compiles_min_of_float_edge_cases]")
    caseEdgeCompilesMinOfFloatEdgeCases()
    println("[edge_compiles_min_of_float3_args]")
    caseEdgeCompilesMinOfFloat3Args()
    println("[edge_compiles_min_of_float_na_nand_signed_zero]")
    caseEdgeCompilesMinOfFloatNaNAndSignedZero()
    println("[edge_compiles_min_of_double_na_nand_signed_zero]")
    caseEdgeCompilesMinOfDoubleNaNAndSignedZero()
    println("[edge_compiles_max_of_float_edge_cases]")
    caseEdgeCompilesMaxOfFloatEdgeCases()
    println("[edge_compiles_max_of_float3_args]")
    caseEdgeCompilesMaxOfFloat3Args()
    println("[edge_compiles_max_of_floating_point_na_nand_signed_zero]")
    caseEdgeCompilesMaxOfFloatingPointNaNAndSignedZero()

    println("[primitive_comparison_min_of_int_vararg]")
    casePrimitiveComparisonMinOfIntVararg()
    println("[primitive_comparison_min_max_of_double_three_arg]")
    casePrimitiveComparisonMinMaxOfDoubleThreeArg()
    println("[primitive_comparison_max_of_short_three_arg]")
    casePrimitiveComparisonMaxOfShortThreeArg()
    println("[primitive_comparison_min_of_float_three_arg]")
    casePrimitiveComparisonMinOfFloatThreeArg()
    println("[primitive_comparison_min_max_of_double_two_arg]")
    casePrimitiveComparisonMinMaxOfDoubleTwoArg()

    println("[ordered_comparison_unsigned_comparison_max_of]")
    caseOrderedComparisonUnsignedComparisonMaxOf()
    println("[ordered_comparison_unsigned_comparison_min_of]")
    caseOrderedComparisonUnsignedComparisonMinOf()
    println("[integral_vararg_min_max_of_long_vararg]")
    caseIntegralVarargMinMaxOfLongVararg()
    println("[integral_vararg_min_of_byte_vararg]")
    caseIntegralVarargMinOfByteVararg()

    println("[raw_string_simple_name_templates]")
    case_raw_string_simple_name_templates()
    println("[int_conversion_float_byte_short]")
    case_int_conversion_float_byte_short()
    println("[int_literal_min_max_top_level]")
    case_int_literal_min_max_top_level()
    println("[comparable_nan_orders_after_finite]")
    case_comparable_nan_orders_after_finite()
    caseGenericDoubleUpperBoundArithmetic()
    println("[java_util_locale_calendar_timezone]")
    case_java_util_locale_calendar_timezone()
    println("[i18n_common_edge_cases]")
    caseI18NCommonEdgeCases()
    println("[java_util_calendar_timezone_property]")
    case_java_util_calendar_timezone_property()

    println("[ulong_decimal_formatting_high_bit]")
    case_ulong_decimal_formatting_high_bit()
    println("[ulong_string_templates_high_bit_and_nullable]")
    case_ulong_string_templates_high_bit_and_nullable()
    println("[unsigned_toString_radix]")
    case_codegen_unsigned_tostring_radix()
    println("[utf8_string_round_trip] ${caseUtf8StringRoundTrip()}")
    println("[integer_overflow_format] ${caseIntegerOverflowAndFormatting()}")
    println("[unsigned_scalar_narrowing_conversions]")
    case_unsigned_scalar_narrowing_conversions()
    println("[generic_unsigned_upper_bound]")
    caseGenericUnsignedUpperBound()
    println("[generic_unsigned_upper_bound_positive]")
    caseGenericUnsignedUpperBoundPositive()
    println("[signed_unsigned_scalar_reinterpretation]")
    case_signed_unsigned_scalar_reinterpretation()
    println("[uint_companion_and_type_boundary_values]")
    case_uint_companion_and_type_boundary_values()
    println("[uint_add_subtract_multiply_wraps]")
    case_uint_add_subtract_multiply_wraps()
    println("[ulong_to_uint_truncation_and_control]")
    case_ulong_to_uint_truncation_and_control()
    println("[unsigned_narrowing_regression] ${caseUnsignedNarrowingRegression()}")
    println("[boxed_numeric_sentinels] ${caseBoxedNumericSentinels()}")
    println("[any_member_dispatch_representations]")
    caseAnyMemberDispatchRepresentations()

    println("[integral_max_of_byte_three_arg]")
    caseIntegralMaxOfByteThreeArg()
    println("[integral_min_max_of_int_two_arg]")
    caseIntegralMinMaxOfIntTwoArg()
    println("[integral_max_of_long_two_arg]")
    caseIntegralMaxOfLongTwoArg()
    println("[integral_min_of_byte_two_arg]")
    caseIntegralMinOfByteTwoArg()
    println("[string_api_contract_negative_pad]")
    case_string_api_contract_negative_pad()
    println("[char_sequence_member_access]")
    caseCharSequenceMemberAccess()
    println("[string_builder]")
    case_string_builder()
    println("[string_builder_capacity]")
    case_string_builder_capacity()
    println("[string_builder_index_out_of_bounds]")
    case_string_builder_index_out_of_bounds()
    println("[string_builder_insert_typed]")
    case_string_builder_insert_typed()
    println("[string_chunked_windowed]")
    case_string_chunked_windowed()
    println("[string_compareto]")
    case_string_compareto()
    println("[string_contains]")
    case_string_contains()
    println("[kuu3702_chararray_concat_safe_call]")
    caseKuu3702CharArrayConcatSafeCall()
    println("[string_conversions]")
    case_string_conversions()
    println("[kuu3902_boxed_value_class_tostring]")
    case_kuu3902_boxed_value_class_tostring()
    println("[string_decode_to_string_jvm]")
    case_string_decode_to_string_jvm()
    println("[string_equality_content]")
    case_string_equality_content()
    println("[string_find]")
    case_string_find()
    println("[string_fold]")
    case_string_fold()
    println("[hex_format_builder_bare_assignment]")
    caseKuu1767BareHexFormatAssignment()
    println("[string_format_boolean]")
    case_string_format_boolean()
    println("[string_format_companion]")
    case_string_format_companion()
    println("[string_format_decimal_rounding]")
    case_string_format_decimal_rounding()
    println("[hex_format_builder_validation]")
    caseKuu1767HexValidation()
    println("[string_format_integer_width]")
    case_string_format_integer_width()
    println("[string_format_java_compat]")
    case_string_format_java_compat()
    println("[string_format_null]")
    case_string_format_null()
    println("[string_format_positional]")
    case_string_format_positional()
    println("[string_format_spread]")
    case_string_format_spread()
    println("[string_format_string_precision]")
    case_string_format_string_precision()
    println("[string_get]")
    case_string_get()
    println("[string_hof_scalars]")
    case_string_hof_scalars()
    println("[string_indent]")
    case_string_indent()
    println("[string_index_out_of_bounds_exception]")
    case_string_index_out_of_bounds_exception()
    println("[string_indexof_advanced]")
    case_string_indexof_advanced()
    println("[string_indexof_char]")
    case_string_indexof_char()
    println("[string_indexoffirst_indexoflast]")
    case_string_indexoffirst_indexoflast()
    println("[string_is_blank_unicode]")
    case_string_is_blank_unicode()
    println("[string_is_char_sequence_runtime_built]")
    case_string_is_char_sequence_runtime_built()
    println("[string_is_empty_blank]")
    case_string_is_empty_blank()

    println("[string_lastindexof_char]")
    case_string_lastindexof_char()
    println("[string_lastindexof_defaults]")
    case_string_lastindexof_defaults()
    println("[string_literal_line_breaks]")
    case_string_literal_line_breaks()
    println("[string_lookup_ignorecase]")
    case_string_lookup_ignorecase()
    println("[string_map_then_sum]")
    case_string_map_then_sum()
    println("[string_numeric_parse]")
    case_string_numeric_parse()
    println("[string_oneach]")
    case_string_oneach()
    println("[string_oneachindexed]")
    case_string_oneachindexed()
    println("[string_operator_utf16_equality]")
    case_string_operator_utf16_equality()
    println("[string_orempty]")
    case_string_orempty()
    println("[string_remove_prefix_suffix_surrounding]")
    case_string_remove_prefix_suffix_surrounding()
    println("[string_remove_suffix]")
    case_string_remove_suffix()
    println("[string_remove_surrounding]")
    case_string_remove_surrounding()
    println("[string_replace_first_char]")
    case_string_replace_first_char()
    println("[string_replaceafter]")
    case_string_replaceafter()
    println("[string_replaceafterlast]")
    case_string_replaceafterlast()
    println("[string_replacebefore]")
    case_string_replacebefore()
    println("[string_replacebeforelast]")
    case_string_replacebeforelast()
    println("[string_replaceindent]")
    case_string_replaceindent()
    println("[string_search_non_ascii]")
    case_string_search_non_ascii()
    println("[string_slice]")
    case_string_slice()
    println("[string_split_limit_ignorecase]")
    case_string_split_limit_ignorecase()
    println("[string_starts_ends_with]")
    case_string_starts_ends_with()
    println("[string_substring_before_after]")
    case_string_substring_before_after()
    println("[string_take_drop]")
    case_string_take_drop()
    println("[string_template_complex]")
    case_string_template_complex()
    println("[string_toInt_radix]")
    case_string_toInt_radix()
    println("[string_toboolean]")
    case_string_toboolean()
    println("[string_trimstart_trimend]")
    case_string_trimstart_trimend()
    println("[string_vararg_trim_return_types]")
    caseStringVarargTrimReturnTypes()
    println("[string_utf16_normalization]")
    case_string_utf16_normalization()
    println("[string_zip]")
    case_string_zip()
    println("[implicit_numeric_addition_promotes_both_operands]")
    case_implicit_numeric_addition_promotes_both_operands()
    println("[implicit_numeric_subtraction_promotes_both_operands]")
    case_implicit_numeric_subtraction_promotes_both_operands()
    println("[implicit_numeric_multiplication_promotes_both_operands]")
    case_implicit_numeric_multiplication_promotes_both_operands()
    println("[implicit_numeric_division_promotes_and_preserves_exceptions]")
    case_implicit_numeric_division_promotes_and_preserves_exceptions()
    println("[implicit_numeric_remainder_promotes_and_preserves_exceptions]")
    case_implicit_numeric_remainder_promotes_and_preserves_exceptions()
    case_unsigned_addition_promotes_and_wraps_at_the_result_width()
    case_unsigned_subtraction_and_multiplication_wrap_at_the_result_width()
    case_unsigned_division_and_remainder_use_checked_arithmetic()
    case_unsigned_flooring_uses_kotlin_extension_declarations()
    case_signed_flooring_uses_kotlin_extension_declarations()
    case_floating_mod_uses_kotlin_extension_declarations()
    println("[floating_integral_members_truncate_and_saturate]")
    case_floating_integral_members_truncate_and_saturate()
    println("[floating_width_members_preserve_ieee_values]")
    case_floating_width_members_preserve_ieee_values()
    println("[narrow_signed_members_widen_without_losing_sign]")
    case_narrow_signed_members_widen_without_losing_sign()
    println("[floating_identity_preserves_raw_payload_bits]")
    case_floating_identity_preserves_raw_payload_bits()
    println("[implicit_signed_floating_conversions_use_selected_declarations]")
    case_implicit_signed_floating_conversions_use_selected_declarations()
    println("[proven_primitive_safe_receiver_preserves_sentinel_values]")
    case_proven_primitive_safe_receiver_preserves_sentinel_values()
    println("[char_plus_string_uses_declared_operator]")
    case_char_plus_string_uses_declared_operator()
    println("[char_identity_preserves_code_units]")
    case_char_identity_preserves_code_units()
    println("[declared_primitive_arithmetic_uses_promoted_operands]")
    case_declared_primitive_arithmetic_uses_promoted_operands()
    println("[shift_amount_masking]")
    case_shift_amount_masking()
    println("[narrow_signed_identity_preserves_value_and_null]")
    case_narrow_signed_identity_preserves_value_and_null()
    println("[unsigned_identity_preserves_value_and_nullable_tag]")
    case_unsigned_identity_preserves_value_and_nullable_tag()
    println("[signed_wide_identity_preserves_value_and_nullable_tag]")
    case_signed_wide_identity_preserves_value_and_nullable_tag()
    println("[boxed_long_to_u_long_preserves_unsigned_equality]")
    case_boxed_long_to_u_long_preserves_unsigned_equality()
    println("[number_typed_primitive_dispatches_all_conversions]")
    case_number_typed_primitive_dispatches_all_conversions()
    println("[is_check_distinguishes_int_and_long_through_any]")
    case_is_check_distinguishes_int_and_long_through_any()
    println("[when_is_branch_distinguishes_int_and_long_through_any]")
    case_when_is_branch_distinguishes_int_and_long_through_any()
    println("[codegen_compiles_min_of_long_edge_cases]")
    caseCodegenCompilesMinOfLongEdgeCases()
    println("[codegen_min_of_long_returns_correct_type]")
    caseCodegenMinOfLongReturnsCorrectType()
    println("[safe_cast_returns_null_for_mismatched_numeric_type]")
    case_safe_cast_returns_null_for_mismatched_numeric_type()
    println("[cast_throws_class_cast_exception_for_mismatched_numeric_type]")
    case_cast_throws_class_cast_exception_for_mismatched_numeric_type()
    println("[string_builder_append_code_point]")
    caseStringBuilderAppendCodePoint()
}

// KUU-2040: preserve the independently typed reproducer and UTF-16 boundaries.
fun append(builder: StringBuilder, cp: Int): StringBuilder = builder.appendCodePoint(cp)

fun firstCodeUnit(text: String): Int = text[0].code
fun clear(builder: StringBuilder) { builder.delete(0, builder.length) }
fun resetLength(builder: StringBuilder) { builder.setLength(0) }

private fun codes(text: CharSequence): String {
    val result = StringBuilder()
    var index = 0
    while (index < text.length) {
        if (index > 0) result.append(',')
        result.append(text[index].code)
        index++
    }
    return result.toString()
}

private fun caseStringBuilderAppendCodePoint() {
    val points = intArrayOf(0, 1, 65, 0xE9, 0xD7FF, 0xD800, 0xDBFF, 0xDC00,
                           0xDFFF, 0xE000, 0xFFFF, 0x10000, 0x1F600, 0x10FFFF)
    for (cp in points) {
        val builder = StringBuilder("p")
        val returned = append(builder, cp)
        println("$cp:${builder.length}:${returned === builder}:${codes(builder)}:${codes(builder.toString())}")
    }

    // Invalid input must throw the JVM exception type before mutating the buffer.
    for (cp in intArrayOf(-1, 0x110000, Int.MIN_VALUE, Int.MAX_VALUE)) {
        val builder = StringBuilder("unchanged")
        val capacity = builder.capacity()
        try {
            append(builder, cp)
            println("missing-exception:$cp")
        } catch (e: IllegalArgumentException) {
            println("invalid:$cp:$builder:${builder.length}:${builder.capacity() == capacity}")
        }
    }

    val decimal = StringBuilder().append(65).appendCodePoint(65)
    println("decimal:$decimal")
    val chained = StringBuilder().appendCodePoint(65).appendCodePoint(0x1F600)
    println("chained:$chained:${chained.length}")
    println("implicit:" + buildString { appendCodePoint(0x1F600) })

    // Match xenocom's two call shapes: sb.appendCodePoint(codePoint) and
    // word.appendCodePoint(outputCodePoint), including the NBSP substitution.
    // https://github.com/xenomachina/xenocom/blob/745f41619f2e230b2705fa50835bb85ea6532963/src/main/kotlin/TextTerm.kt#L43
    // The second call is at line 123 of the same revision.
    val sb = StringBuilder()
    val word = StringBuilder()
    for (codePoint in intArrayOf(65, 0x1F600, 0xA0)) {
        sb.appendCodePoint(codePoint)
        val outputCodePoint = if (codePoint == 0xA0) ' '.code else codePoint
        word.appendCodePoint(outputCodePoint)
    }
    println("xenocom:${codes(sb)}:${codes(word)}")

    println("control:${firstCodeUnit("A")}")
    clear(sb)
    resetLength(word)
    println("cleared:${sb.length}:${word.length}")
}
