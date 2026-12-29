fun report(label: String, block: () -> Int) {
    try {
        println("$label ${block()}")
    } catch (e: ArithmeticException) {
        println("$label ${e.message}")
    }
}

fun countInt(range: IntRange): Int = range.count()

fun main() {
    report("int-over") { countInt(0..Int.MAX_VALUE) }
    report("int-step") { (Int.MIN_VALUE..Int.MAX_VALUE step 1000000).count() }
    report("int-down") { (10 downTo 0).count() }
    report("int-empty") { (1..0).count() }
    report("long") { (0L..Int.MAX_VALUE.toLong()).count() }
    report("long-small") { (-5L..5L).count() }
    report("long-down") { (10L downTo 1L step 3L).count() }
    report("uint") { (0u..Int.MAX_VALUE.toUInt()).count() }
    report("uint-down") { (10u downTo 1u step 3).count() }
    report("uint-empty") { (1u..0u).count() }
    report("ulong") { (0uL..Int.MAX_VALUE.toULong()).count() }
    report("ulong-down") { (10uL downTo 1uL step 3L).count() }
    report("char") { ('a'..'z').count() }
}
