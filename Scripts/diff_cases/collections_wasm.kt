// DIFF_WASM
// DIFF_SKIP_NATIVE

fun caseIntArrayJoinToString(): String {
    val values = IntArray(5) { it + 1 }
    return values.joinToString(",")
}

fun main() {
    println("[int_array_join_to_string] ${caseIntArrayJoinToString()}")
    println(intArrayOf().joinToString())
    println(intArrayOf(0).joinToString(prefix = "[", postfix = "]"))
    println(intArrayOf(-12, 0, 34).joinToString(" | ", "<", ">"))
    println(intArrayOf(7, 8).joinToString(separator = ""))
}
