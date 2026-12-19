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

private fun skipOrRhs(): Boolean {
    println("SIDE EFFECT EVALUATED")
    return true
}

private fun caseLogicalOrShortCircuitTrue(): String {
    val result = true || skipOrRhs()
    return "result=$result"
}

private fun skipAndRhs(): Boolean {
    println("SIDE EFFECT EVALUATED")
    return true
}

private fun caseLogicalAndShortCircuitFalse(): String {
    val result = false && skipAndRhs()
    return "result=$result"
}

private fun evaluateOrRhs(): Boolean {
    println("SIDE EFFECT EVALUATED")
    return true
}

private fun caseLogicalOrEvaluatesRhsWhenNeeded() {
    val result = false || evaluateOrRhs()
    println("result=$result")
}

private fun evaluateAndRhs(): Boolean {
    println("SIDE EFFECT EVALUATED")
    return false
}

private fun caseLogicalAndEvaluatesRhsWhenNeeded() {
    val result = true && evaluateAndRhs()
    println("result=$result")
}

private fun caseLogicalOrAvoidsListLastCrash(): String {
    val stack = mutableListOf<String>()
    val result = stack.isEmpty() || stack.last() == ".."
    return "result=$result"
}

private fun caseLogicalAndAvoidsStringIndexCrash(): String {
    val s = "a"
    val result = s.length >= 2 && s[1] == ':'
    return "result=$result"
}

private fun caseChainedLogicalAndShortCircuit() {
    fun t(tag: String): Boolean { println("eval $tag"); return true }
    fun f(tag: String): Boolean { println("eval $tag"); return false }

    val result = t("a") && f("b") && t("c")
    println("result=$result")
}

private fun caseChainedLogicalOrShortCircuit() {
    fun t(tag: String): Boolean { println("eval $tag"); return true }
    fun f(tag: String): Boolean { println("eval $tag"); return false }

    val result = f("a") || t("b") || t("c")
    println("result=$result")
}

private fun caseLogicalAndInIfConditionSmartCast(): String {
    val s: String? = null
    if (s != null && s.length > 0) {
        return "non-empty"
    } else {
        return "null-or-empty"
    }
}

fun main() {
    println("[nonlocal_return_finally] ${caseNonLocalReturnFinally()}")
    println("[break_continue] ${caseBreakContinueEvaluation()}")
    println("[logical_or_short_circuit_true] ${caseLogicalOrShortCircuitTrue()}")
    println("[logical_and_short_circuit_false] ${caseLogicalAndShortCircuitFalse()}")
    println("[logical_or_evaluates_rhs_when_needed]")
    caseLogicalOrEvaluatesRhsWhenNeeded()
    println("[logical_and_evaluates_rhs_when_needed]")
    caseLogicalAndEvaluatesRhsWhenNeeded()
    println("[logical_or_avoids_list_last_crash] ${caseLogicalOrAvoidsListLastCrash()}")
    println("[logical_and_avoids_string_index_crash] ${caseLogicalAndAvoidsStringIndexCrash()}")
    println("[chained_logical_and_short_circuit]")
    caseChainedLogicalAndShortCircuit()
    println("[chained_logical_or_short_circuit]")
    caseChainedLogicalOrShortCircuit()
    println("[logical_and_in_if_condition_smart_cast] ${caseLogicalAndInIfConditionSmartCast()}")
}
