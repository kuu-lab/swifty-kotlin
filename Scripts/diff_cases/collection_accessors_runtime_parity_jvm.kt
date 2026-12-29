// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve class output and both official/self-hosted JVM runtimes.
// DIFF_JVM_RUNTIME_PARITY: class

@file:OptIn(kotlin.ExperimentalUnsignedTypes::class)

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

private fun Map<Int, Int>.implicitMapSizeProbe(): Int = size
private fun Collection<Int>.implicitCollectionSizeProbe(): Int = size
private fun java.util.HashMap<Int, Int>.implicitHashMapSizeProbe(): Int = size
private fun java.util.ArrayList<Int>.implicitArrayListSizeProbe(): Int = size
private fun IntArray.implicitArraySizeProbe(): Int = size
private fun Map<Int, Int>.implicitShadowSizeProbe(size: Int): Int = size

private fun caseImplicitReceiverSizeRoutes() {
    val map: Map<Int, Int> = mapOf(1 to 10, 2 to 20)
    val collection: Collection<Int> = listOf(1, 2, 3)
    println(map.implicitMapSizeProbe())
    println(collection.implicitCollectionSizeProbe())
    val hashMap = java.util.HashMap<Int, Int>()
    hashMap.put(1, 10)
    println(hashMap.implicitHashMapSizeProbe())
    hashMap.put(2, 20)
    println(hashMap.implicitHashMapSizeProbe())
    val arrayList = java.util.ArrayList<Int>()
    arrayList.add(1)
    arrayList.add(2)
    println(arrayList.implicitArrayListSizeProbe())
    println(intArrayOf(1, 2, 3, 4).implicitArraySizeProbe())
    println(map.implicitShadowSizeProbe(99))
}

private fun caseArrayUtilitiesFacade() {
    println(arrayOf<String?>("x", null).contentToString())
    println((null as Array<String>?).contentToString())
    println(byteArrayOf(-1, 1).contentToString())
    println(shortArrayOf(-2, 2).contentToString())
    println(intArrayOf(-3, 3).contentToString())
    println(longArrayOf(-4L, 4L).contentToString())
    println(floatArrayOf(-0.0f, Float.NaN).contentToString())
    println(doubleArrayOf(-0.0, Double.NaN).contentToString())
    println(booleanArrayOf(true, false).contentToString())
    println(charArrayOf('a', 'z').contentToString())
    println((null as IntArray?).contentToString())
    val signed = intArrayOf(3, -1, 2)
    signed.sort()
    println(signed.contentToString())
    println(signed.binarySearch(2))
    println(signed.contentEquals(intArrayOf(-1, 2, 3)))
    println(ubyteArrayOf(255u, 1u).contentToString())
    println(ushortArrayOf(65535u, 2u).contentToString())
    println(uintArrayOf(UInt.MAX_VALUE, 1u).contentToString())
    println(ulongArrayOf(ULong.MAX_VALUE, 2uL).contentToString())
    val unsigned = uintArrayOf(UInt.MAX_VALUE, 1u, 2u)
    unsigned.sort()
    println(unsigned.contentToString())
    println(unsigned.binarySearch(2u))
    println(unsigned.contentEquals(uintArrayOf(1u, 2u, UInt.MAX_VALUE)))
}

fun main() {
    println("[implicit_receiver_size_routes]")
    caseImplicitReceiverSizeRoutes()
    println("[array_utilities_facade]")
    caseArrayUtilitiesFacade()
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
    println("[array_as_iterable_live_view]")
    caseArrayAsIterableLiveView()
    println("[iterable_single_and_element]")
    caseIterableSingleAndElement()
}
