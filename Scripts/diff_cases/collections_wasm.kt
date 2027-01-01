// DIFF_WASM
// DIFF_SKIP_NATIVE

fun caseIntArrayJoinToString(): String {
    val values = IntArray(5) { it + 1 }
    return values.joinToString(",")
}

fun main() {
    println("[int_array_join_to_string] ${caseIntArrayJoinToString()}")
}
