// DIFF_JVM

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

fun caseUnsignedNarrowingRegression(): String {
    val maximum = ULong.MAX_VALUE.toUInt()
    val wrapped = 4_294_967_301uL.toUInt()
    return "$maximum|${maximum == UInt.MAX_VALUE}|$wrapped"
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

fun main() {
    println("[utf8_string_round_trip] ${caseUtf8StringRoundTrip()}")
    println("[integer_overflow_format] ${caseIntegerOverflowAndFormatting()}")
    println("[unsigned_narrowing_regression] ${caseUnsignedNarrowingRegression()}")
    println("[boxed_numeric_sentinels] ${caseBoxedNumericSentinels()}")
}
