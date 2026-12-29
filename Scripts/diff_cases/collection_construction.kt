// DIFF_EXPECT_STDERR_EMPTY
fun caseBuilderMutation(): String {
    val values = buildList {
        add(3)
        addAll(listOf(1, 2))
    }
    val changed = values.filter { it > 1 }.toMutableList()
    changed += 4
    return changed.joinToString(",")
}

private fun evaluateNegativeArrayListCapacity(): Int {
    println("evaluated")
    return -1
}

private fun caseArrayListCapacityEvaluationAndFinally() {
    try {
        ArrayList<Int>(evaluateNegativeArrayListCapacity())
        println("accepted")
    } catch (e: IndexOutOfBoundsException) {
        println("wrong exception")
    } catch (e: IllegalArgumentException) {
        println("rejected")
    } finally {
        println("finally")
    }
}

private fun casePreservesEmptyCapacityAndCopyConstructors() {
    val empty = ArrayList<Int>()
    val zero = ArrayList<Int>(0)
    val hinted = ArrayList<Int>(4)
    println(empty.size)
    println(zero.size)
    println(hinted.size)
    hinted.add(7)
    println(hinted)
    println(hinted is ArrayList<*>)
    val input = mutableListOf(1, 2)
    val copy = ArrayList(input)
    input.add(3)
    copy.add(4)
    println(copy)
    println(input)
}

private fun caseCodegenCollectionConstructorsCopySourceElements() {
    val source: Collection<Int> = listOf(1, 2)
    val copiedList = ArrayList(source)
    copiedList.add(3)
    println(source.size)
    println(copiedList.size)
    println(copiedList.contains(3))
    println(source.contains(3))

    val duplicated: Collection<Int> = listOf(1, 2, 2)
    val hashCopy = HashSet(duplicated)
    hashCopy.add(4)
    println(hashCopy.size)
    println(hashCopy.contains(1))
    println(duplicated.size)

    val sourceSet: Set<Int> = setOf(2, 1)
    val linkedCopy = LinkedHashSet(sourceSet)
    linkedCopy.add(5)
    println(linkedCopy.contains(2))
    println(sourceSet.contains(5))
}

private fun caseDefaultCapacityBuildList() {
    val list = buildList {
        add(1)
        add(2)
    }
    println(list.size)
    println(list.get(0))
    println(list.get(1))
}

private fun caseDefaultCapacityBuildMap() {
    val m = buildMap {
        put("a", 1)
        put("b", 2)
    }
    println(m)
}

private fun caseDefaultCapacityBuildSet() {
    val s = buildSet {
        add("a")
        add("b")
        add("a")
        addAll(setOf("c", "b"))
    }
    println(s)
    println(s.size)
    println(s.contains("c"))
}

private data class BuildMapQueuePoint(val x: Int, val y: Int)

// Keep separate builder lambdas: the first exercises expected-type inference,
// and the second is the explicit type argument control.

private fun inferredBuildMapQueue(): Map<BuildMapQueuePoint, Int> = buildMap {
    val queue = ArrayDeque<Pair<BuildMapQueuePoint, Int>>().apply {
        add(BuildMapQueuePoint(0, 0) to 0)
    }
    while (queue.isNotEmpty()) {
        queue.removeFirst().let { (location, distance) ->
            if (location !in this) {
                this[location] = distance
            }
        }
    }
}

private fun explicitBuildMapQueue(): Map<BuildMapQueuePoint, Int> = buildMap<BuildMapQueuePoint, Int> {
    val queue = ArrayDeque<Pair<BuildMapQueuePoint, Int>>().apply {
        add(BuildMapQueuePoint(0, 0) to 0)
    }
    while (queue.isNotEmpty()) {
        queue.removeFirst().let { (location, distance) ->
            if (location !in this) {
                this[location] = distance
            }
        }
    }
}

private fun caseBuildMapQueueInferredAndExplicit() {
    println(inferredBuildMapQueue().values)
    println(explicitBuildMapQueue().values)
}

private fun caseBuildFamilyCapacityOverloadsPreserveContents() {
    val list = buildList(4) { add(1); add(2) }
    println(list)
    println(list.size)
    val set = buildSet(4) { add("a"); add("a"); add("b") }
    println(set)
    println(set.size)
    val map = buildMap(4) { put("a", 1); put("a", 2); put("b", 3) }
    println(map)
    println(map.size)
}

private fun caseBuildFamilyNegativeCapacityThrowsIllegalArgumentException() {
    try {
        buildList(-1) { add(1) }
        println("list-not-thrown")
    } catch (e: IllegalArgumentException) {
        println("list-thrown")
    }
    try {
        buildSet(-1) { add(1) }
        println("set-not-thrown")
    } catch (e: IllegalArgumentException) {
        println("set-thrown")
    }
    try {
        buildMap(-1) { put("a", 1) }
        println("map-not-thrown")
    } catch (e: IllegalArgumentException) {
        println("map-thrown")
    }
}

private fun caseBuildFamilyFreezesReceiverLeakedFromBuilder() {
    var leakedList: MutableList<Int>? = null
    val readOnlyList = buildList { leakedList = this; add(7) }
    try {
        leakedList!!.add(8)
        println("list-mutated")
    } catch (e: UnsupportedOperationException) {
        println("list-read-only")
    }
    println(readOnlyList)

    var leakedSet: MutableSet<Int>? = null
    val readOnlySet = buildSet { leakedSet = this; add(9) }
    try {
        leakedSet!!.add(10)
        println("set-mutated")
    } catch (e: UnsupportedOperationException) {
        println("set-read-only")
    }
    println(readOnlySet)

    var leakedMap: MutableMap<String, Int>? = null
    val readOnlyMap = buildMap { leakedMap = this; put("x", 1) }
    try {
        leakedMap!!.put("y", 2)
        println("map-mutated")
    } catch (e: UnsupportedOperationException) {
        println("map-read-only")
    }
    println(readOnlyMap)
}

private fun case_list_of_not_null() {
    println(listOfNotNull(1, null, 2, null, 3))
    println(listOfNotNull<Int>(null, null))
    println(listOfNotNull("a", null, "b"))
    println(listOfNotNull<String>())
    println(listOfNotNull(9))
    println(listOfNotNull<Int>(null))
}

private fun portableMaybeInt(value: Int): Int? = if (value > 0) value else null

private fun portableMaybeString(value: String?): String? = value

private fun caseCodegenListOfNotNullFiltersNullElements() {
    val empty = listOfNotNull<Int>()
    println(empty)
    println(empty.size)

    val ints = listOfNotNull(portableMaybeInt(1), portableMaybeInt(-1), 2)
    println(ints)
    println(ints.size)

    val words = listOfNotNull(portableMaybeString("alpha"), portableMaybeString(null), "beta")
    println(words)
    println(words.size)
}

private fun caseKsp958SetFactoryOverloads() {
    val singleton: Set<Int> = setOf(1)
    val nullableSingleton: Set<String?> = setOf(null as String?)
    val nonNullSingleton: Set<String> = setOfNotNull("a")
    val empty: Set<String> = setOfNotNull<String>()
    val allNull: Set<String> = setOfNotNull<String>(null, null)
    val mixed: Set<String> = setOfNotNull("a", null, "b", "a")
    val source: Array<String?> = arrayOf("x", null, "y", "x")
    val spread: Set<String> = setOfNotNull(*source)

    println(singleton.contains(1))
    println(nullableSingleton.contains(null))
    println(nonNullSingleton)
    println(empty.isEmpty())
    println(allNull.isEmpty())
    println(mixed)
    println(spread)
}

private fun case_list_of_not_null_spread() {
    val values: Array<Int?> = arrayOf(null, 4, 5)
    println(listOfNotNull(*values))
    println(listOfNotNull(1, *values, 8))
    println(listOfNotNull(*emptyArray<Int?>()))
    println(listOfNotNull(9))
    val nested = listOfNotNull(values)
    println(nested.size)
    println(nested[0].size)
}

private fun <T> collect(block: MutableList<T>.() -> Unit): List<T> = buildList(block)

private fun caseListBuilderErasedReceiver() {
    var escaped: MutableList<Int>? = null
    val result = collect<Int> { add(1); add(2); escaped = this }
    println(result)
    println(result is MutableList<*>)
    println(result is ArrayList<*>)
    println(result is java.util.RandomAccess)
    try {
        escaped!!.add(3)
        println("mutated")
    } catch (e: UnsupportedOperationException) {
        println("frozen")
    }
    println(result)
}

// KSP-699: every kotlin.collections factory function is a source-backed
// declaration (CollectionFactories.kt / hash.kt / linked.kt) with no bootstrap
// synthetic stub. `arrayListOf` was the last stub, so this case pins its
// nominal identity, mutability and element typing alongside the other
// factories.
//
// BUG-254 additionally pins the nominal identity of the mutable set factories and
// the LinkedHashSet constructors. `... is HashSet<*>` is intentionally absent for
// those: kotlinc answers true through Kotlin/Native's `LinkedHashSet : HashSet`
// inheritance, which this compiler's `CollectionAliases.kt` does not declare
// (`LinkedHashSet<E> : MutableSet<E>`). Aligning that hierarchy is KSP-704.

fun caseKsp699CollectionFactories() {
    // arrayListOf: nominal identity + mutability + element typing
    val empty = arrayListOf<Int>()
    println(empty)
    println(empty.size)
    println(empty is ArrayList<*>)
    println(empty is MutableList<*>)
    empty.add(1)
    empty.add(2)
    println(empty)

    val filled = arrayListOf(10, 20, 30)
    println(filled)
    println(filled.size)
    println(filled[1])
    filled.add(40)
    filled.removeAt(0)
    println(filled)
    println(filled is ArrayList<*>)
    println(filled is MutableList<*>)
    println(filled is List<*>)

    val declared: ArrayList<String> = arrayListOf("a", "b")
    declared.add("c")
    println(declared.joinToString("-"))

    // mutableListOf declares a mutable result, so it carries the same tag
    println(mutableListOf(1) is ArrayList<*>)
    println(mutableListOf(1) is MutableList<*>)
    println(mutableListOf(1) is List<*>)
    println(listOf(1) is List<*>)

    // Remaining factories: nominal identity where the runtime tag is exact
    println(hashSetOf(1) is HashSet<*>)
    println(hashSetOf(1) is MutableSet<*>)
    println(setOf(1) is Set<*>)
    println(mutableMapOf("a" to 1) is MutableMap<*, *>)
    println(mapOf("a" to 1) is Map<*, *>)

    // BUG-254: the mutable set factories declare a LinkedHashSet-backed result
    println(mutableSetOf(1) is MutableSet<*>)
    println(mutableSetOf(1) is LinkedHashSet<*>)
    println(mutableSetOf(1) is Set<*>)
    println(mutableSetOf<Int>() is MutableSet<*>)
    println(linkedSetOf(1) is LinkedHashSet<*>)
    println(linkedSetOf(1) is MutableSet<*>)
    println(linkedSetOf(1) is Set<*>)
    println(linkedSetOf<Int>() is LinkedHashSet<*>)

    // BUG-254: the LinkedHashSet constructors take the same tag
    val lhsEmpty = LinkedHashSet<Int>()
    lhsEmpty.add(1)
    println(lhsEmpty is LinkedHashSet<*>)
    println(lhsEmpty is MutableSet<*>)
    println(LinkedHashSet<Int>(4) is LinkedHashSet<*>)
    println(LinkedHashSet(listOf(1, 2)) is LinkedHashSet<*>)
    println(LinkedHashSet(listOf(1, 2)).size)

    // BUG-254: Iterable/Sequence toMutableSet share the LinkedHashSet bridge
    println(listOf(1, 2).toMutableSet() is MutableSet<*>)
    println(listOf(1, 2, 2).toMutableSet().size)
    println(sequenceOf(1, 2).toMutableSet() is MutableSet<*>)
    println(sequenceOf(1, 2).toHashSet() is HashSet<*>)

    // Read-only factories must keep the read-only tag (kotlinc answers true
    // through the java.util mapping, which is a JVM-only implementation leak)
    println(setOf(1) is LinkedHashSet<*>)
    println(emptySet<Int>() is LinkedHashSet<*>)

    // Contents of the set/map factories whose `is` checks BUG-254 covers
    println(mutableSetOf(1, 2, 2).size)
    val ms = mutableSetOf(1, 2)
    ms.add(3)
    println(ms)
    println(linkedSetOf(3, 1, 3, 2))
    println(hashMapOf("a" to 1, "b" to 2)["b"])
    println(linkedMapOf("b" to 2, "a" to 1).keys.joinToString(","))

    // listOfNotNull / setOfNotNull keep filtering nulls
    println(listOfNotNull(1, null, 3))
    println(listOfNotNull<Int>(null))
    println(setOfNotNull(1, null, 1))

    // Empty factories
    println(emptyList<Int>())
    println(emptySet<Int>())
    println(emptyMap<String, Int>())
    println(listOf<Int>())
    println(setOf<Int>())
    println(mapOf<String, Int>())
}

fun main() {
    println("[ksp699_collection_factories]")
    caseKsp699CollectionFactories()
    println("[builder_mutation] ${caseBuilderMutation()}")
    println("[preserves_empty_capacity_and_copy_constructors]")
    casePreservesEmptyCapacityAndCopyConstructors()
    println("[codegen_collection_constructors_copy_source_elements]")
    caseCodegenCollectionConstructorsCopySourceElements()
    println("[default_capacity_build_list]")
    caseDefaultCapacityBuildList()
    println("[default_capacity_build_map]")
    caseDefaultCapacityBuildMap()
    println("[default_capacity_build_set]")
    caseDefaultCapacityBuildSet()
    println("[build_map_queue_inferred_and_explicit]")
    caseBuildMapQueueInferredAndExplicit()
    println("[build_family_capacity_overloads_preserve_contents]")
    caseBuildFamilyCapacityOverloadsPreserveContents()
    println("[array_list_capacity_evaluation_and_finally]")
    caseArrayListCapacityEvaluationAndFinally()
    println("[build_family_negative_capacity_throws_illegal_argument_exception]")
    caseBuildFamilyNegativeCapacityThrowsIllegalArgumentException()
    println("[build_family_freezes_receiver_leaked_from_builder]")
    caseBuildFamilyFreezesReceiverLeakedFromBuilder()
    println("[list_of_not_null]")
    case_list_of_not_null()
    println("[ksp958_set_factory_overloads]")
    caseKsp958SetFactoryOverloads()
    println("[list_of_not_null_spread]")
    case_list_of_not_null_spread()
    println("[codegen_list_of_not_null_filters_null_elements]")
    caseCodegenListOfNotNullFiltersNullElements()
    println("[list_builder_erased_receiver]")
    caseListBuilderErasedReceiver()
}
