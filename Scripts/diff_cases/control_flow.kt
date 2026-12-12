fun caseNonLocalReturnFinally(): String {
    val events = mutableListOf<String>()
    fun find(): String {
        listOf(1, 2, 3).forEach { value ->
            if (value == 2) {
                try {
                    return "hit:$value"
                } finally {
                    events += "finally:$value"
                }
            }
            events += "visit:$value"
        }
        return "miss"
    }

    val result = find()
    return "$result|${events.joinToString(",")}"
}

fun caseBreakContinueEvaluation(): String {
    val values = mutableListOf<Int>()
    for (value in 1..6) {
        if (value == 2) continue
        if (value == 5) break
        values += value * value
    }
    return values.joinToString(",")
}

fun main() {
    println("[nonlocal_return_finally] ${caseNonLocalReturnFinally()}")
    println("[break_continue] ${caseBreakContinueEvaluation()}")
}
