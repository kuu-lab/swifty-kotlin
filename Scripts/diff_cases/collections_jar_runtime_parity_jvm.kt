// DIFF_JVM
// DIFF_SKIP_NATIVE: These suites preserve the original JVM jar emit mode.
// DIFF_JVM_RUNTIME_PARITY: jar

class FirstLetterGrouping(val values: List<String>) : Grouping<String, String> {
    override fun sourceIterator(): Iterator<String> = values.iterator()
    override fun keyOf(element: String): String = element.substring(0, 1)
}

private fun caseGroupingEachCountTo() {
    val grouping = FirstLetterGrouping(listOf("apple", "banana", "avocado"))
    val destination = mutableMapOf("a" to 10)
    val result = grouping.eachCountTo(destination)
    check(result.toString() == "{a=12, b=1}")
    check(destination.toString() == "{a=12, b=1}")
    check(result === destination)
    println(result)
    println(destination)
    println(result === destination)
}

private fun caseCollectionToBooleanArray() {
    val emptySize = emptyList<Boolean>().toBooleanArray().size
    check(emptySize == 0)
    println(emptySize)
    val flags = mutableListOf(true, false, true)
    val array = flags.toBooleanArray()
    flags[0] = false
    check(array[0] && !array[1] && array[2])
    println(array[0])
    println(array[1])
    println(array[2])
}

private fun caseIterableToHashSet() {
    val empty = emptyList<String>().toHashSet().isEmpty()
    check(empty)
    println(empty)
    val values = mutableListOf("first", null, "first")
    val set: HashSet<String?> = values.toHashSet()
    values.add("later")
    val containsNull = set.contains(null)
    val containsLater = set.contains("later")
    val addedFirst = set.add("first")
    val addedSecond = set.add("second")
    check(containsNull && !containsLater && !addedFirst && addedSecond)
    check(set.size == 3)
    println(containsNull)
    println(containsLater)
    println(addedFirst)
    println(addedSecond)
    println(set.size)
}

fun main() {
    println("[grouping_each_count_to]")
    caseGroupingEachCountTo()
    println("[collection_to_boolean_array]")
    caseCollectionToBooleanArray()
    println("[iterable_to_hash_set]")
    caseIterableToHashSet()
}
