class LoggingSet(private val items: List<Int>) : Set<Int> {
    override val size: Int
        get() {
            println("size")
            return items.size
        }
    override fun isEmpty(): Boolean = items.isEmpty()
    override fun contains(element: Int): Boolean = items.contains(element)
    override fun containsAll(elements: Collection<Int>): Boolean = items.containsAll(elements)
    override fun iterator(): Iterator<Int> {
        println("iterator")
        return items.iterator()
    }
}

fun main() {
    println(LoggingSet(listOf(3, 1, 2)).toSet())
}
