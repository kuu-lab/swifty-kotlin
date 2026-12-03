// DIFF_JVM
fun main() {
    // Zip lists of different lengths (truncates to shorter)
    val long = listOf(1, 2, 3, 4, 5)
    val short = listOf("x", "y")
    println(long.zip(short))

}
