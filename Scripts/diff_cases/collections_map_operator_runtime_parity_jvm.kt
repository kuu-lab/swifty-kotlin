// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve JVM JAR execution with both runtime pairings.
// DIFF_JVM_RUNTIME_PARITY: jar

private fun <T> recordCollectionParity(results: MutableList<String>, value: T) {
    val rendered = value.toString()
    results.add(rendered)
    println(rendered)
}

// The entrySet loop must not replace a user-declared iterator() operator
// that Sema selected for the concrete map type.
operator fun java.util.LinkedHashMap<String, Int>.iterator(): Iterator<String> =
    listOf("x", "y", "z").iterator()

operator fun java.util.HashMap<String, Int>.iterator(): Iterator<Int> =
    listOf(10, 20).iterator()

private fun caseMapOperatorShadowing() {
    val results = mutableListOf<String>()
    val empty = linkedMapOf<String, Int>()
    for (item in empty) recordCollectionParity(results, item)
    for (item in linkedMapOf("a" to 1)) recordCollectionParity(results, item)
    var total = 0
    for (number in hashMapOf("k" to 1)) total += number
    recordCollectionParity(results, total)
    check(results == listOf(
        "x", "y", "z", "x",
        "y", "z", "30"
    ))
}

fun main() {
    println("[map_operator_shadowing]")
    caseMapOperatorShadowing()
}
