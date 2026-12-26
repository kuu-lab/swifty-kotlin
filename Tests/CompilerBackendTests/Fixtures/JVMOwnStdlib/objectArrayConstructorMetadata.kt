private inline fun <reified T> fill(value: T) = Array<T>(size = 2, init = { value })
private fun escape(): Int {
    Array(3) { i -> if (i == 1) return 42; i }
    return -1
}
fun main() {
    val trace = mutableListOf<Int>()
    val a: Array<String?> = Array(3) { i -> trace.add(i); if (i == 1) null else "v$i" }
    println(a.toList())
    println(trace)
    println(fill(7).toList())
    println(fill<String?>(null).toList())
    println(Array<String>(0) { error("must not run") }.size)
    try { Array<String>(-1) { error("must not run") } } catch (e: NegativeArraySizeException) { println("negative") }
    println(escape())
}
