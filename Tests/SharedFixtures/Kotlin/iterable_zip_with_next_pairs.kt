private class SinglePass(private val data: List<String?>) : Iterable<String?> {
    var iteratorCount = 0
    var nextCount = 0

    override fun iterator(): Iterator<String?> {
        iteratorCount++
        check(iteratorCount == 1)
        var index = 0
        return object : Iterator<String?> {
            override fun hasNext(): Boolean = index < data.size
            override fun next(): String? {
                nextCount++
                return data[index++]
            }
        }
    }
}

fun main() {
    val source: SinglePass = SinglePass(listOf("a", null, "b"))
    val pairs = source.zipWithNext()
    println(pairs)
    println(pairs[0].first)
    println(pairs[0].second)
    println(source.iteratorCount)
    println(source.nextCount)
    println(emptyList<Int>().zipWithNext())
    println(listOf(1).zipWithNext())
    println(listOf(Long.MIN_VALUE, Long.MAX_VALUE).zipWithNext())
}
