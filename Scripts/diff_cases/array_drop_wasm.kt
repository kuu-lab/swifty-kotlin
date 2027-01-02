// DIFF_WASM
// DIFF_SKIP_NATIVE

private fun dropped(values: Array<String>, count: Int): List<String> = values.drop(count)
private fun iterableDropped(values: Iterable<String>, count: Int): List<String> = values.drop(count)
private class OwnDrop {
    fun drop(count: Int): Int = count + 7
}
fun main() {
    println(dropped(arrayOf("alpha", "beta", "gamma"), 1))
    println(dropped(arrayOf("alpha", "beta"), 0))
    println(dropped(emptyArray<String>(), 0))
    println(iterableDropped(listOf("alpha", "beta", "gamma"), 1))
    println(OwnDrop().drop(2))
}
