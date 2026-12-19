// DIFF_JVM
// DIFF_SKIP_NATIVE: This suite checks both JVM library implementations.
// DIFF_JVM_RUNTIME_PARITY: class

private fun caseGroupingAggregate() {
    val grouping = listOf("apple", "banana", "avocado", "blueberry", "cherry")
        .groupingBy { it.substring(0, 1) }

    val totals = grouping.aggregate { _, accumulator: Int?, element, first ->
        if (first) element.length else accumulator!! + element.length
    }
    check(totals.toString() == "{a=12, b=15, c=6}")
    println(totals)

    val destination = mutableMapOf("z" to 1, "a" to 100)
    val returned = grouping.aggregateTo(destination) { _, accumulator: Int?, element, _ ->
        if (accumulator == null) element.length else accumulator + element.length
    }
    check(returned.toString() == "{z=1, a=112, b=15, c=6}")
    check(returned === destination)
    println(returned)
    println(returned === destination)

    val firsts = mutableListOf<String>()
    val joined = grouping.aggregate { key, accumulator: String?, element, first ->
        if (first) firsts.add(key)
        if (accumulator == null) element else "$accumulator+$element"
    }
    check(joined.toString() == "{a=apple+avocado, b=banana+blueberry, c=cherry}")
    check(firsts.toString() == "[a, b, c]")
    println(joined)
    println(firsts)

    val empty = emptyList<String>().groupingBy { it }
        .aggregate { _, acc: Int?, e, _ -> (acc ?: 0) + e.length }
    check(empty.toString() == "{}")
    println(empty)
}

private fun caseGroupingAggregateToConcreteMaps() {
    val grouping = listOf("apple", "banana", "avocado", "blueberry", "cherry")
        .groupingBy { it.substring(0, 1) }

    val linked = linkedMapOf("a" to 1)
    val linkedResult = grouping.aggregateTo(linked) { _, n: Int?, e, _ -> (n ?: 0) + e.length }
    check(linkedResult.toString() == "{a=13, b=15, c=6}")
    check(linkedResult === linked)
    println(linkedResult)
    println(linkedResult === linked)

    val hashed = hashMapOf("z" to 5)
    val hashedResult = grouping.aggregateTo(hashed) { _, n: Int?, e, first ->
        if (first) e.length else n!! + e.length
    }
    check(hashedResult.toString() == "{a=12, z=5, b=15, c=6}")
    println(hashedResult)
}

private fun reduceUntilStop(values: List<String>): String {
    values.groupingBy { it.length }.reduceTo(mutableMapOf<Int, String>()) { _, accumulator, element ->
        if (element == "no") return "stopped"
        "$accumulator/$element"
    }
    return "completed"
}

private fun caseGroupingReduceTo() {
    val grouping = listOf("apple", "apricot", "banana").groupingBy { it.substring(0, 1) }
    val destination = mutableMapOf("a" to "seed", "z" to "stay")
    val result = grouping.reduceTo(destination) { _, accumulator, element -> "$accumulator/$element" }
    check(result.toString() == "{a=seed/apple/apricot, z=stay, b=banana}")
    check(result === destination)
    println(result)
    println(result === destination)

    val untouched = emptyList<String>().groupingBy { it }.reduceTo(destination) { _, accumulator, element ->
        "$accumulator/$element"
    }
    check(untouched.toString() == "{a=seed/apple/apricot, z=stay, b=banana}")
    println(untouched)

    val nullableDestination: MutableMap<String, String?> = mutableMapOf("a" to null)
    var sawRegisteredNull = false
    val nullableResult = grouping.reduceTo(nullableDestination) { _, accumulator, element ->
        if (accumulator == null) sawRegisteredNull = true
        "${accumulator ?: "null"}/$element"
    }
    check(sawRegisteredNull)
    check(nullableResult.toString() == "{a=null/apple/apricot, b=banana}")
    println(sawRegisteredNull)
    println(nullableResult)

    val stopped = reduceUntilStop(listOf("go", "no"))
    val completed = reduceUntilStop(listOf("go", "yo"))
    check(stopped == "stopped")
    check(completed == "completed")
    println(stopped)
    println(completed)
}

fun main() {
    println("[grouping_aggregate]")
    caseGroupingAggregate()
    println("[grouping_aggregate_to_concrete_maps]")
    caseGroupingAggregateToConcreteMaps()
    println("[grouping_reduce_to]")
    caseGroupingReduceTo()
}
