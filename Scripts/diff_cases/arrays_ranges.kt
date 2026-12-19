fun caseArrayMutationAndRange(): String {
    val values = IntArray(5) { it + 1 }
    for (index in 1..3) {
        values[index] *= index
    }
    return values[3].toString()
}

fun caseUnsignedProgressionAndGenericRead(): String {
    val values: Array<out Number> = arrayOf<Number>(1, 2L, 3.5)
    val progression = (1u..7u step 2)
    return values[(progression.last().toInt() % values.size)].toString()
}

// Preserves source regression ulong_progression_for_each.kt.
fun case_codegen_ulong_progression_for_each(): Int {
    var s = 0
    (5UL downTo 1UL).forEach { s = s * 10 + it.toInt() }
    return s
}

private fun case_codegen_bytearray_initializer_indices() {
    val a = ByteArray(3) { it.toByte() }
    println(a.joinToString())
}

private fun caseEdgeLongRangeFirstLastOrNull() {
    println((1L..5L).firstOrNull())
    println((1L..5L).lastOrNull())
    println((10L..1L).firstOrNull())
    println((10L..1L).lastOrNull())
}

private fun caseEdgeProgressionConstructorsPureKotlin() {
    // Int until & rangeUntil
    val r1 = 1 until 5
    println("${r1.first}..${r1.last}")
    val r1u = 1..<5
    println("${r1u.first}..${r1u.last}")
    val r1Empty = 1 until Int.MIN_VALUE
    println(r1Empty.isEmpty())

    // Long until
    val r2 = 1L until 5L
    println("${r2.first}..${r2.last}")
    val r2Empty = 1L until Long.MIN_VALUE
    println(r2Empty.isEmpty())

    // Char until
    val r3 = 'a' until 'e'
    println("${r3.first}..${r3.last}")

    // Unsigned ranges & until
    val r4 = 1u..5u
    println("${r4.first}..${r4.last}")
    val r4u = 1u until 5u
    println("${r4u.first}..${r4u.last}")
    val r5 = 1uL..5uL
    println("${r5.first}..${r5.last}")
    val r5u = 1uL until 5uL
    println("${r5u.first}..${r5u.last}")

    // Step
    val s1 = (1..9) step 2
    println(s1.toList().joinToString(","))

    val s2 = (1L..10L) step 3L
    println(s2.toList().joinToString(","))

    val s3 = ('a'..'g') step 2
    println(s3.toList().joinToString(","))

    val s4 = (9 downTo 1) step 2
    println(s4.toList().joinToString(","))

    try {
        (1..5) step 0
        println("no exception")
    } catch (e: IllegalArgumentException) {
        println("IllegalArgumentException: ${e.message}")
    }
}

fun main() {
    println("[edge_long_range_first_last_or_null]")
    caseEdgeLongRangeFirstLastOrNull()
    println("[edge_progression_constructors_pure_kotlin]")
    caseEdgeProgressionConstructorsPureKotlin()

    println("[ulong_progression_for_each] ${case_codegen_ulong_progression_for_each()}")
    println("[bytearray_initializer_indices]")
    case_codegen_bytearray_initializer_indices()

    println("[array_mutation_range] ${caseArrayMutationAndRange()}")
    println("[unsigned_progression_generic_read] ${caseUnsignedProgressionAndGenericRead()}")
}
