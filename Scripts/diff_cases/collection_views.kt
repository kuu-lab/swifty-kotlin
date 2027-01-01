private fun case_mutable_list_reversed_live_view() {
    val values = mutableListOf(10, 20, 30)
    val view = values.asReversed()
    values[0] = 99
    println(view)
    values.add(40)
    println(view)
    values.removeAt(1)
    println(view)
}

private fun case_list_as_reversed() {
    println(listOf(1, 2, 3).asReversed())
    println(listOf("a", "b", "c").asReversed())
    println(emptyList<Int>().asReversed())
}

private fun caseCodegenCollectionCopiesProduceIndependentMutableAndSetViews() {
    val sourceList = listOf(1, 2, 2)
    val copiedList = sourceList.toMutableList()
    copiedList.add(3)
    println(sourceList)
    println(copiedList)

    val copiedSet = sourceList.toSet()
    println(copiedSet)
    println(copiedSet.contains(2))

    val sourceMap = mapOf("a" to 1)
    val copiedMap = sourceMap.toMutableMap()
    copiedMap["b"] = 2
    println(sourceMap)
    println(copiedMap)
}

private fun case_list_reversed_asreversed() {
    // Comprehensive tests for asReversed() vs reversed() behavior differences

    // Basic behavior comparison
    println("=== Basic Behavior Comparison ===")

    // Basic reversed() returns a new list
    val list = listOf(1, 2, 3, 4, 5)
    val rev = list.reversed()
    println("original: $list")
    println("reversed(): $rev")
    println("same reference: ${list === rev}")

    // Basic asReversed() returns a reversed view
    val asRev = list.asReversed()
    println("asReversed(): $asRev")
    println("same reference: ${list === asRev}")

    // Mutable list - independent copy vs view
    println("\n=== Mutable List - Copy vs View ===")

    // reversed() on mutable list returns independent copy
    val mutable = mutableListOf(10, 20, 30)
    val mutableRev = mutable.reversed()
    println("before change - mutable: $mutable, reversed(): $mutableRev")
    mutable[0] = 99
    println("after change - mutable: $mutable, reversed(): $mutableRev")

    // asReversed() on mutable list reflects changes
    val mutable2 = mutableListOf(10, 20, 30)
    val view = mutable2.asReversed()
    println("before change - mutable2: $mutable2, asReversed(): $view")
    mutable2[0] = 99
    println("after index change - mutable2: $mutable2, asReversed(): $view")
    mutable2.add(40)
    println("after add - mutable2: $mutable2, asReversed(): $view")
    mutable2.removeAt(1)
    println("after remove - mutable2: $mutable2, asReversed(): $view")

    // Edge cases
    println("\n=== Edge Cases ===")

    // Single element
    val single = listOf(42)
    println("single.reversed(): ${single.reversed()}")
    println("single.asReversed(): ${single.asReversed()}")

    // Empty list
    val empty = emptyList<Int>()
    println("empty.reversed(): ${empty.reversed()}")
    println("empty.asReversed(): ${empty.asReversed()}")

    // String list
    val stringList = listOf("a", "b", "c")
    println("stringList.reversed(): ${stringList.reversed()}")
    println("stringList.asReversed(): ${stringList.asReversed()}")

    // Double reversed
    val doubleRev = listOf(1, 2, 3).reversed().reversed()
    val doubleAsRev = listOf(1, 2, 3).asReversed().asReversed()
    println("double reversed(): $doubleRev")
    println("double asReversed(): $doubleAsRev")

    // Operations on reversed collections
    println("\n=== Operations on Reversed Collections ===")

    // Size and indexing on reversed view
    val view2 = listOf(5, 10, 15).asReversed()
    println("view2.size: ${view2.size}")
    println("view2[0]: ${view2[0]}")
    println("view2[2]: ${view2[2]}")

    // Map operations
    val revMap = listOf(1, 2, 3).reversed().map { it * 2 }
    val asRevMap = listOf(1, 2, 3).asReversed().map { it * 2 }
    println("reversed().map(): $revMap")
    println("asReversed().map(): $asRevMap")

    // Filter operations
    val revFilter = listOf(1, 2, 3, 4, 5).reversed().filter { it > 3 }
    val asRevFilter = listOf(1, 2, 3, 4, 5).asReversed().filter { it > 3 }
    println("reversed().filter(): $revFilter")
    println("asReversed().filter(): $asRevFilter")

    // Performance characteristics test
    println("\n=== Performance Characteristics ===")

    // Multiple calls to reversed() create new lists
    val original = listOf(1, 2, 3, 4, 5)
    val rev1 = original.reversed()
    val rev2 = original.reversed()
    println("rev1 === rev2: ${rev1 === rev2}")
    println("rev1 == rev2: ${rev1 == rev2}")

    // Multiple calls to asReversed() return same view
    val asRev1 = original.asReversed()
    val asRev2 = original.asReversed()
    println("asRev1 === asRev2: ${asRev1 === asRev2}")
    println("asRev1 == asRev2: ${asRev1 == asRev2}")

    // Type preservation
    println("\n=== Type Preservation ===")

    // String operations
    val stringRev = "hello".reversed()
    println("string.reversed(): $stringRev")

    // Mutable operations on view
    println("\n=== Mutable Operations on View ===")

    val mutable3 = mutableListOf(1, 2, 3, 4, 5)
    val view3 = mutable3.asReversed()

    println("before: mutable3=$mutable3, view=$view3")

    // Modify original
    mutable3[4] = 88
    println("after mutable3[4]=88: mutable3=$mutable3, view=$view3")

    // Complex operations
    println("\n=== Complex Operations ===")

    // Chained operations
    val chainRev = listOf(1, 2, 3, 4, 5).reversed().reversed().asReversed()
    val chainAsRev = listOf(1, 2, 3, 4, 5).asReversed().reversed().asReversed()
    println("chain reversed(): $chainRev")
    println("chain asReversed(): $chainAsRev")

    // Sorting after reversing
    val sortAfterRev = listOf(3, 1, 4, 1, 5).reversed().sorted()
    val sortAfterAsRev = listOf(3, 1, 4, 1, 5).asReversed().sorted()
    println("reversed().sorted(): $sortAfterRev")
    println("asReversed().sorted(): $sortAfterAsRev")

    // Large collection test
    println("\n=== Large Collection Test ===")

    val largeList = (1..100).toList()
    val largeRev = largeList.reversed()
    val largeAsRev = largeList.asReversed()

    println("largeList.first(): ${largeList.first()}")
    println("largeRev.first(): ${largeRev.first()}")
    println("largeAsRev.first(): ${largeAsRev.first()}")
    println("largeList.last(): ${largeList.last()}")
    println("largeRev.last(): ${largeRev.last()}")
    println("largeAsRev.last(): ${largeAsRev.last()}")
}

private class BridgeFixtureCustomMutableList : AbstractMutableList<Int>() {
    private val backing = mutableListOf(1, 2, 3)
    override val size: Int get() = backing.size
    override fun get(index: Int): Int = backing[index]
    override fun set(index: Int, element: Int): Int = backing.set(index, element)
    override fun add(index: Int, element: Int) { backing.add(index, element) }
    override fun removeAt(index: Int): Int = backing.removeAt(index)
}

// KUU-1312: Check both inferred and erased view types.

private fun checkView(value: Any) {
    println(value is MutableList<*>)
    println(value is RandomAccess)
    println(value is List<*>)
    println(value is Collection<*>)
    println(value is Iterable<*>)
    println(value is ArrayList<*>)
}

private class DequeLookupProbe(val value: Int) {
    var calls = 0
    override fun hashCode(): Int = value
    override fun equals(other: Any?): Boolean {
        calls++
        return other is DequeLookupProbe && value == other.value
    }
}

private fun caseKotlinDequeEqualityReceiver() {
    for (needleValue in listOf(2, 3)) {
        for (operation in listOf("contains", "first", "last", "remove")) {
            val first = DequeLookupProbe(1)
            val second = DequeLookupProbe(2)
            val duplicate = DequeLookupProbe(2)
            val needle = DequeLookupProbe(needleValue)
            val items = listOf(first, second, duplicate)
            val deque = ArrayDeque(items)
            val result = when (operation) {
                "contains" -> deque.contains(needle).toString()
                "first" -> deque.indexOf(needle).toString()
                "last" -> deque.lastIndexOf(needle).toString()
                else -> deque.remove(needle).toString()
            }
            val surviving = items.map { item -> deque.any { it === item } }
            println("kotlinDeque|$operation|$needleValue|$result|${needle.calls},${first.calls},${second.calls},${duplicate.calls}|${surviving.joinToString(",")}")
        }
    }
}

private fun caseListViewConformance() {
    val list = mutableListOf(1, 2, 3, 4)
    val sub = list.subList(1, 3)
    println(sub is MutableList<*>)
    println(sub is RandomAccess)
    checkView(sub)
    checkView(sub.subList(0, 1))
    sub[0] = 20
    ((sub as Any) as MutableList<Int>).add(30)
    println(list)
    val reversed = list.asReversed()
    println(reversed is MutableList<*>)
    println(reversed is RandomAccess)
    checkView(reversed)
    checkView(reversed.subList(0, 1))
    val mutableReversed = (reversed as Any) as MutableList<Int>
    mutableReversed[0] = 40
    reversed.add(0, 50)
    println(list)
    val readOnly: List<Int> = list
    checkView(readOnly.asReversed())
    checkView(readOnly.subList(0, 1))
    val deque = ArrayDeque<Int>()
    deque.add(1)
    deque.add(2)
    checkView(deque.subList(0, 1))
    checkView(deque.asReversed())
}

private fun caseMutableListSubListPreservesSourceView() {
    val list: MutableList<Int> = BridgeFixtureCustomMutableList()
    val sub: MutableList<Int> = list.subList(1, 3)
    println(sub[0])
    sub[0] = 42
    println(list[1])
    println(list.set(0, 11))
    println(list[0])
    println(list.listIterator(1).next())
    try {
        list.subList(-1, 1)
    } catch (e: IndexOutOfBoundsException) {
        println("negative-index")
    }
    try {
        list.subList(0, 4)
    } catch (e: IndexOutOfBoundsException) {
        println("past-end")
    }
    try {
        list.subList(2, 1)
    } catch (e: IllegalArgumentException) {
        println("reversed-range")
    }
}

private fun caseMutableListSubListView() {
    val backing = mutableListOf(1, 2, 3, 4)
    val sub: MutableList<Int> = backing.subList(1, 3)
    sub[0] = 99
    println(backing)
    sub.clear()
    println(backing)
}

private fun case_codegen_list_sublist_exception_kinds() {
    val list = listOf(1, 2, 3, 4, 5)
    try {
        list.subList(3, 2)
        println("no-throw")
    } catch (e: IllegalArgumentException) {
        println("IAE")
    } catch (e: IndexOutOfBoundsException) {
        println("IOOBE")
    }
    try {
        list.subList(6, 4)
        println("no-throw")
    } catch (e: IllegalArgumentException) {
        println("IAE")
    } catch (e: IndexOutOfBoundsException) {
        println("IOOBE")
    }
    try {
        list.subList(-1, 2)
        println("no-throw")
    } catch (e: IllegalArgumentException) {
        println("IAE")
    } catch (e: IndexOutOfBoundsException) {
        println("IOOBE")
    }
    try {
        list.subList(0, 6)
        println("no-throw")
    } catch (e: IllegalArgumentException) {
        println("IAE")
    } catch (e: IndexOutOfBoundsException) {
        println("IOOBE")
    }
}

private fun <T> genericSetReversedList(values: Set<T>): List<T> = values.reversed()
private fun caseGenericSetReceiverReversedList() { println(genericSetReversedList(linkedSetOf("a", "b", "c"))) }

private fun caseDropReturnsSnapshots() {
    val source = mutableListOf<String?>(null, "middle", "tail")
    val drops = listOf(0, 1, 2, 3, 9).map { source.drop(it) }
    val ints = intArrayOf(1, 2, 3)
    val intDrops = listOf(0, 1, 2, 3, 9).map { ints.drop(it) }
    source[1] = "changed"
    source[2] = "changed tail"
    ints[1] = 9
    ints[2] = 8
    println(drops)
    println(intDrops)
    source.add("added")
    println(drops)
    source.removeAt(0)
    println(drops)
    println(source)
}

fun main() {
    println("[list_sublist_exception_kinds]")
    case_codegen_list_sublist_exception_kinds()
    println("[mutable_list_reversed_live_view]")
    case_mutable_list_reversed_live_view()
    println("[list_as_reversed]")
    case_list_as_reversed()
    println("[codegen_collection_copies_produce_independent_mutable_and_set_views]")
    caseCodegenCollectionCopiesProduceIndependentMutableAndSetViews()
    println("[list_reversed_asreversed]")
    case_list_reversed_asreversed()
    println("[mutable_list_sub_list_preserves_source_view]")
    caseMutableListSubListPreservesSourceView()
    println("[list_view_conformance]")
    caseListViewConformance()
    caseKotlinDequeEqualityReceiver()
    println("[MutableListSubListView]")
    caseMutableListSubListView()
    println("[generic_set_receiver_reversed_list]")
    caseGenericSetReceiverReversedList()
    println("[drop_returns_snapshots]")
    caseDropReturnsSnapshots()
}
