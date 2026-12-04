// DIFF_JVM
fun printIntShifts(value: Int, amount: Int) {
    println(value shl amount)
    println(value shr amount)
    println(value ushr amount)
}

fun printLongShifts(value: Long, amount: Int) {
    println(value shl amount)
    println(value shr amount)
    println(value ushr amount)
}

fun main() {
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
