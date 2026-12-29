@Suppress("UNCHECKED_CAST")
private fun showSequenceToMapMutability(label: String, map: Map<Int, Int>) {
    try {
        (map as MutableMap<Int, Int>)[3] = 4
        println("$label mutated $map")
    } catch (e: Exception) {
        println("$label readonly $map")
    }
}

private fun caseSequenceToMapReadOnlyShapes() {
    showSequenceToMapMutability("empty", emptySequence<Pair<Int, Int>>().toMap())
    showSequenceToMapMutability("one", sequenceOf(1 to 2).toMap())
    showSequenceToMapMutability("duplicateKey", sequenceOf(1 to 2, 1 to 5).toMap())
    showSequenceToMapMutability("generated", generateSequence(1 to 2) { null }.toMap())
    showSequenceToMapMutability("custom", Sequence { listOf(1 to 2).iterator() }.toMap())
    showSequenceToMapMutability("two", sequenceOf(1 to 2, 2 to 5).toMap())
    showSequenceToMapMutability("iterableEmpty", emptyList<Pair<Int, Int>>().toMap())
    showSequenceToMapMutability("iterableOne", listOf(1 to 2).toMap())
    showSequenceToMapMutability("iterableDuplicateKey", listOf(1 to 2, 1 to 5).toMap())
    showSequenceToMapMutability("iterableCustom", Iterable { listOf(1 to 2).iterator() }.toMap())
    showSequenceToMapMutability("arrayEmpty", emptyArray<Pair<Int, Int>>().toMap())
    showSequenceToMapMutability("arrayOne", arrayOf(1 to 2).toMap())
    showSequenceToMapMutability("arrayTwo", arrayOf(1 to 2, 2 to 5).toMap())
    showSequenceToMapMutability("mapEmpty", emptyMap<Int, Int>().toMap())
    showSequenceToMapMutability("mapOne", mutableMapOf(1 to 2).toMap())
    showSequenceToMapMutability("mapTwo", mapOf(1 to 2, 2 to 5).toMap())
}

fun main() { caseSequenceToMapReadOnlyShapes() }
