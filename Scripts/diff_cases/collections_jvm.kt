// DIFF_JVM
// DIFF_SKIP_NATIVE: This regression exercises JVM interface dispatch.

private fun caseSetBackedInterfaceDispatch(): String {
    val collection: Collection<Int> = setOf(1, 2, 3)
    var sum = 0
    for (value in collection) sum += value

    val empty: Collection<Int> = emptySet()
    val mutable: MutableCollection<Int> = mutableSetOf(1, 2, 3)
    val add = mutable.add(4)
    val remove = mutable.remove(2)
    val retained = mutable.retainAll(listOf(1, 3, 4))
    val size = mutable.size
    mutable.clear()

    val iterable: Iterable<Int> = setOf(10, 20, 30)
    val iteratorHasNext = iterable.iterator().hasNext()
    return listOf(
        collection.isEmpty(), collection.contains(2), collection.contains(99),
        collection.containsAll(listOf(1, 3)), sum, empty.isEmpty(), add, remove,
        retained, size, mutable.isEmpty(), iterable.sum(), iteratorHasNext,
    ).joinToString("|")
}

private fun casePrimitiveMapBoxing(): String {
    val doubles: MutableMap<String, Double> = mutableMapOf()
    doubles["d"] = 1.5
    val chars: MutableMap<String, Char> = mutableMapOf()
    chars["c"] = 'x'
    val booleans: MutableMap<String, Boolean> = mutableMapOf()
    booleans["t"] = true
    return "${doubles["d"]}|${chars["c"]}|${booleans["t"]}"
}

fun main() {
    println("[set_backed_interface_dispatch] ${caseSetBackedInterfaceDispatch()}")
    println("[primitive_map_boxing] ${casePrimitiveMapBoxing()}")
}
