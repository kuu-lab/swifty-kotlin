fun report(block: () -> Unit) {
    try {
        block()
        println("ok")
    } catch (e: Exception) {
        println("${e::class.simpleName}: ${e.message}")
    }
}

fun main() {
    report { intArrayOf(1, 2).sort(0, 5) }
    report { intArrayOf(1, 2).sort(2, 1) }
    report { intArrayOf(1, 2).sort(-1, 1) }
    report { longArrayOf(1L, 2L).sortDescending(0, 5) }
    report { intArrayOf(1, 2).binarySearch(1, 0, 5) }
    report { arrayOf(1, 2).sort(0, 5) }
    report { arrayOf(1, 2).sort(2, 1) }
    report { arrayOf(1, 2).sortWith(naturalOrder<Int>(), 0, 5) }
    report { arrayOf(1, 2).binarySearch(1, -1, 2) }
    report { uintArrayOf(1u, 2u).sort(0, 5) }
    report { uintArrayOf(1u, 2u).sort(2, 1) }
    report { uintArrayOf(1u, 2u).binarySearch(1u, -1, 2) }
    report { (1..3).first { false } }
    report { (1..3).last { false } }
    report { (1..3 step 2).first { false } }
    report { (1..3 step 2).last { false } }
    report { 5.coerceIn(3..1) }
    report { 5L.coerceIn(3L..1L) }
}
