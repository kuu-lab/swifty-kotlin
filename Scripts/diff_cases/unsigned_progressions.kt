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

fun main() {
    println("[uint_maximum_step_alignment] ${caseUIntMaximumStepAlignment()}")
    println("[ulong_maximum_step_wraparound] ${caseULongMaximumStepWraparound()}")
    println("[unsigned_empty_ranges] ${caseUnsignedEmptyRanges()}")
    println("[ulong_maximum_singleton] ${caseULongMaximumSingleton()}")
    println("[uint_descending_progression] ${caseUIntDescendingProgression()}")
}
