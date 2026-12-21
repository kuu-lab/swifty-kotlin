// DIFF_JVM
// DIFF_SKIP_NATIVE: This suite checks both JVM library implementations.
// DIFF_JVM_RUNTIME_PARITY: class

private fun caseIterableSignedSum() {
    val byteSum: Int = listOf(127.toByte(), 1.toByte()).sum()
    val shortSum: Int = listOf(32767.toShort(), 1.toShort()).sum()
    val intSum: Int = listOf(Int.MAX_VALUE, 1).sum()
    val longSum: Long = listOf(Long.MAX_VALUE, 1L).sum()
    val floatSum: Float = listOf(1.25f, 2.75f).sum()
    val doubleSum: Double = listOf(1.25, 2.75).sum()
    val widened: Iterable<Int> = 1..5
    check(byteSum == 128 && shortSum == 32768)
    check(intSum == Int.MIN_VALUE && longSum == Long.MIN_VALUE)
    check(floatSum == 4.0f && doubleSum == 4.0)
    check(widened.sum() == 15)
    println(byteSum)
    println(shortSum)
    println(intSum)
    println(longSum)
    println(floatSum)
    println(doubleSum)
    println(widened.sum())
    check(emptyList<Byte>().sum() == 0)
    check(emptyList<Short>().sum() == 0)
    check(emptyList<Int>().sum() == 0)
    check(emptyList<Long>().sum() == 0L)
    check(emptyList<Float>().sum() == 0.0f)
    check(emptyList<Double>().sum() == 0.0)
    println("empty sums are zero")
    check(listOf(Float.POSITIVE_INFINITY, Float.NEGATIVE_INFINITY).sum().isNaN())
    check(listOf(Double.NaN, 1.0).sum().isNaN())
    println("non-finite sums propagate")
}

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

private fun <T : Comparable<T>> minimum(values: Array<out T>): T? = values.minOrNull()

private fun caseArrayExtrema() {
    val emptyMin = emptyArray<Int>().minOrNull()
    val emptyMax = emptyArray<Int>().maxOrNull()
    check(emptyMin == null && emptyMax == null)
    println(emptyMin)
    println(emptyMax)
    val sortedCandidate = arrayOf(3, -2, 1)
    val genericMin = minimum(sortedCandidate)
    val genericMax = sortedCandidate.maxOrNull()
    check(genericMin == -2 && genericMax == 3)
    println(genericMin)
    println(genericMax)
    val textMin = arrayOf("pear", "apple", "plum").minOrNull()
    val textMax = arrayOf("pear", "apple", "plum").maxOrNull()
    check(textMin == "apple" && textMax == "plum")
    println(textMin)
    println(textMax)
    val emptyIntsMin = intArrayOf().minOrNull()
    val emptyIntsMax = intArrayOf().maxOrNull()
    check(emptyIntsMin == null && emptyIntsMax == null)
    println(emptyIntsMin)
    println(emptyIntsMax)
    val ints = intArrayOf(9, -2, 5)
    val intsMin = ints.minOrNull()
    val intsMax = ints.maxOrNull()
    check(intsMin == -2 && intsMax == 9)
    println(intsMin)
    println(intsMax)
    val minNaN = arrayOf(2.0f, Float.NaN).minOrNull()
    val maxNaN = arrayOf(Float.NaN, 2.0f).maxOrNull()
    check(minNaN.toString() == "NaN" && maxNaN.toString() == "NaN")
    println(minNaN)
    println(maxNaN)
    val minZero = arrayOf(0.0, -0.0).minOrNull()
    val maxZero = arrayOf(-0.0, 0.0).maxOrNull()
    check(minZero.toString() == "-0.0" && maxZero.toString() == "0.0")
    println(minZero)
    println(maxZero)
}

enum class Room { NORTH, SOUTH }

fun containsSouth(rooms: Iterable<Room>): Boolean {
    rooms.firstOrNull { if (it == Room.SOUTH) return true; false }
    return false
}

private fun caseIterableFirstOrNullStopsAtFirstMatch() {
    val south = Room.entries.firstOrNull { it.name == "SOUTH" }
    val west = Room.entries.firstOrNull { it.name == "WEST" }
    check(south == Room.SOUTH && west == null)
    println(south)
    println(west)
    val visited = mutableListOf<String?>()
    val rooms: Iterable<String?> = listOf(null, "north", "south")
    val first = rooms.firstOrNull { visited.add(it); it != null }
    check(first == "north" && visited.toString() == "[null, north]")
    println(first)
    println(visited)
    val absent = emptyList<String>().firstOrNull { visited.add(it); true }
    check(absent == null && visited.toString() == "[null, north]")
    println(absent)
    println(visited)
    val found = containsSouth(Room.entries)
    check(found)
    println(found)
}

private fun caseHashMapFactoryOrderAfterGrowth() {
    val keys = listOf("z", "a", "q", "b", "y", "c", "p")
    val empty = hashMapOf<String, Int>()
    for (k in keys) empty.put(k, k.length)
    check(empty.toString() == "{p=1, a=1, q=1, b=1, c=1, y=1, z=1}")
    println(empty)

    val noPairs: HashMap<String, Int> = hashMapOf(*arrayOf<Pair<String, Int>>())
    for (k in keys) noPairs.put(k, k.length)
    check(noPairs.toString() == "{p=1, a=1, q=1, b=1, c=1, y=1, z=1}")
    println(noPairs)

    val one = hashMapOf("z" to 0)
    for (k in keys.drop(1)) one.put(k, k.length)
    check(one.toString() == "{p=1, a=1, q=1, b=1, c=1, y=1, z=0}")
    println(one)
    val multiple = hashMapOf("z" to 5, "a" to 1, "b" to 2, "c" to 3)
    check(multiple.toString() == "{a=1, z=5, b=2, c=3}")
    println(multiple)
}

private fun observeBoundary(values: IntArray, range: IntRange, label: String): String {
    val outcome = try {
        values.sliceArray(range)
        "accepted"
    } catch (_: ArrayIndexOutOfBoundsException) {
        "start"
    } catch (_: IndexOutOfBoundsException) {
        "end"
    }
    println("$label:$outcome")
    return outcome
}

private fun caseIntArraySliceArrayBoundaries() {
    val values = intArrayOf(1, 2, 3)
    val all = values.sliceArray(0..2).contentToString()
    val end = values.sliceArray(1..2).contentToString()
    check(all == "[1, 2, 3]" && end == "[2, 3]")
    println(all)
    println(end)
    val reverse = values.sliceArray(2..1).contentToString()
    val reversedPastEnd = values.sliceArray(4..3).contentToString()
    val empty = IntArray(0).sliceArray(0..-1).contentToString()
    check(reverse == "[]" && reversedPastEnd == "[]" && empty == "[]")
    println(reverse)
    println(reversedPastEnd)
    println(empty)
    check(observeBoundary(values, -1..1, "negative") == "start")
    check(observeBoundary(values, 0..3, "past-end") == "end")
}

fun main() {
    println("[grouping_aggregate]")
    caseGroupingAggregate()
    println("[grouping_aggregate_to_concrete_maps]")
    caseGroupingAggregateToConcreteMaps()
    println("[grouping_reduce_to]")
    caseGroupingReduceTo()
    println("[array_extrema]")
    caseArrayExtrema()
    println("[iterable_first_or_null_stops_at_first_match]")
    caseIterableFirstOrNullStopsAtFirstMatch()
    println("[iterable_signed_sum]")
    caseIterableSignedSum()
    println("[hash_map_factory_order_after_growth]")
    caseHashMapFactoryOrderAfterGrowth()
    println("[int_array_slice_array_boundaries]")
    caseIntArraySliceArrayBoundaries()
}
