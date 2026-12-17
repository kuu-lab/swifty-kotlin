private class ChunkInput(private val data: List<String?>) : Iterable<String?> {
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
    val custom = ChunkInput(listOf("a", null, "b", "c", "tail"))
    println(custom.chunked(size = 2))
    println(custom.iteratorCount)
    println(custom.nextCount)
    val mutable = mutableListOf(1, 2, 3, 4)
    val chunks = mutable.chunked(2)
    mutable[0] = 99
    mutable.add(5)
    println(chunks)
    println(mutable.chunked(1))
    println(mutable.chunked(Int.MAX_VALUE))
    println(emptyList<Int>().chunked(Int.MAX_VALUE))
    val invalid = ChunkInput(listOf("not read"))
    for (size in listOf(0, -2)) {
        try {
            invalid.chunked(size)
        } catch (failure: IllegalArgumentException) {
            println(failure.message)
        }
    }
    println(invalid.iteratorCount)
}
