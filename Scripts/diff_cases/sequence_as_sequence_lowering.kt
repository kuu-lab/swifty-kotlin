fun main() {
    println(intArrayOf(1, 2, 3).asSequence().map { it * 2 }.toList())
    println(listOf(4, 5).asSequence().map { it * 2 }.toList())
    println(SourceIterable(listOf(6, 7)).asSequence().toList())
    println(SourceSequence(listOf(8, 9)).asSequence().toList())
    println(CustomAsSequence(listOf(10, 11)).asSequence())
}

class SourceIterable(private val values: List<Int>) : Iterable<Int> {
    override fun iterator(): Iterator<Int> = values.iterator()
}

class SourceSequence(private val values: List<Int>) : Sequence<Int> {
    override fun iterator(): Iterator<Int> = values.iterator()
}

class CustomAsSequence(private val values: List<Int>) {
    fun asSequence(): List<Int> = values.map { it + 100 }
}
