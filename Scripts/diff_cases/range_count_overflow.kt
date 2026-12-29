fun report(label: String, block: () -> Int) {
    try {
        println("$label ${block()}")
    } catch (e: ArithmeticException) {
        println("$label ${e.message}")
    }
}

fun countInt(range: IntRange): Int = range.count()

fun main() {
    report("int-max") { (1..Int.MAX_VALUE).count() }
    report("int-over") { (0..Int.MAX_VALUE).count() }
    report("int-parameter") { countInt(0..Int.MAX_VALUE) }
    report("int-full") { (Int.MIN_VALUE..Int.MAX_VALUE).count() }
    report("int-step") { (Int.MIN_VALUE..Int.MAX_VALUE step 3).count() }
    report("int-step-over") { (Int.MIN_VALUE..Int.MAX_VALUE step 2).count() }
    report("int-down") { (Int.MAX_VALUE downTo 0).count() }
    report("int-empty") { (1..0).count() }
    report("long") { (0L..Int.MAX_VALUE.toLong()).count() }
    report("long-full") { (Long.MIN_VALUE..Long.MAX_VALUE).count() }
    report("long-down") { (10L downTo 1L step 3L).count() }
    report("uint") { (0u..UInt.MAX_VALUE).count() }
    report("uint-down") { (10u downTo 1u step 3).count() }
    report("uint-empty") { (1u..0u).count() }
    report("ulong") { (0uL..ULong.MAX_VALUE).count() }
    report("ulong-down") { (10uL downTo 1uL step 3L).count() }
    report("char") { ('a'..'z').count() }
}
