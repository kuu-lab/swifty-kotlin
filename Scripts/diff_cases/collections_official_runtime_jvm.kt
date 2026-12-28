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

private class LoopConventionProbeSource(val size: Int)
private class LoopConventionProbeCursor(val size: Int, var position: Int = 0)
private operator fun LoopConventionProbeSource.iterator(): LoopConventionProbeCursor =
    LoopConventionProbeCursor(size)
private operator fun LoopConventionProbeCursor.hasNext(): Boolean =
    position < size
private operator fun LoopConventionProbeCursor.next(): Int {
    val result = position
    position += 1
    return result
}

private fun caseLoopConventionAndIndexedStores() {
    for (item in LoopConventionProbeSource(3)) println(item)
    for ((index, value) in intArrayOf(4, 7).withIndex()) println("$index:$value")
    for ((index, value) in listOf("a", "bc").withIndex()) println("$index:$value")
    for (value: Any in intArrayOf(128, 256)) println(value === value)
    for ((index, value) in "xy".withIndex()) println("$index:$value")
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

private val m20CollectionRows = mutableListOf<String>()
private fun observeCollectionOfficialM20(value: Any?) = observeCollectionOfficial(m20CollectionRows, value)

private fun caseM20PairsGroupingAssociationsAndZip() {
    observeCollectionOfficialM20(listOf(1, 2).zip(listOf("a", "b")).map { (a, b) -> "$a$b" });
    observeCollectionOfficialM20(listOf(1) zip listOf(2)); observeCollectionOfficialM20((sequenceOf(1) zip sequenceOf(2)).toList())
    val p = "a" to 1; observeCollectionOfficialM20(p); observeCollectionOfficialM20(p.first); observeCollectionOfficialM20(p.second); val (a, b) = p; observeCollectionOfficialM20("$a:$b")
    observeCollectionOfficialM20(p == Pair("a", 1)); observeCollectionOfficialM20(p.copy(second = 2)); observeCollectionOfficialM20(listOf(p).joinToString())
    val words = listOf("a", "bb", "c", "dd")
    observeCollectionOfficialM20(words.groupBy { it.length }); observeCollectionOfficialM20(words.groupBy({ it.length }) { it.uppercase() })
    observeCollectionOfficialM20(words.associate { it.length to it }); observeCollectionOfficialM20(words.associateBy { it.length })
    observeCollectionOfficialM20(words.associateBy({ it.length }) { it.uppercase() }); observeCollectionOfficialM20(words.associateWith { it.length })
    val (yes, no) = words.partition { it.length == 1 }; observeCollectionOfficialM20(yes); observeCollectionOfficialM20(no)
    observeCollectionOfficialM20(words.zip(listOf(1, 2))); observeCollectionOfficialM20(words.zip(arrayOf(1, 2)) { x, y -> "$x$y" })
    observeCollectionOfficialM20(words.zipWithNext()); observeCollectionOfficialM20(words.zipWithNext { x, y -> x + y })
    observeCollectionOfficialM20(listOf("a", "b", "a").associateWith { if (it == "a") null else 2 })
    observeCollectionOfficialM20(words.groupBy { if (it.length == 1) null else 2 })
    observeCollectionOfficialM20(listOf("b" to 1, "a" to 2, "b" to 3).toMap())
    observeCollectionOfficialM20(words.joinToString(separator = "/", prefix = "[", postfix = "]", limit = 2) { it.uppercase() })
    observeCollectionOfficialM20(emptyList<String>().joinToString()); observeCollectionOfficialM20(words.take(2)); observeCollectionOfficialM20(words.drop(2))
    observeCollectionOfficialM20(listOf(3, 1, 2, 1).distinct().sorted()); observeCollectionOfficialM20(words.sortedBy { it.length })
    observeCollectionOfficialM20(words.asSequence().zip(sequenceOf(1, 2)).toList())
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

private fun caseDownToProgressionUsesJvmFactory() {
    val actual = (10 downTo 1).toList()
    println(actual)
    check(actual.toString() == "[10, 9, 8, 7, 6, 5, 4, 3, 2, 1]")
}

private fun typedLongProgressionStep(value: LongProgression, stride: Long): LongProgression =
    value.step(step = stride)

private fun typedIntProgressionStep(value: IntProgression): IntProgression = value step 3
private fun typedCharProgressionStep(value: CharProgression): CharProgression = value.step(step = 2)

private fun caseSteppedRangeAndProgressionExpressions() {
    observeCollectionOfficial(officialCollectionAppendResults, (1..10 step 2).toList())
    observeCollectionOfficial(officialCollectionAppendResults, (1..10).step(3).toList())
    observeCollectionOfficial(officialCollectionAppendResults, (10 downTo 1).step(3).toList())
    observeCollectionOfficial(officialCollectionAppendResults, (1L..6L step 2L).toList())
    observeCollectionOfficial(officialCollectionAppendResults, typedLongProgressionStep(1L..10L, 4L).toList())
    observeCollectionOfficial(officialCollectionAppendResults, ('a'..'f' step 2).toList())
    observeCollectionOfficial(officialCollectionAppendResults, typedIntProgressionStep(10 downTo 2).toList())
    observeCollectionOfficial(officialCollectionAppendResults, typedCharProgressionStep('b'..'h').toList())
}

private fun reversedLongProgression(value: LongProgression): LongProgression = value.reversed()
private fun reversedCharProgression(value: CharProgression): CharProgression = value.reversed()

private fun caseReversedWideProgressions() {
    println(reversedLongProgression(1L..7L step 2L).toList())
    println(reversedLongProgression(Long.MAX_VALUE - 2L..Long.MAX_VALUE).toList())
    println(reversedLongProgression(3L..2L).toList())
    println(reversedCharProgression('a'..'h' step 3).toList())
    println(reversedCharProgression('b'..'a').toList())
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

private fun arraySizeAfterNonEmptyCheck(values: Array<out String>?): Int =
    if (!values.isNullOrEmpty()) values.size else -1

private fun caseArrayIsNullOrEmptyContract() {
    println(arraySizeAfterNonEmptyCheck(null))
    println(arraySizeAfterNonEmptyCheck(emptyArray<String>()))
    println(arraySizeAfterNonEmptyCheck(arrayOf("one", "two")))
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

private fun caseListSliceIterableIndices() {
    val values = mutableListOf("a", "b", "c")
    val indices: Iterable<Int> = listOf(2, 0, 2)
    val result = values.slice(indices = indices)
    values[2] = "changed"
    println(result)
    val empty: Iterable<Int> = emptyList()
    println(values.slice(indices = empty))
    println(values.slice(indices = 1..2))
    try {
        values.slice(indices = listOf(3))
    } catch (_: IndexOutOfBoundsException) {
        println("bounds")
    }
}

@OptIn(ExperimentalStdlibApi::class)
private fun earlyMapNullAwareJvmNull(values: Map<String, Int?>): Int {
    values.getOrElseIfNull("missing") { return 7 }
    return 8
}
@OptIn(ExperimentalStdlibApi::class)
private fun earlyMapNullAwareJvmMissing(values: Map<String, Int?>): Int {
    values.getOrElseIfMissing("missing") { return 9 }
    return 10
}

@OptIn(ExperimentalStdlibApi::class)
private fun caseMapNullAwareLookup24Jvm() {
    val original: MutableMap<String, Int?> = mutableMapOf("null" to null, "present" to 5)
    val read: Map<String, Int?> = original
    var count = 0
    println(read.getOrElseIfNull("null") { count++; 11 })
    println(read.getOrElseIfNull("present") { count++; 12 })
    println(read.getOrElseIfNull("missing") { count++; 13 })
    println(read.getOrElseIfMissing("null") { count++; 14 })
    println(read.getOrElseIfMissing("present") { count++; 15 })
    println(read.getOrElseIfMissing("missing") { count++; 16 })
    println(count)
    println(original)
    println(original.getOrPutIfMissing("null") { count++; 17 })
    println(original.getOrPutIfMissing("present") { count++; 18 })
    println(original.getOrPutIfMissing("missing") { count++; 19 })
    println(original.getOrPutIfNull("null") { count++; 20 })
    println(original.getOrPutIfNull("present") { count++; 21 })
    println(original.getOrPutIfNull("other") { count++; 22 })
    println(count)
    println(original)
    println(original.getOrPutIfMissing("explicit-null") { count++; null })
    println(original.containsKey("explicit-null"))
    println(original.getOrPutIfMissing("explicit-null") { count++; 23 })
    println(original.getOrPutIfNull("explicit-null") { count++; 24 })
    println(count)
    println(earlyMapNullAwareJvmNull(emptyMap()))
    println(earlyMapNullAwareJvmMissing(emptyMap()))
    val bound: (String, () -> Int?) -> Int? = read::getOrElseIfMissing
    println(bound("present") { count++; 25 })
    println(bound("last") { count++; 26 })
    println(count)
}

private fun caseM11MapEntryDestructuringIteration() {
    val m = mapOf("b" to 2, "a" to 1)
    for ((k, v) in m) print("$k$v ")
    println()
}

private fun caseKuu2832IterableWithIndexDestructuring() {
    for ((i, v) in listOf("a", "b").withIndex()) print("$i=$v ")
    println()
    val indexed = listOf("c", "d").withIndex()
    for ((i, v) in indexed) print("$i=$v ")
    println()
}

fun officialPredicateNonLocalReturnFromAny(): Int {
    listOf(1, 2, 3).any { if (it == 2) return 20; false }
    return -1
}

private fun caseIterablePredicatesMatchKotlinStdlib() {
    val values = listOf(1, 2, 3)
    val iterable: Iterable<Int> = values
    val collection: Collection<Int> = values
    val lazyIterable: Iterable<Int> = sequenceOf(1, 2, 3).asIterable()

    println(values.any { it > 2 })
    println(iterable.none { it > 5 })
    println(collection.all { it > 0 })
    println(lazyIterable.any { it == 2 })
    println(values.any { it > 5 })
    println(iterable.all { it < 3 })
    println(collection.none { it == 2 })
    println(emptyList<Int>().any { it > 0 })
    println(emptyList<Int>().all { it > 0 })
    println(emptyList<Int>().none { it > 0 })

    println(values.any())
    println(emptyList<Int>().any())
    println(values.none())
    println(emptyList<Int>().none())

    var anyCalls = 0
    println(values.any { anyCalls++; it == 2 })
    println(anyCalls)
    var allCalls = 0
    println(values.all { allCalls++; it < 2 })
    println(allCalls)
    var noneCalls = 0
    println(values.none { noneCalls++; it == 2 })
    println(noneCalls)
    println(officialPredicateNonLocalReturnFromAny())
}

private fun caseCollectionToByteArray() {
    val input = mutableListOf<Byte>(-128, 127)
    val collection: Collection<Byte> = input
    val snapshot = collection.toByteArray()
    input[0] = 0
    println(snapshot[0])
    println(snapshot[1])
    println(snapshot.size)
    val empty: Collection<Byte> = emptyList()
    println(empty.toByteArray().size)
}

fun main() {
    println("[loop_convention_and_indexed_stores]")
    caseLoopConventionAndIndexedStores()
    println("[collection_to_byte_array]")
    caseCollectionToByteArray()
    println("[iterable_predicates_match_kotlin_stdlib]")
    caseIterablePredicatesMatchKotlinStdlib()
    println("[map_null_aware_lookup_2_4]")
    caseMapNullAwareLookup24Jvm()
    println("[m11_map_entry_destructuring_iteration]")
    caseM11MapEntryDestructuringIteration()
    println("[kuu2832_iterable_with_index_destructuring]")
    caseKuu2832IterableWithIndexDestructuring()
    println("[list_slice_iterable_indices]")
    caseListSliceIterableIndices()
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
    println("[m20_pairs_grouping_associations_and_zip]")
    m20CollectionRows.clear()
    caseM20PairsGroupingAssociationsAndZip()
    check(m20CollectionRows == listOf(
        "[1a, 2b]", "[(1, 2)]", "[(1, 2)]", "(a, 1)", "a",
        "1", "a:1", "true", "(a, 2)", "(a, 1)",
        "{1=[a, c], 2=[bb, dd]}", "{1=[A, C], 2=[BB, DD]}", "{1=c, 2=dd}", "{1=c, 2=dd}", "{1=C, 2=DD}",
        "{a=1, bb=2, c=1, dd=2}", "[a, c]", "[bb, dd]", "[(a, 1), (bb, 2)]", "[a1, bb2]",
        "[(a, bb), (bb, c), (c, dd)]", "[abb, bbc, cdd]", "{a=null, b=2}", "{null=[a, c], 2=[bb, dd]}", "{b=3, a=2}",
        "[A/BB/...]", "", "[a, bb]", "[c, dd]", "[1, 2, 3]",
        "[a, c, bb, dd]", "[(a, 1), (bb, 2)]"
    ))
    println("[kuu2849CollectionTakeDropVariants]")
    caseKuu2849CollectionTakeDropVariants()
    println("[array_is_null_or_empty_contract]")
    caseArrayIsNullOrEmptyContract()
    println("[kuu4532ArrayWithIndex]")
    caseKuu4532ArrayWithIndex()
    println("[mapForLoopEvaluatesIterableOnce]")
    officialCollectionAppendResults.clear()
    caseMapForLoopEvaluatesIterableOnce()
    check(officialCollectionAppendResults == listOf(
        "22", "1", "22", "2"
    ))
    println("[downToProgressionUsesJvmFactory]")
    caseDownToProgressionUsesJvmFactory()
    println("[steppedRangeAndProgressionExpressions]")
    officialCollectionAppendResults.clear()
    caseSteppedRangeAndProgressionExpressions()
    check(officialCollectionAppendResults == listOf(
        "[1, 3, 5, 7, 9]", "[1, 4, 7, 10]", "[10, 7, 4, 1]", "[1, 3, 5]", "[1, 5, 9]", "[a, c, e]", "[10, 7, 4]", "[b, d, f, h]"
    ))
    println("[reversedWideProgressions]")
    caseReversedWideProgressions()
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

    println("[inherited_iterable_receiver]")
    caseInheritedIterableReceiver()

    println("[m20_arrays_text_and_boxed_values]")
    caseM20ArraysTextAndBoxedValues()
}

private fun caseM20ArraysTextAndBoxedValues() {
    println(arrayOf("a", "bb", "c").groupBy { it.length })
    println(intArrayOf(1, 2, 3).associate { it to it * 2 })
    println(charArrayOf('a', 'b').zip(listOf(1, 2)))
    println(uintArrayOf(0u, UInt.MAX_VALUE, 1u).groupBy { it > 0u })
    println(ubyteArrayOf(0u, 255u).associateWith { it.toInt() })
    println(ushortArrayOf(0u, 65535u).partition { it > 0u })
    val chars: CharSequence = StringBuilder("abcd")
    val parts = chars.partition { it < 'c' }; println(parts); println(parts.first.javaClass.name)
    val strings = "abcd".partition { it < 'c' }; println(strings); println(strings.first.javaClass.name)
    println("abca".groupBy { it }); println("abc".associate { it to it.code })
    println("abc".zip("XY")); println("abc".zip("XY") { a, b -> "$a$b" })
    println(intArrayOf(1, 2, 3).joinToString()); println(arrayOf("a", "b").joinToString { it.uppercase() })
    val array = uintArrayOf(1u, UInt.MAX_VALUE); val sequence = array.asSequence(); array[0] = 2u
    println(sequence.toList()); println(array.joinToString())
    println("a界".asSequence().map { it.code }.joinToString())
    println(arrayOf(1, 2).asSequence().toList()); println(charArrayOf('a', 'b').asSequence().toList())
    val elements = arrayOf(1, 2); val seq = sequenceOf(*elements, 3); elements[0] = 9; println(seq.toList())
}

private interface AncestorIterableProbe : Iterable<Int>
private class AncestorIterableValues(private val values: List<Int>) : AncestorIterableProbe {
    override fun iterator(): Iterator<Int> = values.iterator()
}
private fun <T : AncestorIterableProbe> printAncestorIterable(values: T) {
    var sum = 0
    values.forEach { println(it); sum += it }
    println(sum)
}
private fun caseInheritedIterableReceiver() {
    printAncestorIterable(AncestorIterableValues(listOf(2, 5)))
    printAncestorIterable(AncestorIterableValues(emptyList()))
}
