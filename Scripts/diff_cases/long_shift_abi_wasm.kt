// DIFF_WASM

private fun printShifts(value: Long, count: Int) {
    println(value shl count)
    println(value ushr count)
}

fun main() {
    println("[long_shift_abi]")
    printShifts(-5L, 0)
    printShifts(-5L, 64)
    printShifts(-5L, 65)
    printShifts(1L, -1)
    printShifts(Long.MIN_VALUE, 1)
    printShifts(Long.MIN_VALUE, 63)
}
