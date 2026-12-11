fun caseSequenceCaptureAndLaziness(): String {
    val visited = mutableListOf<Int>()
    var factor = 2
    val values = sequence {
        for (value in 1..4) {
            visited += value
            yield(value * factor)
        }
    }.filter { it > 3 }

    factor = 3
    val result = values.take(2).toList()
    return "${result.joinToString(",")}|${visited.joinToString(",")}"
}

fun caseSequenceShortCircuit(): String {
    val visited = mutableListOf<Int>()
    val first = sequenceOf(1, 2, 3, 4)
        .onEach { visited += it }
        .first { it == 3 }
    return "$first|${visited.joinToString(",")}"
}

fun caseYieldAllLaziness(): String {
    val events = mutableListOf<String>()
    val inner = sequence {
        events += "inner:1"
        yield(1)
        events += "inner:2"
        yield(2)
        events += "inner:3"
        yield(3)
    }
    val outer = sequence {
        events += "outer:before"
        yieldAll(inner)
        events += "outer:after"
        yield(99)
    }
    val iterator = outer.iterator()
    val first = iterator.next()
    val second = iterator.next()
    return "$first,$second|${events.joinToString(",")}"
}

fun main() {
    println("[sequence_capture_laziness] ${caseSequenceCaptureAndLaziness()}")
    println("[sequence_short_circuit] ${caseSequenceShortCircuit()}")
    println("[yield_all_laziness] ${caseYieldAllLaziness()}")
}
