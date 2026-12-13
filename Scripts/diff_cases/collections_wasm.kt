// DIFF_WASM
// DIFF_SKIP_NATIVE
// XFAIL: WASM StringBuilder.append(Char) is stubbed (KUU-5092)

fun caseIntArrayJoinToString(): String {
    val values = IntArray(5) { it + 1 }
    return values.joinToString(",")
}

fun main() {
    println("[int_array_join_to_string] ${caseIntArrayJoinToString()}")
}
