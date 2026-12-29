class Numbers : AbstractList<Int>() {
    override val size: Int
        get() {
            println("size")
            return 2
        }
    override fun get(index: Int): Int = index
    override fun iterator(): Iterator<Int> {
        println("iterator")
        return listOf(7, 8).iterator()
    }
}

fun main() {
    println(Numbers().map { it })
    println(Numbers().mapIndexed { index, value -> "$index:$value" })
}
