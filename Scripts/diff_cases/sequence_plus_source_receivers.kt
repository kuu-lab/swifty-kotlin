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

private fun caseSequencePlusElementIteration() {
    var opened = 0
    val source = object : Sequence<Int?> {
        override fun iterator(): Iterator<Int?> {
            opened++
            return sequenceOf<Int?>(1, null).iterator()
        }
    }
    val appended = source + 3
    val cursor = appended.iterator()
    println(opened)
    println(cursor.next())
    println(cursor.hasNext())
    println(cursor.hasNext())
    println(cursor.next())
    println(cursor.next())
    println(cursor.hasNext())
    try {
        cursor.next()
    } catch (e: NoSuchElementException) {
        println("exhausted")
    }
    println(appended.toList())
    println(opened)
    println((source + null).toList())
}

fun main() {
    caseSequencePlusOverSourceSequences()
    caseSequencePlusElementIteration()
}
