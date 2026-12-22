// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve class output and both official/self-hosted JVM runtimes.
// DIFF_JVM_RUNTIME_PARITY: class

private var collectionAccessorOutput = StringBuilder()

private fun <T> observeAccessorLine(value: T) {
    val text = value.toString()
    collectionAccessorOutput.append(text).append('\n')
    println(text)
}

private fun <T> observeAccessorFragment(value: T) {
    val text = value.toString()
    collectionAccessorOutput.append(text)
    print(text)
}

private fun checkAccessorOutput(vararg expected: String) {
    check(collectionAccessorOutput.toString() == expected.joinToString(separator = "\n", postfix = "\n"))
}

fun setAdder(source: Set<Int>): (Int) -> Set<Int> = source::plusElement
fun listRemover(source: List<Int>): (Int) -> List<Int> = source::minusElement
fun sequenceAdder(source: Sequence<Int>): (Int) -> Sequence<Int> = source::plusElement

inline fun <T> keep(value: T): List<T> = listOf(value)

private fun caseCollectionPlusAndMinusElements() {
    collectionAccessorOutput = StringBuilder()
    val values: Set<Int?> = setOf(1, null, 2, 3)
    observeAccessorLine(values.plusElement(8))
    observeAccessorLine(values.plusElement(1))
    observeAccessorLine(values.minusElement(null))
    observeAccessorLine(values.minusElement(9))
    val nested: Set<List<Int>> = setOf(listOf(1))
    observeAccessorLine(nested.plusElement(listOf(2, 3)))
    val list: List<Int> = listOf(1, 2, 1)
    observeAccessorLine(list.plusElement(4))
    observeAccessorLine(list.minusElement(1))
    val iterable: Iterable<String> = listOf("a", "b")
    observeAccessorLine(iterable.plusElement("c"))
    observeAccessorLine(iterable.minusElement("a"))
    val collection: Collection<Int> = listOf(5)
    observeAccessorLine(collection.plusElement(6))
    val lists: List<List<Int>> = listOf(listOf(1))
    observeAccessorLine(lists.plusElement(listOf(2)))
    observeAccessorLine(sequenceOf(1, 2).plusElement(3).toList())
    observeAccessorLine(arrayOf("x").plusElement("y").toList())
    observeAccessorLine(setAdder(setOf(1))(2))
    observeAccessorLine(listRemover(listOf(1, 2))(1))
    observeAccessorLine(sequenceAdder(sequenceOf(7))(8).toList())
    val callbacks = emptyList<() -> Int>().plusElement({ 42 })
    observeAccessorLine(callbacks[0]())
    val labels = emptySet<() -> String>().plusElement { "set" }
    observeAccessorLine(labels.first()())
    observeAccessorLine(keep { 7 }[0]())
    checkAccessorOutput(
        "[1, null, 2, 3, 8]", "[1, null, 2, 3]", "[1, 2, 3]", "[1, null, 2, 3]",
        "[[1], [2, 3]]", "[1, 2, 1, 4]", "[2, 1]", "[a, b, c]",
        "[b]", "[5, 6]", "[[1], [2]]", "[1, 2, 3]",
        "[x, y]", "[1, 2]", "[2]", "[7, 8]",
        "42", "set", "7"
    )
}

fun sequenceNormalizer(source: Sequence<Int>?): () -> Sequence<Int> = source::orEmpty
fun setNormalizer(source: Set<Int>?): () -> Set<Int> = source::orEmpty
fun collectionNormalizer(source: Collection<Int>?): () -> Collection<Int> = source::orEmpty
fun mapNormalizer(source: Map<String, Int>?): () -> Map<String, Int> = source::orEmpty
fun arrayNormalizer(source: Array<String>?): () -> Array<out String> = source::orEmpty

private fun caseNullableCollectionOrEmpty() {
    collectionAccessorOutput = StringBuilder()
    observeAccessorLine((null as Set<Int?>?).orEmpty())
    val set: Set<String>? = setOf("a", "b")
    observeAccessorLine(set.orEmpty())
    val mutableSet: MutableSet<Int>? = null
    val fromMutable: Set<Int> = mutableSet.orEmpty()
    observeAccessorLine(fromMutable.size)
    val collection: Collection<Int>? = listOf(7)
    observeAccessorLine(collection.orEmpty())
    val absentCollection: Collection<Int>? = null
    observeAccessorLine(absentCollection.orEmpty().isEmpty())
    val list: List<Int>? = listOf(4, 5)
    observeAccessorLine(list.orEmpty()[1])
    val absentList: List<Int>? = null
    val emptyList: List<Int> = absentList.orEmpty()
    observeAccessorLine(emptyList)
    val map: Map<String, Int>? = mapOf("k" to 1)
    observeAccessorLine(map.orEmpty())
    val absentMap: Map<String, Int>? = null
    observeAccessorLine(absentMap.orEmpty())
    val sequence: Sequence<Int>? = sequenceOf(1, 2)
    observeAccessorLine(sequence.orEmpty().toList())
    val absentSequence: Sequence<Int>? = null
    observeAccessorLine(absentSequence.orEmpty().toList())
    val array: Array<String>? = arrayOf("x", "y")
    observeAccessorLine(array.orEmpty().size)
    val absentArray: Array<String>? = null
    observeAccessorLine(absentArray.orEmpty().size)
    val text: String? = null
    observeAccessorLine(text.orEmpty().length)
    observeAccessorLine(sequenceNormalizer(null)().toList())
    observeAccessorLine(sequenceNormalizer(sequenceOf(3, 4))().toList())
    observeAccessorLine(setNormalizer(null)())
    observeAccessorLine(collectionNormalizer(listOf(8))())
    observeAccessorLine(mapNormalizer(null)())
    observeAccessorLine(arrayNormalizer(null)().size)
    checkAccessorOutput(
        "[]", "[a, b]", "0", "[7]",
        "true", "5", "[]", "{k=1}",
        "{}", "[1, 2]", "[]", "2",
        "0", "0", "[]", "[3, 4]",
        "[]", "[8]", "{}", "0"
    )
}

enum class ArrayFindChannel { BLOG, VIDEO, PODCAST }
private fun caseEnumArrayFind() {
    collectionAccessorOutput = StringBuilder()
    var calls = 0
    observeAccessorLine(ArrayFindChannel.values().find { calls += 1; it == ArrayFindChannel.VIDEO })
    observeAccessorLine(calls)
    observeAccessorLine(ArrayFindChannel.values().find { false })
    observeAccessorLine(emptyArray<ArrayFindChannel>().find { error("Called on an empty array") })
    observeAccessorLine(arrayOf<String?>(null, "next").find { it != null })
    checkAccessorOutput("VIDEO", "2", "null", "null", "next")
}

interface ReifiedFilterMarker
class ReifiedFilterEntry(val name: String) : ReifiedFilterMarker
inline fun <reified T> selectedReifiedType(values: Iterable<*>): List<T> = values.filterIsInstance<T>()
private fun caseReifiedIterableFilter() {
    collectionAccessorOutput = StringBuilder()
    val values: List<Any?> = listOf(ReifiedFilterEntry("first"), "keep", null, ReifiedFilterEntry("second"), 4)
    observeAccessorLine(values.filterIsInstance<ReifiedFilterEntry>().map { it.name }.joinToString())
    observeAccessorLine(selectedReifiedType<String?>(values).joinToString())
    observeAccessorLine(selectedReifiedType<Int>(values).joinToString())
    checkAccessorOutput("first, second", "keep, null", "4")
}

private fun caseArrayRequireNoNulls() {
    collectionAccessorOutput = StringBuilder()
    val nullable: Array<Int?> = arrayOf(1, 2)
    val nonNull: Array<Int> = nullable.requireNoNulls()
    observeAccessorLine(nonNull.contentToString())

    try {
        arrayOf<Int?>(1, null).requireNoNulls()
        observeAccessorLine("unexpected")
    } catch (e: IllegalArgumentException) {
        observeAccessorLine("null rejected")
    }
    checkAccessorOutput(
        "[1, 2]", "null rejected"
    )
}

fun nonLocalReturnFromLastPredicate(): Int {
    listOf(0, 2).last { value ->
        if (value == 2) return 42
        false
    }
    return -1
}

fun expectNoMatch(values: List<Int>) {
    try {
        values.last { it > 10 }
        observeAccessorLine("unexpected")
    } catch (e: NoSuchElementException) {
        observeAccessorLine(e.message)
    }
}

private fun caseIterableLastPredicate() {
    collectionAccessorOutput = StringBuilder()
    observeAccessorLine(listOf(1, 2, 2, 3, 1).last { it > 1 })
    observeAccessorLine(listOf(0, 2).last { 10 / it > 1 })
    val iterable: Iterable<Int> = listOf(0, 2)
    try {
        iterable.last { 10 / it > 1 }
        observeAccessorLine("unexpected")
    } catch (e: ArithmeticException) {
        observeAccessorLine("Iterable forward")
    }
    observeAccessorLine(nonLocalReturnFromLastPredicate())
    try {
        observeAccessorLine(listOf(1, 2, 2, 3, 1).last { it > 10 })
    } catch (e: NoSuchElementException) {
        observeAccessorLine(e.message)
    }
    expectNoMatch(emptyList())
    expectNoMatch(listOf(1))
    checkAccessorOutput(
        "3", "2", "Iterable forward", "42",
        "List contains no element matching the predicate.", "List contains no element matching the predicate.", "List contains no element matching the predicate."
    )
}

fun source(): Iterable<Int> { observeAccessorFragment("R"); return listOf(1, 2, 3) }
fun predicate(): (Int) -> Boolean { observeAccessorFragment("P"); return { observeAccessorFragment(it); it == 2 } }
fun leaveInline(): Int {
    listOf(1, 2).first { if (it == 2) return 9; false }
    return -1
}
fun positive(value: Int): Boolean = value > 0
private fun caseIterableFirstPredicate() {
    collectionAccessorOutput = StringBuilder()
    observeAccessorLine(source().first(predicate()))
    observeAccessorLine(listOf<String?>("a", null, "c").first { it == null })
    observeAccessorLine(listOf(-1, 2, 3).first(::positive))
    observeAccessorLine(leaveInline())
    var calls = 0
    try { listOf(1, 2).first { calls++; false } }
    catch (failure: NoSuchElementException) { observeAccessorLine(failure.message) }
    observeAccessorLine(calls)
    try { emptyList<Int>().first { calls++; true } }
    catch (failure: NoSuchElementException) { observeAccessorLine(failure.message) }
    observeAccessorLine(calls)
    try { listOf(1, 2, 3).first { observeAccessorFragment(it); throw IllegalStateException("predicate") } }
    catch (failure: IllegalStateException) { observeAccessorLine(failure.message) }
    checkAccessorOutput(
        "RP122", "null", "2", "9",
        "Collection contains no element matching the predicate.", "2", "Collection contains no element matching the predicate.", "2",
        "1predicate"
    )
}

private fun exitFromSingle(values: List<Int>): String {
    values.single { if (it == 20) return "exit-single"; false }
    return "no-exit"
}

private fun exitFromSingleOrNull(values: List<Int>): String {
    values.singleOrNull { if (it == 20) return "exit-single-or-null"; false }
    return "no-exit"
}

private fun caseIterableSingleAndElement() {
    collectionAccessorOutput = StringBuilder()
    val values = listOf(10, 20, 30)
    val iterable: Iterable<Int> = values
    val set: Iterable<Int> = setOf(4, 5, 6)

    observeAccessorLine(values.elementAt(1))
    observeAccessorLine(iterable.elementAt(2))
    observeAccessorLine(set.elementAt(1))
    observeAccessorLine(values.elementAtOrNull(3) ?: -1)
    observeAccessorLine(set.elementAtOrNull(-1) ?: -1)
    observeAccessorLine(values.elementAtOrElse(1) { it * 100 })
    observeAccessorLine(set.elementAtOrElse(8) { it * 100 })
    observeAccessorLine(set.elementAtOrElse(-2) { it * 100 })
    try {
        values.elementAt(-1)
    } catch (e: IndexOutOfBoundsException) {
        observeAccessorLine("list-index-error")
    }
    try {
        set.elementAt(8)
    } catch (e: IndexOutOfBoundsException) {
        observeAccessorLine("iterable-index-error")
    }

    val oneList = listOf(7)
    val oneIterable: Iterable<Int> = setOf(9)
    observeAccessorLine(oneList.single())
    observeAccessorLine(oneIterable.single())
    observeAccessorLine(oneList.singleOrNull())
    observeAccessorLine(oneIterable.singleOrNull())
    observeAccessorLine(values.single { it == 20 })
    observeAccessorLine(set.single { it == 5 })
    observeAccessorLine(values.singleOrNull { it == 20 })
    observeAccessorLine(set.singleOrNull { it == 5 })
    observeAccessorLine(values.singleOrNull { it > 0 })
    observeAccessorLine(set.singleOrNull { it > 0 })
    observeAccessorLine(emptyList<Int>().singleOrNull())
    observeAccessorLine(emptySet<Int>().singleOrNull())
    try {
        emptyList<Int>().single()
    } catch (e: NoSuchElementException) {
        observeAccessorLine("empty-single-error")
    }
    try {
        set.single()
    } catch (e: IllegalArgumentException) {
        observeAccessorLine("multiple-single-error")
    }
    try {
        values.single { it < 0 }
    } catch (e: NoSuchElementException) {
        observeAccessorLine("no-match-single-error")
    }
    try {
        set.single { it > 0 }
    } catch (e: IllegalArgumentException) {
        observeAccessorLine("multiple-match-single-error")
    }

    val nullable: Iterable<Int?> = listOf<Int?>(null)
    observeAccessorLine(nullable.singleOrNull() == null)
    observeAccessorLine(nullable.singleOrNull { it == null } == null)
    observeAccessorLine(listOf<Int?>(null, 1).single { it == null } == null)
    observeAccessorLine(exitFromSingle(values))
    observeAccessorLine(exitFromSingleOrNull(values))
    checkAccessorOutput(
        "20", "30", "5", "-1",
        "-1", "20", "800", "-200",
        "list-index-error", "iterable-index-error", "7", "9",
        "7", "9", "20", "5",
        "20", "5", "null", "null",
        "null", "null", "empty-single-error", "multiple-single-error",
        "no-match-single-error", "multiple-match-single-error", "true", "true",
        "true", "exit-single", "exit-single-or-null"
    )
}

private fun caseArrayAsIterableLiveView() {
    collectionAccessorOutput = StringBuilder()
    val array = arrayOf<String?>("first", null)
    val iterable = array.asIterable()
    observeAccessorLine(iterable is List<*>)
    observeAccessorLine(iterable.joinToString(","))
    val iterator = iterable.iterator()
    array[0] = "updated"
    observeAccessorLine(iterator.next())
    observeAccessorLine(iterable.joinToString(","))
    observeAccessorLine(emptyArray<String>().asIterable().iterator().hasNext())
    checkAccessorOutput(
        "false", "first,null", "updated", "updated,null", "false"
    )
}

private fun casePrecompiledSnapshotCollection() {
    val values = listOf(4, 9)
    println(values.getOrNull(-1))
    println(values.getOrNull(1))
    println(values.getOrNull(2))
    val nullable: Iterable<String?> = listOf("task", null)
    println(null in nullable)
    println("absent" in nullable)
    val ids = values.toIntArray()
    println((ids + 16).joinToString())
    println((ids + intArrayOf(16, 25)).joinToString())
    println(ids.joinToString())
}

private fun casePrecompiledPrimitiveCollectionConversion() {
    println(listOf<Float>(1.5f, -0.0f, Float.NaN).toFloatArray().contentToString())
    println(listOf<Byte>(-128, 127).toByteArray().contentToString())
    println(listOf(1L, Long.MAX_VALUE).toLongArray().contentToString())
    println(emptyList<Float>().toFloatArray().size)
}

fun main() {
    println("[PrecompiledSnapshotCollection]")
    casePrecompiledSnapshotCollection()
    println("[PrecompiledPrimitiveCollectionConversion]")
    casePrecompiledPrimitiveCollectionConversion()
    println("[collection_plus_and_minus_element]")
    caseCollectionPlusAndMinusElements()
    println("[nullable_collection_or_empty]")
    caseNullableCollectionOrEmpty()
    println("[enum_array_find]")
    caseEnumArrayFind()
    println("[reified_iterable_filter]")
    caseReifiedIterableFilter()
    println("[array_require_no_nulls]")
    caseArrayRequireNoNulls()
    println("[iterable_last_predicate]")
    caseIterableLastPredicate()
    println("[iterable_first_predicate]")
    caseIterableFirstPredicate()
    println("[array_as_iterable_live_view]")
    caseArrayAsIterableLiveView()
    println("[iterable_single_and_element]")
    caseIterableSingleAndElement()
}
