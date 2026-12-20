// End-to-end coverage of source-level dispatch, independent of KIR callee names.
private fun parseDecimal(text: String): Double = text.toDouble()
private fun parseDecimalOrNull(text: String): Double? = text.toDoubleOrNull()
private fun matchesPattern(text: String, pattern: Regex): Boolean = text.matches(pattern)

private fun caseStringDispatch() {
    println(parseDecimal("-1.25"))
    try {
        println(parseDecimal("invalid"))
    } catch (_: NumberFormatException) {
        println("NumberFormatException")
    }
    println(parseDecimalOrNull("2.5"))
    println(parseDecimalOrNull("invalid"))
    val pattern = Regex("[a-z]+")
    println(matchesPattern("abc", pattern))
    println(matchesPattern("abc1", pattern))
}

private fun caseCollectionZip() {
    val values = listOf(1, 2, 3)
    println(values.zip(listOf("a", "b")))
    println(values.zip(arrayOf("x", "y")))
}

fun main() {
    println("[string_dispatch]")
    caseStringDispatch()
    println("[collection_zip]")
    caseCollectionZip()
}
