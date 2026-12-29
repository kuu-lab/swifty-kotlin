// DIFF_EXPECT_STDERR_EMPTY
private fun caseSequencePlusOverSourceSequences() {
    val source = Sequence { listOf("a").iterator() }
    println((source + sequenceOf("b")).toList())
    println((source + "z").toList())
    println((source + listOf("z")).toList())
    println((source.map { it + "1" } + source).toList())
    println((sequenceOf("b").filter { true } + source).toList())
    println((source + generateSequence("g") { it + "g" }).take(3).toList())
}

fun main() {
    caseSequencePlusOverSourceSequences()
}
