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

fun caseArrayFirstNotNullOf(): String {
    val found = arrayOf("x", "3").firstNotNullOf { it.toIntOrNull() }
    val missing = try {
        arrayOf<String?>("x", null).firstNotNullOf { it?.toIntOrNull() }.toString()
    } catch (e: NoSuchElementException) {
        e.message ?: "no message"
    }
    return "$found|$missing"
}

fun main() {
    println("[ulong_progression_for_each] ${case_codegen_ulong_progression_for_each()}")
    println("[bytearray_initializer_indices]")
    case_codegen_bytearray_initializer_indices()

    println("[array_mutation_range] ${caseArrayMutationAndRange()}")
    println("[unsigned_progression_generic_read] ${caseUnsignedProgressionAndGenericRead()}")
    println("[array_first_not_null_of] ${caseArrayFirstNotNullOf()}")
}
