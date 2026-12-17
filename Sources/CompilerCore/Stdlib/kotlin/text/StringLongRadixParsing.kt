package kotlin.text

public fun String.toLong(): Long = toLong(10)

public fun String.toLong(radix: Int): Long {
    val parsed = parseSignedLong(this, checkRadix(radix))
    if (parsed != null) return parsed
    val inputMessage = "For input string: \"$this\""
    throw NumberFormatException(if (radix == 10) inputMessage else "$inputMessage under radix $radix")
}

public fun String.toLongOrNull(): Long? = toLongOrNull(10)

public fun String.toLongOrNull(radix: Int): Long? = parseSignedLong(this, checkRadix(radix))

// CharSequence boxes a native flat String once; indexing then uses its cached UTF-16 units.
private fun parseSignedLong(input: CharSequence, radix: Int): Long? {
    val length = input.length
    if (length == 0) return null

    val first = input[0]
    val negative = first == '-'
    var index = if (negative || first == '+') 1 else 0
    if (index == length) return null

    // The negative range can represent Long.MIN_VALUE as well as -Long.MAX_VALUE.
    val limit = if (negative) Long.MIN_VALUE else -Long.MAX_VALUE
    val base = radix.toLong()
    val multiplyLimit = limit / base
    var result = 0L
    while (index < length) {
        val digit = __charDigitValue(input[index].code)
        if (digit < 0 || digit >= radix || result < multiplyLimit) return null
        result *= base
        if (result < limit + digit.toLong()) return null
        result -= digit.toLong()
        index++
    }
    return if (negative) result else -result
}
