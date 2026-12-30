@Suppress("UNCHECKED_CAST")
fun map(name: String, map: Map<String, Int>) {
    try {
        (map as MutableMap<String, Int>)["z"] = 0
        println("$name mutated $map")
    } catch (e: Exception) {
        println("$name read-only $map")
    }
}

@Suppress("UNCHECKED_CAST")
fun set(name: String, set: Set<Int>) {
    try {
        (set as MutableSet<Int>).add(9)
        println("$name mutated $set")
    } catch (e: Exception) {
        println("$name read-only $set")
    }
}

fun three(): Map<String, Int> = mapOf("a" to 1, "b" to 2, "c" to 3)

fun main() {
    println(Iterable { listOf(1, 2).iterator() }.flatMap { listOf(it, it * 10) })
    val remove = listOf(listOf("a", "b", "c"), listOf("a", "b"), listOf("a"))
    for (keys in remove) {
        val left = 3 - keys.size
        map("minusIterable$left", three() - keys)
        map("minusArray$left", three() - keys.toTypedArray())
        map("minusSequence$left", three() - keys.asSequence())
    }
    map("minusKey0", mapOf("a" to 1) - "a")
    map("minusKey1", mapOf("a" to 1, "b" to 2) - "a")
    map("minusKey2", three() - "a")
    map("minusKeyOfEmpty", emptyMap<String, Int>() - "a")

    map("plusEmptyPairs", emptyMap<String, Int>() + emptyList<Pair<String, Int>>())
    map("plusOnePairs", emptyMap<String, Int>() + listOf("a" to 1))
    map("plusEmptyMap", emptyMap<String, Int>() + emptyMap<String, Int>())
    map("plusPair", emptyMap<String, Int>() + ("a" to 1))
    map("plusMap", mapOf("a" to 1) + emptyMap<String, Int>())
    map("plusArray", emptyMap<String, Int>() + arrayOf("a" to 1))
    map("plusSequence", emptyMap<String, Int>() + sequenceOf("a" to 1))
    map("plusSequenceTwo", emptyMap<String, Int>() + sequenceOf("a" to 1, "b" to 2))

    map("filter0", three().filter { false })
    map("filter1", three().filter { it.key == "a" })
    map("filterNot0", three().filterNot { true })
    map("filterNot1", three().filterNot { it.key != "a" })
    map("filterKeys0", three().filterKeys { false })
    map("filterKeys1", three().filterKeys { it == "a" })
    map("filterValues0", three().filterValues { false })
    map("filterValues1", three().filterValues { it == 1 })

    set("setMinusElement0", setOf(1) - 1)
    set("setMinusElement1", setOf(1, 2) - 1)
    set("setMinusIterable0", setOf(1) - listOf(1))
    set("setMinusIterable1", setOf(1, 2) - listOf(1))
    set("setMinusNothing", setOf(1) - emptyList<Int>())
    set("setMinusSet", setOf(1, 2) - setOf(1))
    set("setMinusEmptyReceiver", emptySet<Int>() - listOf(1))
    set("setPlusElement", emptySet<Int>() + 1)
    set("setPlusIterable0", emptySet<Int>() + emptyList<Int>())
    set("setPlusIterable1", emptySet<Int>() + listOf(1))
    set("setPlusNothing", setOf(1) + emptyList<Int>())
}
