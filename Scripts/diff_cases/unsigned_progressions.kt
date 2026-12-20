// DIFF_WASM
fun caseUIntMaximumStepAlignment(): UInt {
    val progression = (UInt.MAX_VALUE - 3u)..UInt.MAX_VALUE step 2
    var last = 0u
    for (value in progression) last = value
    return last
}

fun caseULongMaximumStepWraparound(): ULong {
    val progression = (ULong.MAX_VALUE - 4UL)..ULong.MAX_VALUE step 2L
    var sum = 0UL
    for (value in progression) sum += value
    return sum
}

fun caseUnsignedEmptyRanges(): Boolean {
    for (value in UInt.MAX_VALUE..0u step 2) return false
    for (value in ULong.MAX_VALUE..0UL step 2L) return false
    return true
}

fun caseULongMaximumSingleton(): ULong {
    var last = 0UL
    for (value in ULong.MAX_VALUE..ULong.MAX_VALUE) last = value
    return last
}

fun caseUIntDescendingProgression(): UInt {
    var sum = 0u
    for (value in 3u downTo 0u step 3) sum += value
    return sum
}

private fun case_unsigned_division_high_bit() {
    val big: ULong = 17663719463477156090uL
    println(big / 2uL)
    println(big % 7uL)
    println(big % 1000uL)
}

private fun case_unsigned_division_max_value() {
    println(ULong.MAX_VALUE / 1uL)
    println(ULong.MAX_VALUE / ULong.MAX_VALUE)
    println(ULong.MAX_VALUE % ULong.MAX_VALUE)
    val big: ULong = 17663719463477156090uL
    println(ULong.MAX_VALUE / big)
}

private fun case_unsigned_division_member_call() {
    val big: ULong = 17663719463477156090uL
    println(big.div(2uL))
    println(big.rem(7uL))
    println(big.floorDiv(2uL))
    println(big.mod(7uL))
}

private fun case_unsigned_division_compound_assignment() {
    var big: ULong = 17663719463477156090uL
    big /= 2uL
    println(big)
    var big2: ULong = 17663719463477156090uL
    big2 %= 1000uL
    println(big2)
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun case_unsigned_division_array_compound_assignment() {
    val values = ulongArrayOf(17663719463477156090uL)
    values[0] /= 2uL
    println(values[0])
    values[0] = 17663719463477156090uL
    values[0] %= 1000uL
    println(values[0])
}

private fun case_unsigned_division_zero_divisor() {
    val big: ULong = 17663719463477156090uL
    val zero: ULong = 0uL
    try {
        println(big / zero)
    } catch (e: ArithmeticException) {
        println("ulong div: ArithmeticException")
    }
    try {
        println(big % zero)
    } catch (e: ArithmeticException) {
        println("ulong rem: ArithmeticException")
    }
}

private fun case_unsigned_division_uint() {
    val small: UInt = 17u
    val big: UInt = UInt.MAX_VALUE
    println(big / small)
    println(big % small)
}

private fun case_unsigned_division_uint_zero_divisor(zero: UInt) {
    val big = UInt.MAX_VALUE
    try {
        println(big / zero)
    } catch (e: ArithmeticException) {
        println("uint div: ArithmeticException")
    }
    try {
        println(big % zero)
    } catch (e: ArithmeticException) {
        println("uint rem: ArithmeticException")
    }
}

fun main() {
    println("[unsigned_division_high_bit]")
    case_unsigned_division_high_bit()
    println("[unsigned_division_max_value]")
    case_unsigned_division_max_value()
    println("[unsigned_division_member_call]")
    case_unsigned_division_member_call()
    println("[unsigned_division_compound_assignment]")
    case_unsigned_division_compound_assignment()
    println("[unsigned_division_array_compound_assignment]")
    case_unsigned_division_array_compound_assignment()
    println("[unsigned_division_zero_divisor]")
    case_unsigned_division_zero_divisor()
    println("[unsigned_division_uint]")
    case_unsigned_division_uint()
    println("[unsigned_division_uint_zero_divisor]")
    case_unsigned_division_uint_zero_divisor(0u)
    println("[uint_maximum_step_alignment] ${caseUIntMaximumStepAlignment()}")
    println("[ulong_maximum_step_wraparound] ${caseULongMaximumStepWraparound()}")
    println("[unsigned_empty_ranges] ${caseUnsignedEmptyRanges()}")
    println("[ulong_maximum_singleton] ${caseULongMaximumSingleton()}")
    println("[uint_descending_progression] ${caseUIntDescendingProgression()}")
}
