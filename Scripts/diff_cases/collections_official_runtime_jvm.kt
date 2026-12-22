// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the JVM official-runtime producer contract of runM11.
// DIFF_JVM_RUNTIME_PARITY: official-class

private fun <T> observeCollectionOfficial(results: MutableList<String>, value: T) {
    val text = value.toString()
    results.add(text)
    println(text)
}

private fun collectionFirstPresent(results: MutableList<String>, entries: Iterable<Pair<String, String?>>): Int {
    entries.forEachIndexed { index, (key, value) ->
        observeCollectionOfficial(results, "$index:$key")
        if (value == null) return@forEachIndexed
        return index
    }
    return -1
}

private fun caseIterableForEachIndexedPreservesOrderAndReturns() {
    val results = mutableListOf<String>()
    observeCollectionOfficial(results, collectionFirstPresent(results, emptyList()))
    observeCollectionOfficial(results, collectionFirstPresent(results, listOf("empty" to null, "hit" to "yes", "skipped" to "no")))
    check(results == listOf(
        "-1", "0:empty", "1:hit", "1"
    ))
}

private fun caseCollectionHigherOrderOperationsAndArrayInitializers() {
    val results = mutableListOf<String>()
    var total = 0
    val mapped = listOf(1, 2, 3).map { it * 2 }.filter { it > 2 }
    mapped.forEach { value -> if (value == 4) return@forEach; total += value }
    observeCollectionOfficial(results, total)
    observeCollectionOfficial(results, mapped.fold(10) { sum, value -> sum + value })
    val values = IntArray(3) { index -> index + 1 }
    observeCollectionOfficial(results, values.fold(0) { sum, value -> sum + value })
    val words = Array<String>(2) { index -> if (index == 0) "first" else "second" }
    words.forEach { observeCollectionOfficial(results, it) }
    val emit: (String) -> Unit = { observeCollectionOfficial(results, it) }
    words.forEach(emit)
    val action: () -> Unit = { observeCollectionOfficial(results, "unit") }
    action()
    val square: (Int) -> Int = { it * it }
    val squared = values.map(square)
    observeCollectionOfficial(results, squared[2])
    check(results == listOf(
        "6", "20", "6", "first",
        "second", "first", "second", "unit",
        "9"
    ))
}

fun String.implicitLength(): Int = length
fun List<Int>.shadowedSize(): Int { val size = 9; return size }

private fun caseImplicitJvmStringLengthAndLocalSize() {
    println("a😀".implicitLength())
    println(listOf(1).shadowedSize())
}

private fun caseMapIsNotEmptyMatchesKotlinc() {
    val results = mutableListOf<String>()
    val maps: List<Map<String, String?>> = listOf(emptyMap(), mapOf("key" to null))
    observeCollectionOfficial(results, maps.filter { it.isNotEmpty() }.size)
    val empty: Map<*, *> = maps[0]
    observeCollectionOfficial(results, empty.isNotEmpty())
    val populated = maps[1]
    observeCollectionOfficial(results, populated.isNotEmpty())
    val predicate: () -> Boolean = populated::isNotEmpty
    observeCollectionOfficial(results, predicate())
    check(results == listOf(
        "1", "false", "true", "true"
    ))
}

private fun caseCollectionIndexPropertiesUseKotlinGetters() {
    val results = mutableListOf<String>()
    val values = listOf("first", "second")
    val collection: Collection<String> = values
    observeCollectionOfficial(results, collection.indices)
    observeCollectionOfficial(results, values.lastIndex)
    for (i in values.indices) observeCollectionOfficial(results, values[i])
    observeCollectionOfficial(results, emptyList<String>().indices.isEmpty())
    check(results == listOf("0..1", "1", "first", "second", "true"))
}

private fun caseEmptyCollectionFactoriesUsePublicABI() {
    val results = mutableListOf<String>()
    observeCollectionOfficial(results, emptyList<Int>() === listOf<Int>())
    observeCollectionOfficial(results, emptySet<Int>() === setOf<Int>())
    observeCollectionOfficial(results, emptyMap<Int, Int>() === mapOf<Int, Int>())
    check(results == listOf("true", "true", "true"))
}

private fun caseKuu2849CollectionTakeDropVariants() {
    val results = mutableListOf<String>()
    val list = listOf(1, 2, 3)
    observeCollectionOfficial(results, list.takeLast(2))
    observeCollectionOfficial(results, list.takeWhile { it < 3 })
    observeCollectionOfficial(results, list.dropWhile { it < 2 })
    observeCollectionOfficial(results, list.dropLastWhile { it > 1 })

    val iterable: Iterable<Int> = sequenceOf(1, 2, 3).asIterable()
    observeCollectionOfficial(results, iterable.takeWhile { it < 3 })
    observeCollectionOfficial(results, iterable.dropWhile { it < 2 })
    check(results == listOf("[2, 3]", "[1, 2]", "[2, 3]", "[1]", "[1, 2]", "[2, 3]"))
}

private fun caseKuu4532ArrayWithIndex() {
    val results = mutableListOf<String>()
    for ((index, value) in intArrayOf(10, 20, 30).withIndex()) {
        observeCollectionOfficial(results, index + value)
    }
    val indexed = intArrayOf(1, 2).withIndex()
    for ((index, value) in indexed) observeCollectionOfficial(results, "$index:$value")
    val strings = arrayOf("a", "b")
    for ((index, value) in strings.withIndex()) observeCollectionOfficial(results, "$index=$value")
    check(results == listOf("10", "21", "32", "0:1", "1:2", "0=a", "1=b"))
}

private val officialCollectionAppendResults = mutableListOf<String>()

var calls = 0

fun values(): Map<Int, Int> {
    calls += 1
    return mapOf(4 to 5, 6 to 7)
}

private fun caseMapForLoopEvaluatesIterableOnce() {
    var sum = 0
    for ((key, value) in values()) sum += key + value
    observeCollectionOfficial(officialCollectionAppendResults, sum)
    observeCollectionOfficial(officialCollectionAppendResults, calls)

    var entrySum = 0
    for (entry in values()) entrySum += entry.key + entry.value
    observeCollectionOfficial(officialCollectionAppendResults, entrySum)
    observeCollectionOfficial(officialCollectionAppendResults, calls)
}

private fun caseSteppedRangeAndProgressionExpressions() {
    observeCollectionOfficial(officialCollectionAppendResults, (1..10 step 2).toList())
    observeCollectionOfficial(officialCollectionAppendResults, (1..10).step(3).toList())
    observeCollectionOfficial(officialCollectionAppendResults, (10 downTo 1).step(3).toList())
    observeCollectionOfficial(officialCollectionAppendResults, (1L..6L step 2L).toList())
    observeCollectionOfficial(officialCollectionAppendResults, ('a'..'f' step 2).toList())
}

private fun caseMaterializedLongAndCharRangeExpressions() {
    observeCollectionOfficial(officialCollectionAppendResults, ('a'..'e').toList())
    observeCollectionOfficial(officialCollectionAppendResults, (1L..5L).toList())
    val chars: CharRange = 'x'..'z'
    val longs: LongRange = 7L..9L
    observeCollectionOfficial(officialCollectionAppendResults, chars.toList())
    observeCollectionOfficial(officialCollectionAppendResults, longs.toList())
}

fun middle(items: List<String>): List<String> = items.slice(1..1)
fun head(items: List<Int>): List<Int> = items.slice(0 until 2)
private fun caseKuu4529ListSliceIntRange() {
    observeCollectionOfficial(officialCollectionAppendResults, middle(listOf("a", "b", "c")))
    observeCollectionOfficial(officialCollectionAppendResults, head(listOf(1, 2, 3, 4)))
    observeCollectionOfficial(officialCollectionAppendResults, listOf(1, 2, 3).slice(2..2))
}

private fun caseCollectionsAndIterationExecute() {
    val values = mutableListOf(2, 3, 4)
    values.add(5)
    values[0] = 10
    observeCollectionOfficial(officialCollectionAppendResults, values.size)
    observeCollectionOfficial(officialCollectionAppendResults, values.removeAt(1))
    var sum = 0
    for (value in values) { if (value == 4) continue; sum += value }
    observeCollectionOfficial(officialCollectionAppendResults, sum)
    val view: List<Int> = values
    observeCollectionOfficial(officialCollectionAppendResults, view[1])
    val names = setOf("a", "b", "a")
    observeCollectionOfficial(officialCollectionAppendResults, names.size)
    for (name in names) { observeCollectionOfficial(officialCollectionAppendResults, name) }
    val counts = mutableMapOf<String, Int>()
    counts["answer"] = 42
    observeCollectionOfficial(officialCollectionAppendResults, counts["answer"]!!)
    observeCollectionOfficial(officialCollectionAppendResults, counts["absent"])
    observeCollectionOfficial(officialCollectionAppendResults, counts.containsKey("answer"))
    for (key in counts.keys) { observeCollectionOfficial(officialCollectionAppendResults, key) }
    val initial = mapOf("a" to 1, "b" to 2)
    observeCollectionOfficial(officialCollectionAppendResults, initial["b"])
    observeCollectionOfficial(officialCollectionAppendResults, emptyList<String>().isEmpty())
}

private val freshGenericArraySortByCompilesAndRunsRows = mutableListOf<String>()
private fun <T> observeFreshGenericArraySortByCompilesAndRuns(value: T) {
    val text = value.toString()
    freshGenericArraySortByCompilesAndRunsRows.add(text)
    println(text)
}

private fun caseGenericArraySortByCompilesAndRuns() {
    val values: Array<out Int> = arrayOf(1, 2)
    values.sortBy { -it }
    observeFreshGenericArraySortByCompilesAndRuns(values.toList())
    observeFreshGenericArraySortByCompilesAndRuns(arrayOf(2, 1).sortedByDescending { it })
    observeFreshGenericArraySortByCompilesAndRuns(arrayOf("a", "bb", "c").sortedByDescending { if (it.length == 1) null else it.length })
}

fun main() {
    println("[iterableForEachIndexedPreservesOrderAndReturns]")
    caseIterableForEachIndexedPreservesOrderAndReturns()
    println("[collectionHigherOrderOperationsAndArrayInitializers]")
    caseCollectionHigherOrderOperationsAndArrayInitializers()
    println("[implicit_jvm_string_length_and_local_size]")
    caseImplicitJvmStringLengthAndLocalSize()
    println("[mapIsNotEmptyMatchesKotlinc]")
    caseMapIsNotEmptyMatchesKotlinc()
    println("[collectionIndexPropertiesUseKotlinGetters]")
    caseCollectionIndexPropertiesUseKotlinGetters()
    println("[emptyCollectionFactoriesUsePublicABI]")
    caseEmptyCollectionFactoriesUsePublicABI()
    println("[kuu2849CollectionTakeDropVariants]")
    caseKuu2849CollectionTakeDropVariants()
    println("[kuu4532ArrayWithIndex]")
    caseKuu4532ArrayWithIndex()
    println("[mapForLoopEvaluatesIterableOnce]")
    officialCollectionAppendResults.clear()
    caseMapForLoopEvaluatesIterableOnce()
    check(officialCollectionAppendResults == listOf(
        "22", "1", "22", "2"
    ))
    println("[steppedRangeAndProgressionExpressions]")
    officialCollectionAppendResults.clear()
    caseSteppedRangeAndProgressionExpressions()
    check(officialCollectionAppendResults == listOf(
        "[1, 3, 5, 7, 9]", "[1, 4, 7, 10]", "[10, 7, 4, 1]", "[1, 3, 5]", "[a, c, e]"
    ))
    println("[materializedLongAndCharRangeExpressions]")
    officialCollectionAppendResults.clear()
    caseMaterializedLongAndCharRangeExpressions()
    check(officialCollectionAppendResults == listOf(
        "[a, b, c, d, e]", "[1, 2, 3, 4, 5]", "[x, y, z]", "[7, 8, 9]"
    ))
    println("[kuu4529ListSliceIntRange]")
    officialCollectionAppendResults.clear()
    caseKuu4529ListSliceIntRange()
    check(officialCollectionAppendResults == listOf(
        "[b]", "[1, 2]", "[3]"
    ))
    println("[collectionsAndIterationExecute]")
    officialCollectionAppendResults.clear()
    caseCollectionsAndIterationExecute()
    check(officialCollectionAppendResults == listOf(
        "4", "3", "15", "4", "2", "a",
        "b", "42", "null", "true", "answer", "2",
        "true"
    ))
    println("[genericArraySortByCompilesAndRuns]")
    freshGenericArraySortByCompilesAndRunsRows.clear()
    caseGenericArraySortByCompilesAndRuns()
    check(freshGenericArraySortByCompilesAndRunsRows == listOf("[2, 1]", "[2, 1]", "[bb, a, c]"))
}
