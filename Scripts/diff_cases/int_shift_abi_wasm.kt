// DIFF_WASM

private fun printShifts(value: Int, count: Int) {
    println(value shl count)
    println(value ushr count)
}

fun main() {
    println("[int_shift_abi]")
    printShifts(-5, 0)
    printShifts(-5, 32)
    printShifts(-5, 33)
    printShifts(1, -1)
    printShifts(Int.MIN_VALUE, 1)
    printShifts(Int.MIN_VALUE, 31)
}
