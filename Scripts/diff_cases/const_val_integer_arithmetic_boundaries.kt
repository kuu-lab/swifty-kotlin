// DIFF_JVM
const val INT_SUM = Int.MAX_VALUE + 1
const val INT_PRODUCT = Int.MAX_VALUE * 2
const val INT_MIN_QUOTIENT = Int.MIN_VALUE / -1
const val INT_MIN_REMAINDER = Int.MIN_VALUE % -1
const val INT_LEFT = 1 shl -1
const val INT_RIGHT = Int.MIN_VALUE shr 33
const val INT_LOGICAL_RIGHT = -1 ushr 33

const val LONG_SUM = 1 + Long.MAX_VALUE
const val LONG_DIFFERENCE = Long.MIN_VALUE - 1
const val LONG_PRODUCT = Long.MAX_VALUE * 2L
const val LONG_MIN_QUOTIENT = Long.MIN_VALUE.div(-1)
const val LONG_MIN_REMAINDER = Long.MIN_VALUE.rem(-1)
const val LONG_QUOTIENT = -7L / 3
const val LONG_REMAINDER = -7 % 3L
const val LONG_LEFT = 1L shl -1
const val LONG_RIGHT = Long.MIN_VALUE shr 65
const val LONG_LOGICAL_RIGHT = -1L ushr 65

fun main() {
    println(INT_SUM)
    println(INT_PRODUCT)
    println(INT_MIN_QUOTIENT)
    println(INT_MIN_REMAINDER)
    println(INT_LEFT)
    println(INT_RIGHT)
    println(INT_LOGICAL_RIGHT)
    println(LONG_SUM)
    println(LONG_DIFFERENCE)
    println(LONG_PRODUCT)
    println(LONG_MIN_QUOTIENT)
    println(LONG_MIN_REMAINDER)
    println(LONG_QUOTIENT)
    println(LONG_REMAINDER)
    println(LONG_LEFT)
    println(LONG_RIGHT)
    println(LONG_LOGICAL_RIGHT)
}
