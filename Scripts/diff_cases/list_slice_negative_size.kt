class NegativeSize : AbstractCollection<Int>() {
    override val size: Int get() = -1
    override fun iterator(): Iterator<Int> = listOf(0).iterator()
}

fun main() {
    try {
        println(listOf(7).slice(NegativeSize()))
    } catch (e: IllegalArgumentException) {
        println("IllegalArgumentException")
    }
    println(listOf(7, 8, 9).slice(listOf(2, 0)))
}
