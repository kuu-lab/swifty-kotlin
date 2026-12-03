// DIFF_JVM
fun main() {
    println(listOf(Double.NaN, 1.0).min().isNaN())
    println(listOf(1.0, Double.NaN).min().isNaN())
    println(listOf(Float.NaN, 1.0f).min().isNaN())
    println(listOf(1.0f, Float.NaN).min().isNaN())
    println(listOf(1.0, Double.NaN).max().isNaN())
    println(listOf(1.0f, Float.NaN).max().isNaN())
    println(listOf(0.0, -0.0).min())
    println(listOf(-0.0f, 0.0f).max())
    try {
        emptyList<Double>().min()
        println("missing Double exception")
    } catch (_: NoSuchElementException) {
        println("empty Double")
    }
    try {
        emptyList<Float>().min()
        println("missing Float exception")
    } catch (_: NoSuchElementException) {
        println("empty Float")
    }
}
